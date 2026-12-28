import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private lazy var settings = SettingsController(preferences: preferences)
    private var statusItem: StatusItemController?
    private var windowStore: WindowStore?
    private var switcher: SwitcherController?
    private var permissionTimer: Timer?
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A background app without windows is a candidate for App Nap, which
        // lowers its priority and would delay the response to the shortcut.
        // This only opts out of that throttling: it keeps neither the CPU nor
        // the system awake.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Responds to the switcher shortcut without delay"
        )

        statusItem = StatusItemController { [weak self] in self?.settings.show() }

        if Permissions.isAccessibilityGranted {
            startServices()
        } else {
            Log.app.notice("Accessibility access is missing; waiting for the user to grant it")
            Permissions.requestAccessibility()
            // Polling is confined to this onboarding state. Once access is
            // granted the timer is gone and the app is purely event-driven.
            permissionTimer = .onMain(after: 1, repeating: 1, tolerance: 0.5) { [weak self] in
                guard let self, Permissions.isAccessibilityGranted else { return }
                permissionTimer?.invalidate()
                permissionTimer = nil
                startServices()
            }
        }
    }

    /// Starts window tracking and the shortcut. Nothing is hooked system-wide
    /// before Accessibility access exists, because the switcher would have no
    /// windows to show.
    private func startServices() {
        guard switcher == nil else { return }
        AXElement.setGlobalMessagingTimeout(Config.accessibilityTimeout)

        let store = WindowStore()
        store.start()
        let switcher = SwitcherController(store: store, preferences: preferences)
        switcher.applyShortcut()
        settings.switcher = switcher

        windowStore = store
        self.switcher = switcher
        Log.app.notice("Switcher is ready")
    }
}
