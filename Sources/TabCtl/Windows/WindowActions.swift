import AppKit

/// What can be done to a window from the panel, other than switching to it.
enum WindowAction: CaseIterable {
    case close, minimize, hideApp, quitApp
}

enum WindowActions {
    private static let queue = DispatchQueue(label: "dev.tabctl.actions", qos: .userInitiated)

    /// Everything here is a request that the app may turn down, exactly as if the
    /// user had clicked: with unsaved changes it still asks. Nothing is forced.
    @MainActor
    static func perform(_ action: WindowAction, on window: WindowRecord) {
        let element = window.id
        switch action {
        case .close:
            queue.async { element.element(kAXCloseButtonAttribute)?.perform(kAXPressAction) }

        case .minimize:
            let minimize = !window.isMinimized
            queue.async { element.set(kAXMinimizedAttribute, to: minimize) }

        case .hideApp:
            guard let app = NSRunningApplication(processIdentifier: window.pid) else { return }
            if app.isHidden { app.unhide() } else { app.hide() }

        case .quitApp:
            guard let app = NSRunningApplication(processIdentifier: window.pid),
                  app.bundleIdentifier != "com.apple.finder"  // Not meant to be quit.
            else { return }
            app.terminate()
        }
    }
}
