// Draws the animated logo for the README. Usage: swift Resources/make-logo.swift  (writes docs/logo.png, an animated PNG)
import AppKit
import ImageIO

func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
    c.setFill(); NSBezierPath(roundedRect: .init(x: x, y: y, width: w, height: h), xRadius: h / 2, yRadius: h / 2).fill()
}
/// The app icon with both bars filled to a fraction of their final length.
func render(_ px: Int, top: CGFloat, bottom: CGFloat) -> CGImage {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    let tile = NSBezierPath(roundedRect: .init(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(white: 0.20, alpha: 1), ending: NSColor(white: 0.05, alpha: 1))!.draw(in: tile, angle: -90)
    let coral = NSColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1), track = NSColor(white: 1, alpha: 0.16)
    pill(230, 560, 564, 112, track); pill(230, 560, 112 + 288 * top, 112, coral)
    pill(230, 352, 564, 112, track); pill(230, 352, 112 + 124 * bottom, 112, .white)
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}
/// 0 to 1 with a small overshoot, like the app's own bars.
func spring(_ t: Double) -> CGFloat { t <= 0 ? 0 : CGFloat(1 - exp(-6 * t) * cos(8 * t)) }
func ease(_ t: Double) -> CGFloat { let p = min(max(t, 0), 1); return CGFloat(p * p * (3 - 2 * p)) }

// Starts on the finished icon, so a viewer that doesn't animate shows the right picture.
let fps = 25.0
var frames: [(CGImage, Double)] = [(render(256, top: 1, bottom: 1), 1.6)]
for i in 1...12 { let k = 1 - ease(Double(i) / 12); frames.append((render(256, top: k, bottom: k), 1 / fps)) }
for i in 1...32 { let t = Double(i) / fps; frames.append((render(256, top: spring(t), bottom: spring(t - 0.15)), 1 / fps)) }

let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/logo.png")
let d = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, frames.count, nil)!
CGImageDestinationSetProperties(d, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]] as CFDictionary)
for (image, delay) in frames {
    CGImageDestinationAddImage(d, image, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: delay, kCGImagePropertyAPNGUnclampedDelayTime: delay]] as CFDictionary)
}
exit(CGImageDestinationFinalize(d) ? 0 : 1)
