#if DEBUG
import AppKit

/// Developer aid, compiled into debug builds only.
///
/// `TabCtl --render-preview <name>.png` draws the switcher grid with made-up
/// windows, once per appearance, into `<name>-light.png` and `<name>-dark.png`,
/// then exits. It needs no permission, so the panel's layout can be checked on
/// any machine. It also prints how long filling and drawing the grid took.
@MainActor
enum PreviewRenderer {
    private struct RenderingFailed: Error {}

    static func runIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--render-preview") else { return }
        guard arguments.indices.contains(flag + 1) else {
            FileHandle.standardError.write(Data("usage: TabCtl --render-preview <file.png>\n".utf8))
            exit(2)
        }

        let base = URL(fileURLWithPath: arguments[flag + 1]).deletingPathExtension().path
        let windows = sampleWindows()
        do {
            for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let url = URL(fileURLWithPath: "\(base)-\(suffix).png")
                try render(windows, appearance: appearance).write(to: url)
                print(url.path)
            }
        } catch {
            FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
            exit(1)
        }
        exit(0)
    }

    private static func render(_ windows: [WindowRecord], appearance name: NSAppearance.Name) throws -> Data {
        guard let appearance = NSAppearance(named: name) else { throw RenderingFailed() }

        let grid = SwitcherGridView()
        // Stands in for the panel's blur material, which only the window server
        // can draw.
        let backdrop = NSView()
        backdrop.appearance = appearance
        backdrop.wantsLayer = true
        appearance.performAsCurrentDrawingAppearance {
            backdrop.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        }
        backdrop.addSubview(grid)

        // Timed twice: the first pass creates the tiles, the second reuses them,
        // which is what every show after the first one looks like.
        var png: Data?
        for pass in ["first", "repeat"] {
            // "fill" is what `SwitcherPanel.show` does on the main thread.
            let fill = milliseconds {
                // Narrow on purpose, so the samples wrap into several rows.
                let size = grid.reload(windows, maxWidth: 560)
                grid.frame = NSRect(origin: .zero, size: size)
                grid.select(1)
                backdrop.frame = grid.frame
                backdrop.layoutSubtreeIfNeeded()
            }
            guard let bitmap = backdrop.bitmapImageRepForCachingDisplay(in: backdrop.bounds) else {
                throw RenderingFailed()
            }
            // "draw" renders the whole tree on the CPU, text included. On screen
            // the compositing is done by the window server, so treat this as an
            // upper bound rather than the real figure.
            let draw = milliseconds {
                backdrop.cacheDisplay(in: backdrop.bounds, to: bitmap)
            }
            print(String(
                format: "%@ %@ pass, %d tiles: fill %.2f ms, offscreen draw %.2f ms",
                name == .darkAqua ? "dark" : "light", pass, windows.count, fill, draw
            ))
            png = bitmap.representation(using: .png, properties: [:])
        }

        guard let png else { throw RenderingFailed() }
        return png
    }

    private static func milliseconds(_ work: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        work()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    /// Covers the cases the layout has to handle: short and long titles, an
    /// untitled window, a minimized one, and enough tiles to wrap.
    private static func sampleWindows() -> [WindowRecord] {
        let samples: [(app: String, path: String, title: String, isMinimized: Bool)] = [
            ("Reminders", "/System/Applications/Reminders.app", "Today", false),
            ("Notes", "/System/Applications/Notes.app", "Shopping list", false),
            ("Terminal", "/System/Applications/Utilities/Terminal.app", "tabctl — zsh — 120×40", false),
            ("Calendar", "/System/Applications/Calendar.app", "", false),
            ("TextEdit", "/System/Applications/TextEdit.app",
             "A very long document title that has to wrap and then truncate.txt", false),
            ("Calculator", "/System/Applications/Calculator.app", "Calculator", true),
            ("Preview", "/System/Applications/Preview.app", "diagram.pdf", false),
            ("Maps", "/System/Applications/Maps.app", "Directions", false),
            ("Mail", "/System/Applications/Mail.app", "Inbox", false),
        ]
        let pixels = Int(AppIcon.pointSize * 2)
        return samples.enumerated().map { index, sample in
            // Never messaged: the element only serves as a unique identity.
            let pid = pid_t(index + 1)
            return WindowRecord(
                id: .application(pid: pid),
                pid: pid,
                appName: sample.app,
                icon: AppIcon.rasterize(NSWorkspace.shared.icon(forFile: sample.path), pixels: pixels),
                title: sample.title,
                isMinimized: sample.isMinimized
            )
        }
    }
}
#endif
