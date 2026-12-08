// Renders Baker's app icon from a square piece of artwork into Baker/Assets.xcassets/AppIcon.appiconset.
//
// Usage (from the repo root):
//   swiftc -o /tmp/icon-from-artwork scripts/icon-from-artwork.swift && /tmp/icon-from-artwork path/to/artwork.png
//
// The artwork is cropped to a square, clipped to the macOS icon grid (an 824pt rounded square centred on a
// 1024pt canvas) and given a soft shadow, so the system does not wrap it in a fallback container.
// scripts/make-icon.swift is the earlier generated (oven symbol) version.

import AppKit

guard CommandLine.arguments.count == 2, let art = NSImage(contentsOfFile: CommandLine.arguments[1]) else {
    FileHandle.standardError.write(Data("usage: icon-from-artwork <artwork.png>\n".utf8)); exit(1)
}

let canvas: CGFloat = 1024, tile: CGFloat = 824, radius: CGFloat = 185
let inset = (canvas - tile) / 2

func bitmap(_ px: Int) -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}

let master = bitmap(Int(canvas))
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: master)
NSGraphicsContext.current!.imageInterpolation = .high
let ctx = NSGraphicsContext.current!.cgContext
let rect = CGRect(x: inset, y: inset, width: tile, height: tile)
let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: NSColor.black.withAlphaComponent(0.3).cgColor)
ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(path); ctx.clip()
let side = min(art.size.width, art.size.height)
let src = CGRect(x: (art.size.width - side) / 2, y: (art.size.height - side) / 2, width: side, height: side)
art.draw(in: rect, from: src, operation: .copy, fraction: 1)
ctx.restoreGState()
NSGraphicsContext.restoreGraphicsState()

let masterImage = NSImage(size: NSSize(width: canvas, height: canvas)); masterImage.addRepresentation(master)
let dir = "Baker/Assets.xcassets/AppIcon.appiconset"
let sizes: [(String, Int)] = [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024)]
for (name, px) in sizes {
    let rep = bitmap(px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    masterImage.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
}
print("Wrote \(sizes.count) icons to \(dir)")
