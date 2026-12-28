import AppKit

/// The panel's material: Liquid Glass on macOS 26 and later, a blur before that.
///
/// The glass view is looked up at run time, so the app still builds with the
/// SDKs that came before it.
@MainActor
enum PanelBackground {
    private static let glassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type

    /// With glass, concentric with the tiles: their radius plus the padding.
    private static var cornerRadius: CGFloat {
        glassClass == nil ? 18 : WindowTileView.cornerRadius + SwitcherGridView.Metrics.padding
    }

    static func make(containing content: NSView) -> NSView {
        content.autoresizingMask = [.width, .height]
        return makeGlass(containing: content) ?? makeBlur(containing: content)
    }

    private static func makeGlass(containing content: NSView) -> NSView? {
        guard let glass = glassClass?.init(frame: content.frame),
              glass.responds(to: Selector(("setCornerRadius:"))),
              glass.responds(to: Selector(("setContentView:")))
        else { return nil }
        glass.setValue(cornerRadius, forKey: "cornerRadius")
        glass.setValue(content, forKey: "contentView")
        return glass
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
