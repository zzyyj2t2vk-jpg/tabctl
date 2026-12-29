import AppKit

/// The settings window. It is built when opened and freed when closed, so it
/// costs nothing the rest of the time. Every change applies immediately.
@MainActor
final class SettingsController: NSObject, NSWindowDelegate {
    /// `nil` until Accessibility access exists. Choices made before that are
    /// stored and picked up when the switcher starts.
    weak var switcher: SwitcherController?

    private let preferences: Preferences
    private var window: NSWindow?
    private var shortcutButtons: [HoldModifier: NSButton] = [:]
    private let shortcutWarning = SettingsController.note("")
    private let delayValue = NSTextField(labelWithString: "")

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    func show() {
        if window == nil {
            window = makeWindow()
            window?.center()
        }
        refresh()
        // An agent app is never active by itself.
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        shortcutButtons = [:]

        // Glass that was turned off must not cost any memory, and only a new process
        // is rid of what macOS keeps for it. Not while quitting, though: by the time
        // this would run, the app is gone.
        if PanelBackground.hasCreatedGlass, !preferences.usesGlass {
            DispatchQueue.main.async { SystemSwitcher.relaunchApp() }
        }
    }

    // MARK: Actions

    @objc private func shortcutChosen(_ sender: NSButton) {
        guard let choice = shortcutButtons.first(where: { $0.value === sender })?.key else { return }
        preferences.holdModifier = choice
        switcher?.applyShortcut()
        refresh()
    }

    @objc private func delayChanged(_ sender: NSSlider) {
        preferences.panelDelay = sender.doubleValue / 1000
        refresh()
    }

    @objc private func glassChanged(_ sender: NSButton) {
        preferences.usesGlass = sender.state == .on
        switcher?.applyAppearance()
    }

    private func refresh() {
        let choice = preferences.holdModifier
        for (modifier, button) in shortcutButtons {
            button.state = modifier == choice ? .on : .off
        }
        // Only Command can be refused; see `SystemSwitcher`.
        let isRefused = switcher.map { $0.hold != choice } ?? false
        shortcutWarning.stringValue = isRefused
            ? "macOS did not release Command-Tab. Option-Tab is used instead." : ""
        shortcutWarning.isHidden = !isRefused
        delayValue.stringValue = "\(Int((preferences.panelDelay * 1000).rounded())) ms"
    }

    // MARK: Building

    private func makeWindow() -> NSWindow {
        let command = shortcutButton("Command-Tab", .command)
        let option = shortcutButton("Option-Tab", .option)
        shortcutWarning.textColor = .systemRed
        let shortcuts = NSStackView(views: [
            command, Self.indented(Self.note("Replaces the macOS app switcher while TabCtl is running.")),
            option, Self.indented(Self.note("Leaves Command-Tab to the macOS app switcher.")),
            shortcutWarning,
        ])
        shortcuts.orientation = .vertical
        shortcuts.alignment = .leading
        shortcuts.spacing = 2
        shortcuts.setCustomSpacing(10, after: shortcuts.arrangedSubviews[1])
        shortcuts.setCustomSpacing(8, after: shortcuts.arrangedSubviews[3])

        let range = Preferences.panelDelayRange
        let slider = NSSlider(
            value: preferences.panelDelay * 1000, minValue: range.lowerBound * 1000,
            maxValue: range.upperBound * 1000, target: self, action: #selector(delayChanged)
        )
        slider.numberOfTickMarks = 11  // Every 50 ms.
        slider.allowsTickMarkValuesOnly = true
        slider.setAccessibilityLabel("Panel delay in milliseconds")
        slider.widthAnchor.constraint(equalToConstant: 230).isActive = true
        delayValue.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        delayValue.alignment = .right
        delayValue.widthAnchor.constraint(equalToConstant: 56).isActive = true
        let delay = NSStackView(views: [slider, delayValue])
        delay.alignment = .firstBaseline

        let hasGlass = PanelBackground.isGlassAvailable
        let glass = NSButton(checkboxWithTitle: "Liquid Glass", target: self, action: #selector(glassChanged))
        glass.state = hasGlass && preferences.usesGlass ? .on : .off
        glass.isEnabled = hasGlass
        let glassNote = hasGlass
            ? "When off, the panel is a simple blur. TabCtl restarts once to free the memory."
            : "Needs macOS 26 or later."

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Shortcut:"), shortcuts],
            [NSTextField(labelWithString: "Show panel after:"), delay],
            [NSGridCell.emptyContentView, Self.note("Let go sooner to switch straight to the previous window.")],
            [NSTextField(labelWithString: "Appearance:"), glass],
            [NSGridCell.emptyContentView, Self.note(glassNote)],
            [NSTextField(labelWithString: "In the panel:"), NSTextField(labelWithString: "S  Search windows")],
            [NSGridCell.emptyContentView, NSTextField(labelWithString: "W  Close    M  Minimize    H  Hide    Q  Quit")],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.columnSpacing = 10
        grid.rowSpacing = 4
        grid.row(at: 1).topPadding = 16
        grid.row(at: 3).topPadding = 16
        grid.row(at: 5).topPadding = 16

        let content = NSView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -22),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 26),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -26),
        ])

        let window = SettingsWindow(
            contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true
        )
        window.title = "TabCtl Settings"
        window.contentView = content
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.delegate = self
        return window
    }

    private func shortcutButton(_ title: String, _ modifier: HoldModifier) -> NSButton {
        let button = NSButton(radioButtonWithTitle: title, target: self, action: #selector(shortcutChosen))
        shortcutButtons[modifier] = button
        return button
    }

    private static func note(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .secondaryLabelColor
        return field
    }

    /// Lines a note up with the title of the radio button above it.
    private static func indented(_ view: NSView) -> NSView {
        let row = NSStackView(views: [view])
        row.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 0)
        return row
    }
}

/// Closes with Command-W and Escape. Those normally come from the main menu,
/// which an agent app does not have.
private final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers == .command, event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}
