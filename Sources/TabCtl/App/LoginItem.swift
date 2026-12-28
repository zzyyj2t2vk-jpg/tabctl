import ServiceManagement

/// Starts TabCtl when the user logs in.
///
/// Uses the system's own login item list, so there is no helper process, and
/// the user can also see and revoke it in System Settings. macOS owns the state:
/// it is always read back from there and never stored by the app.
@MainActor
enum LoginItem {
    enum State {
        case off
        case on
        /// Registered, but switched off by the user in System Settings. Only the
        /// user can turn it back on, and only there.
        case needsApproval
    }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        // `.notFound` is also what an app that was never registered can report.
        case .notRegistered, .notFound: .off
        @unknown default: .off
        }
    }

    static func toggle() throws {
        switch state {
        case .on:
            try SMAppService.mainApp.unregister()
        case .off:
            try SMAppService.mainApp.register()
            if state == .needsApproval { openSettings() }
        case .needsApproval:
            openSettings()
        }
    }

    private static func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
