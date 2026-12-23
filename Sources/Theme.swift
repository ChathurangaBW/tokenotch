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

/// Snow falling behind the panel's content. It stays still with Reduce Motion on.
struct Snow: View {
    let open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !open || reduceMotion)) { t in
            SnowCanvas(time: t.date.timeIntervalSinceReferenceDate)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Drawn with Core Graphics, like the activity graph, so no GPU renderer starts. Each flake's path is worked out from the time.
private struct SnowCanvas: NSViewRepresentable {
    let time: Double
    func makeNSView(context: Context) -> SnowView { SnowView() }
    func updateNSView(_ v: SnowView, context: Context) { v.time = time; v.needsDisplay = true }
}

private final class SnowView: NSView {
    var time = 0.0
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let gc = NSGraphicsContext.current?.cgContext else { return }
        let w = bounds.width, h = bounds.height + 8
        for i in 0..<36 {
            // A fixed random number per flake and property.
            func r(_ k: Double) -> Double { let s = sin(Double(i) * 12.9898 + k * 78.233) * 43758.5453; return s - s.rounded(.down) }
            let size = 1.5 + r(1) * 2.5
            let y = (r(2) * h + time * (10 + r(3) * 14)).truncatingRemainder(dividingBy: h) - 4
            let x = r(4) * w + sin(time * (0.5 + r(5)) + r(6) * 6.28) * 6
            gc.setFillColor(CGColor(gray: 1, alpha: 0.35 + r(7) * 0.45))
            gc.fillEllipse(in: CGRect(x: x, y: y, width: size, height: size))
        }
    }
}
