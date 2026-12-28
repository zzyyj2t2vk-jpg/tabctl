import AppKit
import ApplicationServices

enum Permissions {
    /// Whether this process may use the Accessibility API.
    static var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    /// Shows the system dialog that sends the user to the Accessibility pane.
    /// macOS only shows it while access is missing.
    static func requestAccessibility() {
        // The key is spelled out because `kAXTrustedCheckOptionPrompt` is a
        // mutable C global, which Swift 6 concurrency checking rejects.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @MainActor
    static func openAccessibilitySettings() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        guard let url = URL(string: pane) else { return }
        NSWorkspace.shared.open(url)
    }
}
