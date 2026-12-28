import AppKit
import TabCtlCore

/// The live list of switchable windows, most recently used first.
///
/// It is kept current by notifications alone, with no polling. When the shortcut
/// is pressed the list is already there, so showing the panel needs no IPC.
@MainActor
final class WindowStore {
    private struct AppInfo {
        let name: String
        var icon: CGImage?
    }

    private var list = MRUList<WindowRecord>()
    private var apps: [pid_t: AppInfo] = [:]
    private var observations: [NSObjectProtocol] = []

    /// Called after any change to the windows other than their order.
    var onChange: (@MainActor () -> Void)?

    /// Most recently used first. Tabs in the background are left out: a window with
    /// tabs is one entry, which stands for the selected tab.
    var windows: [WindowRecord] {
        list.elements.filter { !$0.isBackgroundTab }
    }

    /// The entry for `id` in `windows`, if there is one.
    func window(_ id: AXElement) -> WindowRecord? {
        list.elements.first { $0.id == id && !$0.isBackgroundTab }
    }

    func start() {
        observe(NSWorkspace.didLaunchApplicationNotification) { store, app in
            store.track(app)
        }
        observe(NSWorkspace.didTerminateApplicationNotification) { store, app in
            store.untrack(app.processIdentifier)
        }
        observe(NSWorkspace.didActivateApplicationNotification) { store, app in
            store.track(app)  // Unless it is tracked already; see `track`.
            AppObserver.appActivated(pid: app.processIdentifier)
        }

        // Tracking the apps front to back makes the initial order approximate
        // real recency, so the first switch after launch goes somewhere sensible.
        for app in Self.runningAppsFrontToBack() { track(app) }
    }

    /// Moves a window to the front right away, without waiting for the system to
    /// confirm the focus change, so two quick switches in a row toggle between
    /// two windows.
    func promote(_ id: AXElement) {
        list.promote(id)
    }

    // MARK: Applications

    private func observe(
        _ name: Notification.Name,
        _ handler: @escaping @MainActor (WindowStore, NSRunningApplication) -> Void
    ) {
        let center = NSWorkspace.shared.notificationCenter
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            MainActor.assumeIsolated {
                guard let self else { return }
                handler(self, app)
            }
        }
        observations.append(token)
    }

    private func track(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        // Regular (Dock) apps only: agents and background helpers have no
        // windows worth switching to. Some apps only become regular after they
        // have launched, so this is tried again on every activation.
        guard pid > 0,
              pid != ProcessInfo.processInfo.processIdentifier,
              app.activationPolicy == .regular,
              apps[pid] == nil
        else { return }

        apps[pid] = AppInfo(name: app.localizedName ?? "", icon: nil)
        AppIcon.render(pid: pid) { [weak self] icon in
            self?.setIcon(icon, for: pid)
        }
        AppObserver.start(pid: pid) { [weak self] change in
            DispatchQueue.main.async { self?.apply(change) }
        }
    }

    private func setIcon(_ icon: CGImage, for pid: pid_t) {
        guard apps[pid] != nil else { return }  // The app quit meanwhile.
        apps[pid]?.icon = icon
        // Windows that were reported before the icon was ready.
        list.updateAll(where: { $0.pid == pid }) { $0.icon = icon }
        onChange?()
    }

    private func untrack(_ pid: pid_t) {
        guard apps.removeValue(forKey: pid) != nil else { return }
        AppObserver.stop(pid: pid)
        list.removeAll { $0.pid == pid }
        onChange?()
    }

    private static func runningAppsFrontToBack() -> [NSRunningApplication] {
        // The window list is ordered front to back. Without Screen Recording
        // permission it still reports each window's owner and layer, which is
        // all that is needed here.
        var rank: [pid_t: Int] = [:]
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        if let entries = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] {
            for entry in entries {
                guard entry[kCGWindowLayer as String] as? Int == 0,
                      let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                      rank[pid] == nil
                else { continue }
                rank[pid] = rank.count
            }
        }
        return NSWorkspace.shared.runningApplications.sorted {
            rank[$0.processIdentifier, default: .max] < rank[$1.processIdentifier, default: .max]
        }
    }

    // MARK: Windows

    private func apply(_ change: WindowChange) {
        switch change {
        case .added(let element, let pid, let title, let isMinimized):
            // A report can arrive after its app has quit.
            guard let app = apps[pid] else { return }
            list.append(WindowRecord(
                id: element, pid: pid, appName: app.name, icon: app.icon,
                title: title, isMinimized: isMinimized
            ))

        case .removed(let element):
            list.remove(element)

        case .focused(let element, let pid):
            // A background app can change its focused window too; only the
            // frontmost app's focus is what the user is actually looking at.
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            list.promote(element)
            return  // Only the order changed.

        case .titleChanged(let element, let title):
            list.update(element) { $0.title = title }

        case .minimizedChanged(let element, let isMinimized):
            list.update(element) { $0.isMinimized = isMinimized }

        case .backgroundTabChanged(let element, let isBackgroundTab):
            list.update(element) { $0.isBackgroundTab = isBackgroundTab }
        }
        onChange?()
    }
}
