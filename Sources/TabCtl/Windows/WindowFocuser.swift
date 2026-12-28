import AppKit

/// Brings a window to the front, using public API only.
enum WindowFocuser {
    /// Separate from `AX.queue`, so a switch never waits behind window tracking
    /// that is stuck on an unresponsive app.
    private static let queue = DispatchQueue(label: "dev.tabctl.focus", qos: .userInteractive)

    @MainActor
    static func focus(_ window: WindowRecord) {
        let element = window.id
        let pid = window.pid
        let wasMinimized = window.isMinimized

        queue.async {
            if wasMinimized {
                element.set(kAXMinimizedAttribute, to: false)
            }
            // Make it the app's main window and raise it within the app's own
            // window stack...
            element.set(kAXMainAttribute, to: true)
            element.perform(kAXRaiseAction)

            // ...then bring the app forward. Without `.activateAllWindows` only
            // its main and key windows come to the front, not all of them.
            let activated = NSRunningApplication(processIdentifier: pid)?.activate() ?? false
            if !activated {
                AXElement.application(pid: pid).set(kAXFrontmostAttribute, to: true)
            }
        }
    }
}
