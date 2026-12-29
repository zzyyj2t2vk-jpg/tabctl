import AppKit
import TabCtlCore

/// The switcher window. It is created once at launch and then only ordered in
/// and out, so showing it never pays for window creation.
@MainActor
final class SwitcherPanel: NSObject, NSTextFieldDelegate {
    /// What the user does in the panel itself, as opposed to through hot keys.
    enum Input {
        case point(Int)
        case click(Int)
        case step(SwitcherMachine.Direction)
        case stepRow(SwitcherMachine.Direction)
        case query(String)
        case confirm
        case dismiss
    }

    /// The search field and the space above it. The grid brings its own padding.
    private static let searchHeight: CGFloat = 44
    private static let searchBarHeight: CGFloat = 30

    private let panel: SwitcherWindow
    private let content = FlippedView()
    private let grid = SwitcherGridView()
    /// A capsule with a magnifying glass and the text field. `NSSearchField` has
    /// sharper corners, and does not lay itself out properly without its bezel.
    private let searchBar = NSBox()
    private let searchIcon = NSImageView()
    private let searchField = NSTextField()
    private let emptyLabel = NSTextField(labelWithString: "No matching windows")
    private let onInput: (Input) -> Void

    private var isSearching = false
    /// Where the pointer was when the tiles last appeared or moved under it; `nil`
    /// once it has moved.
    private var restingPointer: NSPoint?

    init(glass: Bool, onInput: @escaping (Input) -> Void) {
        self.onInput = onInput
        // Non-activating: the app the user is in stays active while they choose,
        // so nothing loses focus and the recency order is left alone.
        panel = SwitcherWindow(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        super.init()

        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.onResignKey = { [weak self] in
            // The user clicked elsewhere.
            guard let self, isSearching else { return }
            self.onInput(.dismiss)
        }

        searchField.placeholderString = "Search windows"
        searchField.focusRingType = .none
        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.font = .systemFont(ofSize: 14)
        searchField.usesSingleLineMode = true
        searchField.cell?.isScrollable = true
        searchField.setAccessibilityLabel("Search windows")
        searchField.delegate = self
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        searchIcon.contentTintColor = .secondaryLabelColor
        searchBar.boxType = .custom
        searchBar.borderWidth = 0
        searchBar.contentViewMargins = .zero
        searchBar.cornerRadius = Self.searchBarHeight / 2
        searchBar.fillColor = .quaternaryLabelColor
        searchBar.isHidden = true
        searchBar.addSubview(searchIcon)
        searchBar.addSubview(searchField)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true
        for view in [grid, searchBar, emptyLabel] { content.addSubview(view) }
        setGlass(glass)

        grid.onClick = { [weak self] in self?.onInput(.click($0)) }
        grid.onPoint = { [weak self] in self?.pointed(at: $0, pointer: $1) }
    }

    /// Replaces the panel's material. The previous one is freed before this returns,
    /// which is what the pool is for.
    func setGlass(_ glass: Bool) {
        autoreleasepool {
            panel.contentView = PanelBackground.make(containing: content, glass: glass)
        }
    }

    var isVisible: Bool {
        panel.isVisible
    }

    /// How many tiles a full row has.
    var columns: Int {
        grid.columns
    }

    func show(_ windows: [WindowRecord], selection: Int) {
        guard let screen = Self.screenUnderPointer() else { return }
        layOut(windows, selection: selection, on: screen)
        panel.orderFrontRegardless()
    }

    /// Replaces the windows while the panel is on screen.
    func update(_ windows: [WindowRecord], selection: Int) {
        guard panel.isVisible, let screen = panel.screen ?? NSScreen.main else { return }
        layOut(windows, selection: selection, on: screen)
    }

    /// Moves the highlight. Ignored while hidden: `show` applies the selection.
    func select(_ index: Int) {
        guard panel.isVisible else { return }
        grid.select(index)
    }

    /// Adds the search field on top and gives it the keyboard. The app underneath
    /// stays active nevertheless.
    func beginSearch() {
        guard panel.isVisible, !isSearching else { return }
        isSearching = true

        // Upward, so that the tiles stay where they are if there is room.
        var frame = panel.frame
        frame.size.height += Self.searchHeight
        if let top = panel.screen?.visibleFrame.maxY { frame.origin.y -= max(0, frame.maxY - top) }
        panel.setFrame(frame, display: false)

        let padding = SwitcherGridView.Metrics.padding
        grid.setFrameOrigin(NSPoint(x: 0, y: Self.searchHeight))
        searchBar.frame = NSRect(
            x: padding, y: padding - 1, width: frame.width - 2 * padding, height: Self.searchBarHeight
        )
        let fieldHeight = searchField.intrinsicContentSize.height
        searchIcon.frame = NSRect(x: 10, y: 0, width: 16, height: Self.searchBarHeight)
        searchField.frame = NSRect(
            x: 30, y: ((Self.searchBarHeight - fieldHeight) / 2).rounded(),
            width: searchBar.frame.width - 30 - 12, height: fieldHeight
        )
        searchField.stringValue = ""
        searchBar.isHidden = false

        panel.takesKeyboard = true
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)
    }

    func hide() {
        isSearching = false
        panel.orderOut(nil)
        panel.takesKeyboard = false
        searchBar.isHidden = true
        emptyLabel.isHidden = true
    }

    // MARK: Layout

    private func layOut(_ windows: [WindowRecord], selection: Int, on screen: NSScreen) {
        restingPointer = NSEvent.mouseLocation

        guard !isSearching else {
            // The panel keeps its size, rather than jumping about with every letter.
            let size = grid.reload(windows, maxWidth: panel.frame.width)
            grid.frame = NSRect(x: 0, y: Self.searchHeight, width: size.width, height: size.height)
            grid.select(selection)
            let middle = (Self.searchHeight + panel.frame.height) / 2
            emptyLabel.frame = NSRect(x: 0, y: middle - 10, width: panel.frame.width, height: 20)
            emptyLabel.isHidden = !windows.isEmpty
            return
        }

        let size = grid.reload(windows, maxWidth: screen.visibleFrame.width * 0.9)
        grid.frame = NSRect(origin: .zero, size: size)
        grid.select(selection)
        let origin = NSPoint(
            x: (screen.frame.midX - size.width / 2).rounded(),
            y: (screen.frame.midY - size.height / 2).rounded()
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private static func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    }

    // MARK: Input

    private func pointed(at index: Int, pointer: NSPoint) {
        // The panel may open right under the pointer. Until the user really moves
        // it, the selection belongs to the keyboard.
        if let rest = restingPointer {
            guard hypot(pointer.x - rest.x, pointer.y - rest.y) > 3 else { return }
            restingPointer = nil
        }
        onInput(.point(index))
    }

    func controlTextDidChange(_ notification: Notification) {
        onInput(.query(searchField.stringValue))
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline): onInput(.confirm)
        case #selector(NSResponder.cancelOperation): onInput(.dismiss)
        case #selector(NSResponder.moveRight), #selector(NSResponder.insertTab): onInput(.step(.forward))
        case #selector(NSResponder.moveLeft), #selector(NSResponder.insertBacktab): onInput(.step(.backward))
        case #selector(NSResponder.moveDown): onInput(.stepRow(.forward))
        case #selector(NSResponder.moveUp): onInput(.stepRow(.backward))
        default: return false
        }
        return true
    }
}

/// Takes keyboard focus only for a search, and never activates the app.
private final class SwitcherWindow: NSPanel {
    var takesKeyboard = false
    var onResignKey: (() -> Void)?

    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
