#if DEBUG
import AppKit

/// Developer aid, compiled into debug builds only.
///
/// `TabCtl --capture-panel <directory>` puts the real panel on screen, over a
/// colorful backdrop, and takes pictures of it with `screencapture`. Unlike
/// `PreviewRenderer` this shows the panel's material, which only the window
/// server can draw. It needs Screen Recording access, which the CI machines have.
@MainActor
enum PanelCapture {
    static func runIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--capture-panel") else { return }
        guard arguments.indices.contains(flag + 1) else {
            FileHandle.standardError.write(Data("usage: TabCtl --capture-panel <directory>\n".utf8))
            exit(2)
        }
        let directory = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)

        NSApp.finishLaunching()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            print("Reduce Transparency is on, so the material is opaque.")
        }
        let backdrop = Backdrop()
        let panel = SwitcherPanel(glass: false) { _ in }
        let windows = PreviewRenderer.sampleWindows()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let looks: [(String, Bool, NSAppearance.Name)] = [
                ("blur-light", false, .aqua), ("blur-dark", false, .darkAqua),
                ("glass-light", true, .aqua), ("glass-dark", true, .darkAqua),
            ]
            for (name, glass, appearance) in looks where !glass || PanelBackground.isGlassAvailable {
                NSApp.appearance = NSAppearance(named: appearance)
                panel.setGlass(glass)
                backdrop.show(hue: 0.55)
                panel.show(windows, selection: 1)
                try capture(to: directory.appendingPathComponent("\(name).png"))

                // The material has to follow what is behind it, on every show.
                panel.hide()
                backdrop.show(hue: 0.05)
                panel.show(windows, selection: 1)
                try capture(to: directory.appendingPathComponent("\(name)-other-backdrop.png"))

                panel.beginSearch()
                try capture(to: directory.appendingPathComponent("\(name)-search.png"))
                panel.hide()
            }
        } catch {
            FileHandle.standardError.write(Data("capture failed: \(error)\n".utf8))
            exit(1)
        }
        exit(0)
    }

    private static func capture(to url: URL) throws {
        // Long enough for the window server to have drawn everything.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.7))
        guard let panel = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible }),
              let primary = NSScreen.screens.first
        else { throw CocoaError(.fileNoSuchFile) }

        // `screencapture` counts from the top left of the primary screen.
        let area = panel.frame.insetBy(dx: -48, dy: -48)
        let region = [area.minX, primary.frame.maxY - area.maxY, area.width, area.height]
        let process = try Process.run(
            URL(fileURLWithPath: "/usr/sbin/screencapture"),
            arguments: ["-x", "-R", region.map { String(Int($0)) }.joined(separator: ","), url.path]
        )
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        print(url.path)
    }
}

/// Stripes and text across the whole screen, to make blur and refraction visible.
@MainActor
private final class Backdrop {
    private let window: NSWindow
    private let view = StripesView()

    init() {
        let frame = NSScreen.screens.first?.frame ?? .zero
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
    }

    func show(hue: CGFloat) {
        view.hue = hue
        view.needsDisplay = true
        window.orderFrontRegardless()
        window.displayIfNeeded()
    }

    private final class StripesView: NSView {
        var hue: CGFloat = 0

        override func draw(_ dirtyRect: NSRect) {
            let height: CGFloat = 40
            for row in 0...Int(bounds.height / height) {
                let shade = (hue + CGFloat(row % 5) * 0.05).truncatingRemainder(dividingBy: 1)
                NSColor(calibratedHue: shade, saturation: 0.7, brightness: row % 2 == 0 ? 0.95 : 0.6, alpha: 1).setFill()
                NSRect(x: 0, y: CGFloat(row) * height, width: bounds.width, height: height).fill()
                let text = String(repeating: "The quick brown fox jumps over the lazy dog. ", count: 8)
                text.draw(at: NSPoint(x: 8, y: CGFloat(row) * height + 10), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.white,
                ])
            }
        }
    }
}
#endif
