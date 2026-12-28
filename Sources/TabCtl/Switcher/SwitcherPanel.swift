import AppKit

/// The switcher window. It is created once at launch and then only ordered in
/// and out, so showing it never pays for window creation.
@MainActor
final class SwitcherPanel {
    private let panel: NSPanel
    private let grid = SwitcherGridView()
    /// Where the pointer was when the panel appeared; `nil` once it has moved.
    private var restingPointer: NSPoint?

    /// `onPoint` is called with the entry the pointer moves over, `onClick` with
    /// the one that is clicked.
    init(onPoint: @escaping (Int) -> Void, onClick: @escaping (Int) -> Void) {
        // Non-activating: the app the user is in stays active while they choose,
        // so nothing loses focus and the recency order is left alone.
        panel = KeylessPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.roundedMask(radius: 18)
        background.addSubview(grid)
        panel.contentView = background

        grid.onClick = onClick
        grid.onPoint = { [weak self] index, pointer in
            guard let self else { return }
            // The panel may open right under the pointer. Until the user really
            // moves it, the selection belongs to the keyboard.
            if let rest = restingPointer {
                guard hypot(pointer.x - rest.x, pointer.y - rest.y) > 3 else { return }
                restingPointer = nil
            }
            onPoint(index)
        }
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func show(_ windows: [WindowRecord], selection: Int) {
        guard let screen = Self.screenUnderPointer() else { return }
        restingPointer = NSEvent.mouseLocation

        let size = grid.reload(windows, maxWidth: screen.visibleFrame.width * 0.9)
        grid.frame = NSRect(origin: .zero, size: size)
        grid.select(selection)

        let origin = NSPoint(
            x: (screen.frame.midX - size.width / 2).rounded(),
            y: (screen.frame.midY - size.height / 2).rounded()
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    /// Moves the highlight. Ignored while hidden: `show` applies the selection.
    func select(_ index: Int) {
        guard panel.isVisible else { return }
        grid.select(index)
    }

    func hide() {
        panel.orderOut(nil)
    }

    private static func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    }

    /// A stretchable rounded rectangle, which is how a visual effect view is
    /// given rounded corners.
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// A panel that never takes keyboard focus away from the app underneath.
private final class KeylessPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
