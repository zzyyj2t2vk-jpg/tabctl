import AppKit

/// The grid of window tiles inside the switcher panel.
///
/// Tiles are created once and reused, and frames are computed by hand rather
/// than by Auto Layout, so showing the panel costs a handful of property
/// assignments.
final class SwitcherGridView: NSView {
    enum Metrics {
        static let tile = NSSize(width: 124, height: 128)
        static let padding: CGFloat = 16
    }

    private var tiles: [WindowTileView] = []
    private var visibleCount = 0
    private var selectedIndex: Int?

    override var isFlipped: Bool { true }

    /// Displays `windows` and returns the size the grid needs. The grid wraps
    /// into rows so that it is never wider than `maxWidth`.
    func reload(_ windows: [WindowRecord], maxWidth: CGFloat) -> NSSize {
        while tiles.count < windows.count {
            let tile = WindowTileView(frame: NSRect(origin: .zero, size: Metrics.tile))
            addSubview(tile)
            tiles.append(tile)
        }

        let tileSize = Metrics.tile
        let fitting = Int((maxWidth - 2 * Metrics.padding) / tileSize.width)
        let columns = max(1, min(windows.count, fitting))
        let rows = max(1, (windows.count + columns - 1) / columns)

        for (index, tile) in tiles.enumerated() {
            guard index < windows.count else {
                tile.isHidden = true
                continue
            }
            tile.isHidden = false
            tile.isSelected = false
            tile.configure(with: windows[index])
            tile.setFrameOrigin(NSPoint(
                x: Metrics.padding + CGFloat(index % columns) * tileSize.width,
                y: Metrics.padding + CGFloat(index / columns) * tileSize.height
            ))
        }
        visibleCount = windows.count
        selectedIndex = nil

        return NSSize(
            width: 2 * Metrics.padding + CGFloat(columns) * tileSize.width,
            height: 2 * Metrics.padding + CGFloat(rows) * tileSize.height
        )
    }

    func select(_ index: Int) {
        if let selectedIndex {
            tiles[selectedIndex].isSelected = false
        }
        guard index >= 0, index < visibleCount else {
            selectedIndex = nil
            return
        }
        tiles[index].isSelected = true
        selectedIndex = index
    }
}

/// One tile: app icon, window title and the selection highlight.
final class WindowTileView: NSView {
    /// A bare layer-backed view: the pre-rendered icon bitmap becomes its
    /// layer's contents, which is the cheapest way to put an image on screen.
    private let iconView = NSView()
    private let titleField = NSTextField(labelWithString: "")

    var isSelected = false {
        didSet {
            if isSelected != oldValue { needsDisplay = true }
        }
    }

    /// Tiles have one fixed size, so the subviews are placed once, here.
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous

        let icon = AppIcon.pointSize
        iconView.frame = NSRect(x: (frameRect.width - icon) / 2, y: 12, width: icon, height: icon)
        iconView.wantsLayer = true
        iconView.layer?.contentsGravity = .resizeAspect

        // Up to two lines, the second one truncated.
        titleField.frame = NSRect(x: 8, y: 12 + icon + 8, width: frameRect.width - 16, height: 28)
        titleField.font = .systemFont(ofSize: 11)
        titleField.textColor = .labelColor
        titleField.alignment = .center
        titleField.usesSingleLineMode = false
        titleField.lineBreakMode = .byWordWrapping
        titleField.maximumNumberOfLines = 2
        titleField.cell?.truncatesLastVisibleLine = true

        addSubview(iconView)
        addSubview(titleField)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    /// AppKit calls this with the view's appearance current, so the dynamic
    /// color resolves correctly in both light and dark mode.
    override func updateLayer() {
        layer?.backgroundColor = isSelected ? NSColor.labelColor.withAlphaComponent(0.14).cgColor : nil
    }

    func configure(with window: WindowRecord) {
        iconView.layer?.contents = window.icon
        titleField.stringValue = window.displayTitle
        alphaValue = window.isMinimized ? 0.45 : 1
    }
}
