import AppKit

/// The panel's material: Liquid Glass if the user wants it and macOS has it (26
/// and later), a blur otherwise. Only the one in use is ever created.
///
/// The glass view is looked up at run time, so the app still builds with the
/// SDKs that came before it.
@MainActor
enum PanelBackground {
    /// Concentric with the tiles: their radius plus the padding around them.
    private static let cornerRadius = WindowTileView.cornerRadius + SwitcherGridView.Metrics.padding

    private static var glassClass: NSView.Type? {
        NSClassFromString("NSGlassEffectView") as? NSView.Type
    }

    /// Whether this process has had glass at any time. macOS keeps about a megabyte
    /// of caches for it, which are only freed when the process ends.
    private(set) static var hasCreatedGlass = false

    static var isGlassAvailable: Bool {
        glassClass != nil
    }

    static func make(containing content: NSView, glass: Bool) -> NSView {
        content.autoresizingMask = [.width, .height]
        return (glass ? makeGlass(containing: content) : nil) ?? makeBlur(containing: content)
    }

    private static func makeGlass(containing content: NSView) -> NSView? {
        guard let glassClass else { return nil }
        hasCreatedGlass = true
        let glass = glassClass.init(frame: content.frame)
        guard
            glass.responds(to: Selector(("setCornerRadius:"))),
            glass.responds(to: Selector(("setContentView:")))
        else { return nil }
        glass.setValue(cornerRadius, forKey: "cornerRadius")
        glass.setValue(content, forKey: "contentView")

        // While its window has the keyboard, as in a search, glass by itself lets the
        // window's square outline show around the rounded corners.
        let clip = NSView(frame: content.frame)
        clip.wantsLayer = true
        clip.layer?.cornerRadius = cornerRadius
        clip.layer?.masksToBounds = true
        glass.autoresizingMask = [.width, .height]
        clip.addSubview(glass)
        return clip
    }

    private static func makeBlur(containing content: NSView) -> NSView {
        let blur = NSVisualEffectView(frame: content.frame)
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.maskImage = roundedMask(radius: cornerRadius)
        blur.addSubview(content)
        return blur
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
