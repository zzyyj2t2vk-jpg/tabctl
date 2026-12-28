import AppKit

/// The menu bar item: the only UI an agent app has besides the switcher itself.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let permissionItem = NSMenuItem()
    private let loginItem = NSMenuItem(title: "Start at Login", action: nil, keyEquivalent: "")

    private let openSettings: @MainActor () -> Void

    init(openSettings: @escaping @MainActor () -> Void) {
        self.openSettings = openSettings
        super.init()
        statusItem.button?.image = NSImage(
            systemSymbolName: "rectangle.on.rectangle",
            accessibilityDescription: "TabCtl"
        )

        permissionItem.target = self
        permissionItem.action = #selector(openAccessibilitySettings)
        loginItem.target = self
        loginItem.action = #selector(toggleStartAtLogin)

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        menu.addItem(permissionItem)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(settingsChosen), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(withTitle: "Quit TabCtl", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let granted = Permissions.isAccessibilityGranted
        permissionItem.title = granted ? "Accessibility Access: Granted" : "Grant Accessibility Access…"
        permissionItem.isEnabled = !granted

        loginItem.state = switch LoginItem.state {
        case .on: .on
        case .off: .off
        case .needsApproval: .mixed
        }
    }

    @objc private func settingsChosen() {
        openSettings()
    }

    @objc private func openAccessibilitySettings() {
        Permissions.openAccessibilitySettings()
    }

    @objc private func toggleStartAtLogin() {
        do {
            try LoginItem.toggle()
        } catch {
            Log.app.error("Changing the login item failed: \(error)")
            // An agent app is never active by itself, so without this the alert
            // would open behind the current app's windows.
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }
}
