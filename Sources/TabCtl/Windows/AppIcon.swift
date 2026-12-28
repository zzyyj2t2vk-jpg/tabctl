import AppKit

/// Pre-renders application icons into plain bitmaps.
///
/// An icon straight from `NSRunningApplication` is resolved lazily by
/// IconServices: fetching it and drawing it for the first time each cost
/// several milliseconds per app. Paying that inside the frame that shows the
/// panel would defeat its purpose, so every icon is rendered once, off the main
/// thread, when its app is first seen. Showing it afterwards is a plain bitmap
/// assignment.
enum AppIcon {
    /// The size at which the switcher shows an icon, in points.
    static let pointSize: CGFloat = 64

    private static let queue = DispatchQueue(label: "dev.tabctl.icons", qos: .utility)

    /// Renders the icon of `pid` for the sharpest attached display and delivers
    /// it on the main thread. Does nothing if the process is already gone.
    @MainActor
    static func render(pid: pid_t, completion: @escaping @MainActor (CGImage) -> Void) {
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let pixels = Int((pointSize * scale).rounded())
        queue.async {
            guard let icon = NSRunningApplication(processIdentifier: pid)?.icon,
                  let bitmap = rasterize(icon, pixels: pixels)
            else { return }
            DispatchQueue.main.async { completion(bitmap) }
        }
    }

    /// Draws `icon` into a square bitmap of `pixels` × `pixels`.
    static func rasterize(_ icon: NSImage, pixels: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
