import AppKit
import Foundation

// The two PNGs are combined into one multi-resolution TIFF by dmgbuild.
// Finder owns the two icons and file names. Never bake them into the artwork.
guard CommandLine.arguments.count == 3 else {
    fatalError("Usage: render-dmg.swift <artwork.svg> <output-directory>")
}
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
guard let scene = NSImage(contentsOf: source), scene.isValid else {
    fatalError("Could not load installer artwork")
}
let size = scene.size
scene.cacheMode = .never

func drawTitle(_ text: String, top: CGFloat, font: NSFont, tracking: CGFloat, color: NSColor) {
    let label = NSAttributedString(
        string: text, attributes: [.font: font, .kern: tracking, .foregroundColor: color])
    let bounds = label.size()
    label.draw(
        at: NSPoint(
            x: round((size.width - bounds.width + tracking) / 2),
            y: round(size.height - top - bounds.height)))
}

for scale in [1, 2] {
    try autoreleasepool {
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                pixelsHigh: Int(size.height) * scale,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0)
        else { fatalError("Could not create a bitmap") }
        bitmap.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            fatalError("No graphics context")
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        scene.draw(in: NSRect(origin: .zero, size: size))
        drawTitle(
            "赛博体温计", top: 34, font: .systemFont(ofSize: 27, weight: .bold), tracking: 1.6,
            color: NSColor(srgbRed: 0.085, green: 0.21, blue: 0.36, alpha: 1))
        drawTitle(
            "CYBER THERMOMETER", top: 73, font: .systemFont(ofSize: 10, weight: .semibold), tracking: 2.3,
            color: NSColor(srgbRed: 0.16, green: 0.34, blue: 0.54, alpha: 1))
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            fatalError("Could not encode the background")
        }
        try data.write(to: destination.appendingPathComponent(scale == 1 ? "snow.png" : "snow@2x.png"))
    }
}
