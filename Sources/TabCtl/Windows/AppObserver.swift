import ApplicationServices
import Foundation

/// Tracks one application's windows through an `AXObserver`.
///
/// Threading: every stored property is confined to `AX.queue`, which is what
/// makes `@unchecked Sendable` sound. The observer's run-loop source lives on
/// the main run loop, but its callback only forwards the notification to the
/// queue, so the main thread never performs accessibility IPC.
final class AppObserver: @unchecked Sendable {
    /// Registered on the application element; delivered for any of its windows.
    private static let appNotifications = [
        kAXWindowCreatedNotification,
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
    ]

    /// Registered on each tracked window.
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification,
        kAXTitleChangedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
    ]

    /// Subscribing fails with `cannotComplete` while an app is still launching
    /// or is busy, so it is retried with exponential backoff: 0.25 s up to 4 s.
    /// After that it waits until the user next activates the app.
    private static let maxAttempts = 6

    /// Live observers by pid. The C callback is handed only a pid and looks its
    /// target up here, so it can never dereference an observer that was freed.
    @MainActor private static var registry: [pid_t: AppObserver] = [:]

    private let pid: pid_t
    private let app: AXElement
    private let report: @Sendable (WindowChange) -> Void

    private var observer: AXObserver?
    private var windows: Set<AXElement> = []
    /// The part of `windows` that are tabs in the background.
    private var backgroundTabs: Set<AXElement> = []
    private var pendingCheck: DispatchWorkItem?
    private var attempt = 0
    private var hasGivenUp = false
    private var isStopped = false

    private init(pid: pid_t, report: @escaping @Sendable (WindowChange) -> Void) {
        self.pid = pid
        self.app = .application(pid: pid)
        self.report = report
    }

    // MARK: Main-thread interface

    /// Starts tracking the windows of `pid`. `report` is called on `AX.queue`.
    @MainActor
    static func start(pid: pid_t, report: @escaping @Sendable (WindowChange) -> Void) {
        guard registry[pid] == nil else { return }
        let observer = AppObserver(pid: pid, report: report)
        registry[pid] = observer
        AX.queue.async { observer.subscribe() }
    }

    @MainActor
    static func stop(pid: pid_t) {
        guard let observer = registry.removeValue(forKey: pid) else { return }
        AX.queue.async { observer.tearDown() }
    }

    /// Call when `pid` was activated: re-reads which of its windows has focus.
    @MainActor
    static func appActivated(pid: pid_t) {
        guard let observer = registry[pid] else { return }
        AX.queue.async { observer.handleActivation() }
    }

    @MainActor
    fileprivate static func forward(_ notification: String, element: AXElement, pid: pid_t) {
        guard let observer = registry[pid] else { return }
        AX.queue.async { observer.handle(notification, element) }
    }

    // MARK: Accessibility queue

    private func subscribe() {
        dispatchPrecondition(condition: .onQueue(AX.queue))
        guard !isStopped else { return }

        if observer == nil {
            var created: AXObserver?
            guard AXObserverCreate(pid, appObserverCallback, &created) == .success, let created else {
                return  // The process is already gone.
            }
            observer = created
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        }

        // Safe to repeat on a retry: an existing registration is reported as
        // `notificationAlreadyRegistered` and windows already tracked are skipped.
        for notification in Self.appNotifications {
            if add(notification, to: app) == .cannotComplete { return retryLater() }
        }

        let (error, elements) = app.elements(kAXWindowsAttribute)
        if error == .cannotComplete { return retryLater() }
        for window in elements { track(window) }
        reportFocusedWindow()
    }

    private func handleActivation() {
        dispatchPrecondition(condition: .onQueue(AX.queue))
        guard hasGivenUp else { return reportFocusedWindow() }

        // The user is in the app now, so it most likely answers again.
        hasGivenUp = false
        attempt = 0
        subscribe()
    }

    private func retryLater() {
        attempt += 1
        guard attempt < Self.maxAttempts else {
            hasGivenUp = true
            Log.windows.notice("Pid \(self.pid) is not answering; retrying when it is next activated")
            return
        }
        let delay = 0.25 * pow(2, Double(attempt - 1))
        AX.queue.asyncAfter(deadline: .now() + delay) { [self] in subscribe() }
    }

    private func tearDown() {
        dispatchPrecondition(condition: .onQueue(AX.queue))
        isStopped = true
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        windows.removeAll()
        backgroundTabs.removeAll()
        pendingCheck?.cancel()
    }

    private func handle(_ notification: String, _ element: AXElement) {
        dispatchPrecondition(condition: .onQueue(AX.queue))
        guard !isStopped else { return }

        switch notification {
        case kAXWindowCreatedNotification:
            track(element)

        case kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification:
            // Also the second chance for a window that was not switchable yet
            // when its creation was announced.
            if track(element) { reportFocused(element) }

        case kAXUIElementDestroyedNotification:
            backgroundTabs.remove(element)
            if windows.remove(element) != nil { report(.removed(element)) }

        case kAXTitleChangedNotification:
            guard windows.contains(element) else { return }
            report(.titleChanged(element, title: element.string(kAXTitleAttribute) ?? ""))

        case kAXWindowMiniaturizedNotification:
            guard windows.contains(element) else { return }
            report(.minimizedChanged(element, isMinimized: true))

        case kAXWindowDeminiaturizedNotification:
            guard windows.contains(element) else { return }
            report(.minimizedChanged(element, isMinimized: false))

        default:
            break
        }
    }

    private func reportFocusedWindow() {
        dispatchPrecondition(condition: .onQueue(AX.queue))
        guard !isStopped, let window = app.element(kAXFocusedWindowAttribute), track(window) else { return }
        reportFocused(window)
    }

    private func reportFocused(_ window: AXElement) {
        // Whatever has focus is on screen, so this need not wait for the check.
        if backgroundTabs.remove(window) != nil {
            report(.backgroundTabChanged(window, isBackgroundTab: false))
        }
        report(.focused(window, pid: pid))

        // Selecting another tab moves the focus too. Look at once, and again when
        // the app has surely finished swapping the windows.
        checkWindows()
        pendingCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in self?.checkWindows() }
        pendingCheck = check
        AX.queue.asyncAfter(deadline: .now() + 0.3, execute: check)
    }

    /// Compares what is tracked with the app's own window list, mainly to find out
    /// which windows are tabs in the background.
    ///
    /// To macOS every native tab is a window of its own, and selecting a tab swaps
    /// one window for another. The app then leaves the old one out of its window
    /// list. It does the same with windows on other Spaces, but a tab in the
    /// background is on no Space at all.
    private func checkWindows() {
        dispatchPrecondition(condition: .onQueue(AX.queue))
        guard !isStopped else { return }
        let (error, listed) = app.elements(kAXWindowsAttribute)
        guard error == .success else { return }

        // Catches up with windows that could not be seen earlier, such as those
        // that were already open on another Space when tracking began.
        for window in listed { track(window) }

        let unlisted = windows.subtracting(listed)
        var tabs: Set<AXElement> = []
        if !unlisted.isEmpty {
            // "On no Space" only means something if the system does know the Space
            // of a window that is there. If not, leave things as they are: a tab too
            // many in the list is better than a window missing from it.
            let canTell = listed.contains { WindowSpaces.count(for: $0) ?? 0 > 0 }
            tabs = unlisted.filter {
                canTell ? WindowSpaces.count(for: $0) == 0 : backgroundTabs.contains($0)
            }
        }

        let changed = tabs.symmetricDifference(backgroundTabs)
        guard !changed.isEmpty else { return }
        backgroundTabs = tabs
        for window in changed {
            report(.backgroundTabChanged(window, isBackgroundTab: tabs.contains(window)))
        }
        Log.windows.debug("Pid \(self.pid): \(self.windows.count) windows, \(tabs.count) of them background tabs")
    }

    /// Starts tracking `window` if it is one the user can switch to.
    /// Returns whether the window is tracked afterwards.
    @discardableResult
    private func track(_ window: AXElement) -> Bool {
        if windows.contains(window) { return true }
        guard Self.isSwitchable(window) else { return false }

        // Best effort: a window that refuses one of these is still listed.
        for notification in Self.windowNotifications { _ = add(notification, to: window) }
        windows.insert(window)
        report(.added(
            window,
            pid: pid,
            title: window.string(kAXTitleAttribute) ?? "",
            isMinimized: window.bool(kAXMinimizedAttribute) ?? false
        ))
        return true
    }

    /// Standard windows and dialogs only. Apps also expose menus, tooltips,
    /// popovers and other helper surfaces as accessibility windows.
    private static func isSwitchable(_ window: AXElement) -> Bool {
        guard window.string(kAXRoleAttribute) == kAXWindowRole else { return false }
        let subrole = window.string(kAXSubroleAttribute)
        return subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
    }

    private func add(_ notification: String, to element: AXElement) -> AXError {
        guard let observer else { return .failure }
        // The callback's context is the pid itself, not a pointer.
        let context = UnsafeMutableRawPointer(bitPattern: Int(pid))
        return AXObserverAddNotification(observer, element.ref, notification as CFString, context)
    }
}

/// Runs on the main thread: the observer's source is on the main run loop.
private func appObserverCallback(
    _: AXObserver,
    element: AXUIElement,
    notification: CFString,
    context: UnsafeMutableRawPointer?
) {
    let pid = pid_t(truncatingIfNeeded: Int(bitPattern: context))
    let name = notification as String
    let element = AXElement(element)
    MainActor.assumeIsolated {
        AppObserver.forward(name, element: element, pid: pid)
    }
}
