// Draws the app icon: swift scripts/icon.swift <out.iconset>
import AppKit
let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for (size, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = CGFloat(size * scale)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let r = NSRect(x: px * 0.1, y: px * 0.1, width: px * 0.8, height: px * 0.8)
    NSColor(red: 0.07, green: 0.09, blue: 0.10, alpha: 1).setFill()
    NSBezierPath(roundedRect: r, xRadius: px * 0.18, yRadius: px * 0.18).fill()
    NSColor(red: 0.55, green: 0.90, blue: 0.78, alpha: 1).setFill()
    // A voice settling into a baseline: tall bars that calm down to a line.
    let heights: [CGFloat] = [0.20, 0.46, 0.32, 0.18, 0.09, 0.05]
    for (i, h) in heights.enumerated() {
        let w = px * 0.055, x = px * 0.235 + CGFloat(i) * px * 0.095
        NSBezierPath(roundedRect: NSRect(x: x, y: px * 0.5 - px * h / 2, width: w, height: px * h), xRadius: w / 2, yRadius: w / 2).fill()
    }
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/" + name))
}
