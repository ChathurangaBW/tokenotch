import AppKit
import SwiftUI

/// Clawd in a Santa hat, with a sack of presents behind him. One character per pixel.
@MainActor let santaClawd: NSImage = {
    let px: CGFloat = 1.5
    return NSImage(size: NSSize(width: 26 * px, height: 19 * px), flipped: true) { _ in
        let rows = [
            "...................ww.....",
            ".................RwwwW....",
            "...............rrRRwW.....",
            "...y..........rrrrrR......",
            "..gygpp......rrrrrrrR.....",
            "..gygpP.....rrrrrrrrrR....",
            "..GyGPP....rrrrrrrrrrrR...",
            "..ttttt..Wwwwwwwwwwwwwww..",
            "..bbbbb..WwwwwwwwwwwwwwW..",
            ".bbbbbbbB..oooooooooooo...",
            "bbbbbbbbbB.oooooooooooo...",
            "bbbbbbbbbB.ookoooooooko...",
            "bbbbbbbbbB.ookoooooooko...",
            "bbbbbbbbboooooooooooooooo.",
            "bbbbbbbbboooooooooooooooo.",
            ".bbbbbbbBB.oooooooooooo...",
            "..BBBBBBB..OOOOOOOOOOOO...",
            "............O.O....O.O....",
            "............O.O....O.O....",
        ]
        func c(_ r: Int, _ g: Int, _ b: Int) -> NSColor { NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
        let colors: [Character: NSColor] = [
            "o": c(217, 120, 87), "O": c(178, 90, 64), "k": c(30, 25, 25), // Clawd, his shadow and eyes
            "r": c(214, 41, 51), "R": c(160, 24, 36), "w": .white, "W": c(205, 212, 222), // hat
            "b": c(166, 112, 66), "B": c(122, 78, 42), "t": c(232, 196, 120), // sack and its tie
            "g": c(52, 168, 90), "G": c(34, 118, 62), "y": c(255, 205, 64), "p": c(70, 140, 230), "P": c(45, 95, 170), // presents
        ]
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() {
                guard let color = colors[ch] else { continue }
                color.setFill()
                NSRect(x: CGFloat(x) * px, y: CGFloat(y) * px, width: px, height: px).fill()
            }
        }
        return true
    }
}()

/// Red and white diagonal stripes, tiled along the usage bars in the Christmas theme.
@MainActor let candyStripes: NSImage = NSImage(size: NSSize(width: 6, height: 6), flipped: true) { _ in
    NSColor(srgbRed: 0.84, green: 0.16, blue: 0.2, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 6, height: 6).fill()
    NSColor.white.setFill()
    let band = NSBezierPath() // the points where x + y is 0 to 3, and 6 to 9, so the tiles join up
    band.move(to: .zero); band.line(to: NSPoint(x: 3, y: 0)); band.line(to: NSPoint(x: 0, y: 3)); band.close()
    band.move(to: NSPoint(x: 6, y: 0)); band.line(to: NSPoint(x: 6, y: 3)); band.line(to: NSPoint(x: 3, y: 6)); band.line(to: NSPoint(x: 0, y: 6)); band.close()
    band.fill()
    return true
}

/// Takes the spark's place in the Christmas theme: pops in when the panel opens and hops while it's open.
struct SantaClawd: View {
    let open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !open || reduceMotion)) { t in
            let hop = reduceMotion ? 0 : abs(sin(t.date.timeIntervalSinceReferenceDate * 2.2))
            Image(nsImage: santaClawd).offset(y: -2 * hop)
        }
        .frame(width: 40, height: 30)
        .scaleEffect(open || reduceMotion ? 1 : 0.3)
        .animation(.spring(response: 0.6, dampingFraction: 0.55), value: open)
        .accessibilityHidden(true)
    }
}

/// A thin, uneven layer of snow along the bottom of the panel.
struct SnowDrift: Shape {
    func path(in r: CGRect) -> Path {
        let heights: [CGFloat] = [0.8, 0.55, 1, 0.65, 0.9, 0.5, 0.85, 0.6] // how high each mound reaches, as a share of the frame
        let base = r.maxY - r.height * 0.4, step = r.width / CGFloat(heights.count)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: base))
        for (i, f) in heights.enumerated() {
            let peak = r.maxY - r.height * f
            // A quadratic curve reaches halfway between its ends and its control point, so the control sits twice as far out.
            p.addQuadCurve(to: CGPoint(x: r.minX + CGFloat(i + 1) * step, y: base),
                           control: CGPoint(x: r.minX + (CGFloat(i) + 0.5) * step, y: 2 * peak - base))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Snow falling behind the panel's content, in two layers that fall at different speeds. It stays still with Reduce Motion on.
/// The flakes are drawn once and Core Animation moves them, outside the app, so falling costs the app nothing.
struct Snow: View {
    let open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        // A fixed size, so the panel growing as it opens doesn't redraw the flakes.
        // An overlay on a clear view takes the panel's size without changing it.
        Color.clear.overlay(alignment: .top) {
            SnowField(running: open && !reduceMotion).frame(width: PanelLayout.panelWidth, height: PanelLayout.window.height)
        }
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct SnowField: NSViewRepresentable {
    let running: Bool
    func makeNSView(context: Context) -> SnowView { SnowView() }
    func updateNSView(_ v: SnowView, context: Context) { v.running = running }
}

private final class SnowView: NSView {
    private let fields = [CALayer(), CALayer()]
    var running = false { didSet { if running != oldValue { restart() } } }
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        fields.forEach { layer?.addSublayer($0) }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func setFrameSize(_ size: NSSize) {
        let changed = size != frame.size
        super.setFrameSize(size)
        if changed { restart() }
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); restart() }

    /// Each layer is twice the view's height, its top half the same as its bottom half, and slides down by one view height
    /// over and over, so it loops without a seam.
    private func restart() {
        let w = bounds.width, h = bounds.height, scale = window?.backingScaleFactor ?? 2
        guard w > 0, h > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, f) in fields.enumerated() {
            f.removeAllAnimations()
            f.frame = CGRect(x: 0, y: 0, width: w, height: h * 2)
            f.contentsScale = scale
            f.contents = flakes(seed: i, w, h, scale)
            guard running else { continue }
            let fall = CABasicAnimation(keyPath: "transform.translation.y")
            fall.fromValue = 0; fall.toValue = -h
            fall.duration = h / (i == 0 ? 11 : 19); fall.repeatCount = .infinity
            let sway = CABasicAnimation(keyPath: "transform.translation.x")
            sway.fromValue = -4; sway.toValue = 4
            sway.duration = 3 + Double(i); sway.autoreverses = true; sway.repeatCount = .infinity
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            f.add(fall, forKey: "fall"); f.add(sway, forKey: "sway")
        }
        CATransaction.commit()
    }

    private func flakes(seed: Int, _ w: CGFloat, _ h: CGFloat, _ scale: CGFloat) -> CGImage? {
        guard let gc = CGContext(data: nil, width: Int(w * scale), height: Int(h * 2 * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        gc.scaleBy(x: scale, y: scale)
        for i in 0..<18 {
            // A fixed random number per flake and property.
            func r(_ k: Double) -> Double { let s = sin(Double(i + seed * 100) * 12.9898 + k * 78.233) * 43758.5453; return s - s.rounded(.down) }
            let size = (seed == 0 ? 1.5 : 2.5) + r(1) * 1.5 // the faster layer has the bigger flakes, as if nearer
            let x = r(2) * w, y = r(3) * h
            gc.setFillColor(CGColor(gray: 1, alpha: 0.15 + r(4) * 0.2)) // faint, so a flake behind a number never changes how it reads
            for bottom in [y, y + h] { gc.fillEllipse(in: CGRect(x: x, y: bottom, width: size, height: size)) }
        }
        return gc.makeImage()
    }
}
