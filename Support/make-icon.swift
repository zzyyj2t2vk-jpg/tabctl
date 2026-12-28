// Draws Support/AppIcon.icns. Only needed when the design changes:
//   swift Support/make-icon.swift Support/AppIcon.icns
//
// Two windows, the front one carrying the Tab key's arrow. Every size is drawn
// from the shapes rather than scaled down, and the smallest ones use a bolder
// variant that stays readable.
import AppKit
import SwiftUI

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha
    )
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
}

/// Draws the icon in a 1024 × 1024 space with the origin at the bottom left.
func drawIcon(in context: CGContext, bold: Bool) {
    // The body follows Apple's icon grid: 824 pt inside a 1024 pt canvas.
    let body = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 186)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
    context.addPath(body)
    context.setFillColor(color(0x14524A))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(body)
    context.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [color(0x2A9382), color(0x0D3B38)] as CFArray, locations: [0, 1]
    )!
    context.drawLinearGradient(
        gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: []
    )

    if bold {
        context.translateBy(x: 512, y: 512)
        context.scaleBy(x: 1.17, y: 1.17)
        context.translateBy(x: -512, y: -512)
    }

    let back = CGRect(x: 226, y: 408, width: 440, height: 336)
    let front = CGRect(x: 326, y: 280, width: 472, height: 360)
    let gap: CGFloat = bold ? 34 : 24

    // The back window, with a gap cut out around the front one.
    context.saveGState()
    context.addRect(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    context.addPath(rounded(front.insetBy(dx: -gap, dy: -gap), 52 + gap))
    context.clip(using: .evenOdd)
    context.addPath(rounded(back, 52))
    context.setFillColor(color(0x9BDCCB, bold ? 0.85 : 0.7))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    if !bold {
        context.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: color(0x03201E, 0.45))
    }
    context.addPath(rounded(front, 52))
    context.setFillColor(color(0xFBF6E9))
    context.fillPath()
    context.restoreGState()

    // The Tab arrow, centered in the front window.
    let middle = front.midY
    let head: CGFloat = bold ? 78 : 72
    context.setStrokeColor(color(0x0F4742))
    context.setLineWidth(bold ? 58 : 44)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: CGPoint(x: 424, y: middle))
    context.addLine(to: CGPoint(x: 612, y: middle))
    context.move(to: CGPoint(x: 612 - head, y: middle + head))
    context.addLine(to: CGPoint(x: 612, y: middle))
    context.addLine(to: CGPoint(x: 612 - head, y: middle - head))
    context.move(to: CGPoint(x: 700, y: middle + head + 14))
    context.addLine(to: CGPoint(x: 700, y: middle - head - 14))
    context.strokePath()
    context.restoreGState()
}

func png(pixels: Int, bold: Bool) -> Data {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    drawIcon(in: context, bold: bold)
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count == 2 else {
    print("usage: swift make-icon.swift <output.icns>")
    exit(2)
}
let iconset = FileManager.default.temporaryDirectory.appending(path: "TabCtl-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try png(pixels: points * scale, bold: points <= 32).write(to: iconset.appending(path: name))
    }
}

let iconutil = try Process.run(
    URL(filePath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", iconset.path(percentEncoded: false), "-o", CommandLine.arguments[1]]
)
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Wrote \(CommandLine.arguments[1])" : "iconutil failed")
