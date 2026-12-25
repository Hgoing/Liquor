// Renders AppIcon.icns: a blue rounded square with a white desktop computer. Run: swift tools/make-icon.swift
import AppKit
let out = FileManager.default.currentDirectoryPath + "/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px), inset = s * 0.1, r = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225)
    NSGradient(starting: NSColor(red: 0.20, green: 0.55, blue: 1.0, alpha: 1), ending: NSColor(red: 0.0, green: 0.30, blue: 0.80, alpha: 1))!
        .draw(in: path, angle: -90)
    let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .regular).applying(.init(paletteColors: [.white]))
    if let sym = NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let z = sym.size
        sym.draw(in: NSRect(x: (s - z.width) / 2, y: (s - z.height) / 2, width: z.width, height: z.height))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for (n, px) in [(16, 16), (32, 32), (128, 128), (256, 256), (512, 512)] {
    try! render(px).write(to: URL(fileURLWithPath: "\(out)/icon_\(n)x\(n).png"))
    try! render(px * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(n)x\(n)@2x.png"))
}
