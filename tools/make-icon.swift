// Renders AppIcon.icns and Resources/AppIconPreview.png from Resources/AppIconSource.png
// using Apple's macOS squircle grid (10% inset, 22.5% corner radius, subtle inner rim & drop shadow).
// Run from repo root: swift tools/make-icon.swift
import AppKit

let root = FileManager.default.currentDirectoryPath
let srcPath = "\(root)/Resources/AppIconSource.png"
guard let src = NSImage(contentsOfFile: srcPath) else {
    fputs("missing \(srcPath)\n", stderr)
    exit(1)
}

let out = "\(root)/AppIcon.iconset"
try? FileManager.default.removeItem(atPath: out)
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx

    let s = CGFloat(px)
    let inset = s * 0.097
    let r = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = r.width * 0.225
    let squircle = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)

    // Soft macOS Dock drop shadow behind the squircle
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.42)
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.014)
    shadow.shadowBlurRadius = s * 0.028
    shadow.set()
    NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.11, alpha: 1).setFill()
    squircle.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Clipped artwork inside the squircle (slight zoom to emphasize the glass silhouette)
    NSGraphicsContext.saveGraphicsState()
    squircle.addClip()
    let pad = r.width * 0.04
    let drawRect = r.insetBy(dx: -pad, dy: -pad)
    src.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)

    // Subtle specular glass rim highlight around the squircle edge
    let rim = NSBezierPath(roundedRect: r.insetBy(dx: max(0.5, s * 0.002), dy: max(0.5, s * 0.002)),
                           xRadius: radius, yRadius: radius)
    rim.lineWidth = max(1.0, s * 0.004)
    NSColor(calibratedWhite: 1.0, alpha: 0.16).setStroke()
    rim.stroke()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (n, px) in [(16, 16), (32, 32), (128, 128), (256, 256), (512, 512)] {
    try! render(px).write(to: URL(fileURLWithPath: "\(out)/icon_\(n)x\(n).png"))
    try! render(px * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(n)x\(n)@2x.png"))
}
try! render(512).write(to: URL(fileURLWithPath: "\(root)/Resources/AppIconPreview.png"))
print("rendered AppIcon.iconset + Resources/AppIconPreview.png")
