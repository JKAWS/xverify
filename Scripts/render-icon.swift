// Renders the Declutter app icon into an .iconset directory.
// Usage: swift Scripts/render-icon.swift <output.iconset>
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let size = CGFloat(pixels)
    // macOS icons float inside the canvas with ~10% margin on each side.
    let inset = size * 0.10
    let plate = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let path = NSBezierPath(roundedRect: plate, xRadius: plate.width * 0.225, yRadius: plate.width * 0.225)
    NSGradient(
        starting: NSColor(calibratedRed: 0.05, green: 0.42, blue: 0.95, alpha: 1),
        ending: NSColor(calibratedRed: 0.15, green: 0.75, blue: 0.95, alpha: 1)
    )!.draw(in: path, angle: 90)

    let config = NSImage.SymbolConfiguration(pointSize: size * 0.42, weight: .medium)
        .applying(.init(paletteColors: [.white]))
    if let symbol = NSImage(systemSymbolName: "internaldrive.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let s = symbol.size
        symbol.draw(in: NSRect(
            x: (size - s.width) / 2, y: (size - s.height) / 2,
            width: s.width, height: s.height
        ))
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let slots: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

var cache: [Int: Data] = [:]
for slot in slots {
    let data = cache[slot.pixels] ?? render(pixels: slot.pixels)
    cache[slot.pixels] = data
    try data.write(to: outDir.appendingPathComponent("\(slot.name).png"))
}
print("Rendered \(slots.count) icon sizes to \(outDir.path)")
