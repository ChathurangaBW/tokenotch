import AppKit
import SwiftUI

/// Cool colours that stand out from the warm usage bars.
let codeColor = Color(red: 0.30, green: 0.86, blue: 1.0)
let desktopColor = Color(red: 0.66, green: 0.58, blue: 1.0)

/// A live up-and-down graph of what Claude Code (above the line) and the Claude app (below it) are doing right now.
struct ActivityGraph: View {
    @ObservedObject var monitor: ActivityMonitor
    let open: Bool
    /// Without it, only the line with the sessions is left.
    let cpu: Bool
    /// Whether the sessions panel is open, and what to do when the pointer reaches or leaves the sessions line, or clicks it.
    let sessionsShown: Bool, sessionsPinned: Bool
    let onHover: (Bool) -> Void
    let onClick: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if cpu { graph.transition(.opacity) }
            sessionsRow
        }
    }

    @ViewBuilder private var graph: some View {
        HStack(spacing: 10) {
            Text("CPU").font(.system(size: 12, weight: .semibold))
                .help("Processor use of Claude Code and the Claude app, as a percent of one core\nOver 100% means more than one core is busy")
            Spacer(minLength: 4)
            legend("Claude Code", codeColor, monitor.latest.code, monitor.latest.codeRunning)
                .help("Blue, above the line: all Claude Code processes together\nidle is under 2%, off means it isn't running")
            legend("Claude", desktopColor, monitor.latest.desktop, monitor.latest.desktopRunning)
                .help("Purple, below the line: the Claude desktop app\nidle is under 2%, off means it isn't open")
        }
        ActivityCanvas(history: monitor.history, code: monitor.latest.codeRunning, desktop: monitor.latest.desktopRunning, moves: open && !reduceMotion)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .help("The last minute of processor use, newest on the right\nClaude Code above the line, the Claude app below it\nThis is not your usage limit")
        .accessibilityElement()
        .accessibilityLabel("CPU activity")
        .accessibilityValue("Claude Code \(ActivityRules.label(percent: monitor.latest.code, running: monitor.latest.codeRunning)), Claude \(ActivityRules.label(percent: monitor.latest.desktop, running: monitor.latest.desktopRunning))")
    }

    /// How many Claude Code sessions are open and working now, and today's totals.
    private var sessionsRow: some View {
        let now = ActivityRules.sessionsLabel(sessions: monitor.latest.codeSessions, working: monitor.latest.codeWorking)
        let today = "Today \(monitor.stats.sessions) · peak \(monitor.stats.peak)"
        // A pinned panel stays open after the last session ends, so the line still has to be there to unpin it.
        let clickable = monitor.latest.codeSessions > 0 || sessionsPinned
        return HStack(spacing: 4) {
            if !cpu { dot(codeColor, on: monitor.latest.codeSessions > 0).transition(.opacity) } // the graph's legend is gone, so it says whose sessions these are
            Button(action: onClick) {
                HStack(spacing: 4) {
                    Text(now)
                    if clickable { Image(systemName: sessionsPinned ? "pin.fill" : "chevron.left").font(.system(size: 7, weight: .bold)) }
                }
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(sessionsShown ? 0.18 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!clickable)
            .background(HoverArea(onChange: onHover))
            .help(!clickable ? "No Claude Code sessions are open on this Mac"
                  : "Claude Code sessions open on this Mac, and how many are working\n" + (sessionsPinned ? "Click to unpin the list" : "Click to keep the list open"))
            .padding(.leading, -6).padding(.vertical, -2) // the highlight overhangs without moving anything
            .accessibilityLabel("Claude Code sessions, \(now)")
            .accessibilityHint(sessionsPinned ? "Hides the list of sessions" : "Keeps the list of sessions open")
            Spacer(minLength: 4)
            Text(today)
                .help("Today: different sessions Tokenotch has seen since midnight\nPeak: the most open at once\nWith the dropdown closed it looks once a minute, so a very short session can be missed")
        }
        .font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.8)).lineLimit(1)
        .accessibilityElement(children: .contain)
    }

    private func dot(_ color: Color, on: Bool) -> some View {
        Circle().fill(on ? color : color.opacity(0.35)).frame(width: 6, height: 6)
    }

    private func legend(_ name: String, _ color: Color, _ percent: Double, _ running: Bool) -> some View {
        HStack(spacing: 4) {
            dot(color, on: running)
            Text(name)
            // Always as wide as the longest value, so the dots and names don't jump when it changes.
            Text("100%").hidden().overlay(alignment: .leading) { Text(ActivityRules.label(percent: percent, running: running)).fixedSize() }
        }
        .font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.8)).lineLimit(1).fixedSize()
    }
}

/// The graph itself. It is drawn once per reading; in between, Core Animation moves it, which costs the app nothing and stays smooth.
/// Drawn with Core Graphics: a SwiftUI `Canvas` starts the GPU renderer, which keeps about 5 MB and briefly needs 50 MB when opened.
private struct ActivityCanvas: NSViewRepresentable, Equatable {
    let history: ActivityHistory
    /// Whether each of them is running. One that isn't has no line, unless it was busy within the minute.
    let code: Bool, desktop: Bool
    let moves: Bool

    func makeNSView(context: Context) -> ActivityGraphView { ActivityGraphView() }
    func updateNSView(_ v: ActivityGraphView, context: Context) {
        guard v.graph != self else { return }
        v.graph = self; v.show()
    }
}

private final class ActivityGraphView: NSView {
    var graph: ActivityCanvas?
    private let clip = CALayer(), line = LineLayer(), balls = [Ball(codeColor), Ball(desktopColor)]
    /// The line ends in the balls, a little before the edge.
    private var plotWidth: Double { max(1, bounds.width - 6) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clip.masksToBounds = true; line.anchorPoint = .zero
        clip.addSublayer(line); layer?.addSublayer(clip)
        balls.reversed().forEach { layer?.addSublayer($0) } // Claude Code's is on top
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil } // the tooltip belongs to the SwiftUI view around it
    override func setFrameSize(_ size: NSSize) {
        let changed = size != frame.size
        super.setFrameSize(size)
        if changed { show() }
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); show() }

    /// Draws the newest reading just outside the right edge, and lets it glide in over the second until the next one.
    func show() {
        guard let graph, bounds.width > 10 else { return }
        let h = graph.history, motion = GraphMotion(measured: h.measured), w = plotWidth, mid = bounds.height / 2, room = mid - 3
        func heights(_ all: [Double], _ up: Bool) -> [CGPoint] {
            var v = Array(all.suffix(motion.points))
            if h.measured > 0, h.measured < motion.points { v[0] = v[1] } // the first reading, drawn twice
            return v.enumerated().map { i, v in CGPoint(x: motion.start(age: motion.points - 1 - i, width: w), y: mid + (up ? -1 : 1) * ActivityRules.level(v) * room) }
        }
        let code = heights(h.code, true), desktop = heights(h.desktop, false)
        let shown = [graph.code || h.code.contains { $0 > 0 } ? code : [], graph.desktop || h.desktop.contains { $0 > 0 } ? desktop : []]
        CATransaction.begin(); CATransaction.setDisableActions(true)
        clip.frame = CGRect(x: 0, y: 0, width: w, height: bounds.height)
        line.contentsScale = window?.backingScaleFactor ?? 2
        line.lines = shown; line.mid = mid; line.room = room
        line.bounds = CGRect(x: 0, y: 0, width: max(w, code.last?.x ?? 0).rounded(.up), height: bounds.height); line.position = .zero
        line.setNeedsDisplay(); line.displayIfNeeded() // now, so it changes in the same moment as its position
        let end = CATransform3DTranslate(CATransform3DMakeScale(motion.scale, 1, 1), motion.shift(width: w), 0, 0)
        line.transform = end; line.removeAllAnimations()
        if graph.moves { line.add(Self.glide("transform", from: CATransform3DIdentity, .linear), forKey: "glide") }
        for (ball, points) in zip(balls, shown) {
            ball.isHidden = points.count < 2
            ball.removeAllAnimations()
            guard let new = points.last, points.count > 1 else { continue }
            ball.position = CGPoint(x: w, y: new.y)
            // The same curve as the line, so the ball stays on its end.
            if graph.moves { ball.add(Self.glide("position.y", from: points[points.count - 2].y, .custom), forKey: "glide") }
        }
        CATransaction.commit()
    }

    private enum Pace { case linear, custom }
    private static func glide(_ key: String, from: Any, _ pace: Pace) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.duration = 1
        a.fillMode = .backwards // a picture drawn just before it begins must not show where it ends
        a.timingFunction = pace == .linear ? CAMediaTimingFunction(name: .linear) : CAMediaTimingFunction(controlPoints: 0.5, 0, 0.5, 1)
        return a
    }

    /// The bright ball on the end of a line. It stays at the edge and only goes up and down.
    private final class Ball: CALayer {
        init(_ color: Color) {
            super.init()
            let c = NSColor(color), core = CALayer()
            bounds = CGRect(x: 0, y: 0, width: 9, height: 9); cornerRadius = 4.5; backgroundColor = c.withAlphaComponent(0.25).cgColor
            core.frame = CGRect(x: 2, y: 2, width: 5, height: 5); core.cornerRadius = 2.5; core.backgroundColor = c.cgColor
            addSublayer(core); isHidden = true
        }
        override init(layer: Any) { super.init(layer: layer) }
        required init?(coder: NSCoder) { nil }
    }
}

private final class LineLayer: CALayer {
    /// Claude Code above the middle, the Claude app below it. Empty when there is nothing to show.
    var lines: [[CGPoint]] = []
    var mid = 0.0, room = 0.0

    /// Core Animation would fade from one drawing to the next, which makes the whole line flash with every reading.
    override func action(forKey event: String) -> CAAction? { nil }

    override func draw(in gc: CGContext) {
        gc.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.18))
        gc.fill(CGRect(x: 0, y: mid - 0.25, width: bounds.width, height: 0.5))
        for (points, up) in zip(lines, [true, false]).reversed() where points.count > 1 { series(gc, points, up: up, color: up ? codeColor : desktopColor) }
    }

    private func series(_ gc: CGContext, _ points: [CGPoint], up: Bool, color: Color) {
        func shade(_ alpha: Double) -> CGColor { NSColor(color).withAlphaComponent(alpha).cgColor }
        // Each piece depends only on its own two readings, so nothing that is already visible changes when a new one arrives.
        let line = CGMutablePath(); line.move(to: points[0])
        for (a, b) in zip(points, points.dropFirst()) {
            let x = (a.x + b.x) / 2
            line.addCurve(to: b, control1: CGPoint(x: x, y: a.y), control2: CGPoint(x: x, y: b.y))
        }
        let area = CGMutablePath(); area.addPath(line)
        area.addLine(to: CGPoint(x: points[points.count - 1].x, y: mid)); area.addLine(to: CGPoint(x: points[0].x, y: mid)); area.closeSubpath()
        if let fade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [shade(0.55), shade(0.04)] as CFArray, locations: nil) {
            gc.saveGState(); gc.addPath(area); gc.clip()
            gc.drawLinearGradient(fade, start: CGPoint(x: 0, y: up ? mid - room : mid + room), end: CGPoint(x: 0, y: mid),
                                  options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            gc.restoreGState()
        }
        gc.setStrokeColor(shade(1)); gc.setLineWidth(1.6); gc.setLineCap(.round); gc.setLineJoin(.round)
        gc.addPath(line); gc.strokePath()
    }
}
