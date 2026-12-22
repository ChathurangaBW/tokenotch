// Draws the app icon. Usage: swift Resources/make-icon.swift  (writes Resources/AppIcon.icns)
import AppKit

func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
    c.setFill(); NSBezierPath(roundedRect: .init(x: x, y: y, width: w, height: h), xRadius: h / 2, yRadius: h / 2).fill()
}
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    let tile = NSBezierPath(roundedRect: .init(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(white: 0.20, alpha: 1), ending: NSColor(white: 0.05, alpha: 1))!.draw(in: tile, angle: -90)
    let coral = NSColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1), track = NSColor(white: 1, alpha: 0.16)
    pill(230, 560, 564, 112, track); pill(230, 560, 400, 112, coral)
    pill(230, 352, 564, 112, track); pill(230, 352, 236, 112, .white)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try render(s).write(to: set.appendingPathComponent("icon_\(s)x\(s).png"))
    try render(s * 2).write(to: set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
let p = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                        arguments: ["-c", "icns", set.path, "-o", here.appendingPathComponent("AppIcon.icns").path])
p.waitUntilExit()
try? FileManager.default.removeItem(at: set)
exit(p.terminationStatus)
