// Renders Baker's app icon into Baker/Assets.xcassets/AppIcon.appiconset.
//
// Usage (from the repo root):
//   swiftc -o /tmp/make-icon scripts/make-icon.swift && /tmp/make-icon
//
// The artwork follows the macOS icon grid: an 824pt rounded square centred on a
// 1024pt canvas, so the system does not wrap it in a fallback container.

import AppKit

let canvas: CGFloat = 1024
let tile: CGFloat = 824
let cornerRadius: CGFloat = 185
let symbolName = "oven.fill"

func renderMaster() -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(canvas), pixelsHigh: Int(canvas),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    let inset = (canvas - tile) / 2
    let tileRect = CGRect(x: inset, y: inset, width: tile, height: tile)
    let tilePath = CGPath(roundedRect: tileRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Drop shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(tilePath)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Graphite gradient body.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let body = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(srgbRed: 0.33, green: 0.33, blue: 0.35, alpha: 1).cgColor,
            NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1).cgColor,
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(body, start: CGPoint(x: 0, y: tileRect.maxY), end: CGPoint(x: 0, y: tileRect.minY), options: [])

    // Glassy sheen across the upper half.
    let sheen = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [NSColor.white.withAlphaComponent(0.18).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: tileRect.maxY), end: CGPoint(x: 0, y: tileRect.midY), options: [])
    ctx.restoreGState()

    // Fine highlight rim.
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), cornerWidth: cornerRadius - 2, cornerHeight: cornerRadius - 2, transform: nil))
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
    ctx.setLineWidth(4)
    ctx.strokePath()
    ctx.restoreGState()

    // Glyph.
    let config = NSImage.SymbolConfiguration(pointSize: 440, weight: .regular)
        .applying(.init(paletteColors: [.white]))
    let symbol = (NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)!)
        .withSymbolConfiguration(config)!
    let size = symbol.size
    let glyphRect = CGRect(x: (canvas - size.width) / 2, y: (canvas - size.height) / 2 - 6, width: size.width, height: size.height)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    symbol.draw(in: glyphRect)
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func resized(_ master: NSBitmapImageRep, to pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    master.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1, respectFlipped: false, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: "Baker/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let master = renderMaster()
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let file = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try resized(master, to: pixels).write(to: output.appending(path: file))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": file])
    }
}

let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: output.appending(path: "Contents.json"))

let catalog = output.deletingLastPathComponent().appending(path: "Contents.json")
try JSONSerialization.data(withJSONObject: ["info": ["author": "xcode", "version": 1]], options: [.prettyPrinted])
    .write(to: catalog)

print("Wrote \(images.count) icon sizes to \(output.path)")
