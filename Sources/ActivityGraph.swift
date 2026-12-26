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
            Spacer(minLength: 4)
            legend("Claude Code", codeColor, monitor.latest.code, monitor.latest.codeRunning)
            legend("Claude", desktopColor, monitor.latest.desktop, monitor.latest.desktopRunning)
        }
        GeometryReader { geo in
            let step = geo.size.width / Double(ActivityHistory.length - 1)
            // The graph is drawn once per reading, one step wider than the view. Ten times a second only its
            // position changes, so it glides to the left between readings without being redrawn.
            TimelineView(.animation(minimumInterval: 0.1, paused: !open || reduceMotion)) { ctx in
                ActivityCanvas(code: monitor.history.code, desktop: monitor.history.desktop, step: step)
                    .equatable()
                    .frame(width: geo.size.width + step, height: geo.size.height)
                    .offset(x: reduceMotion ? 0 : -min(1, max(0, ctx.date.timeIntervalSince(monitor.lastAt))) * step)
            }
        }
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .help("How hard Claude Code and the Claude app are working on this Mac. This is not your usage limit.")
        .accessibilityElement()
        .accessibilityLabel("CPU activity")
        .accessibilityValue("Claude Code \(ActivityRules.label(percent: monitor.latest.code, running: monitor.latest.codeRunning)), Claude \(ActivityRules.label(percent: monitor.latest.desktop, running: monitor.latest.desktopRunning))")
    }

    /// How many Claude Code sessions are open and working now, and today's totals.
    private var sessionsRow: some View {
        let now = ActivityRules.sessionsLabel(sessions: monitor.latest.codeSessions, working: monitor.latest.codeWorking)
        let today = "Today \(monitor.stats.sessions) · peak \(monitor.stats.peak)"
        return HStack(spacing: 4) {
            if !cpu { dot(codeColor, on: monitor.latest.codeSessions > 0).transition(.opacity) } // the graph's legend is gone, so it says whose sessions these are
            Text(now)
            Spacer(minLength: 4)
            Text(today)
        }
        .font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.8)).lineLimit(1)
        .help("Claude Code sessions open on this Mac, and how many are working on something right now. Today counts the different sessions Tokenotch saw, and peak is the most at once. While this is closed it looks once a minute, so a shorter session can be missed.")
        .accessibilityElement()
        .accessibilityLabel("Claude Code sessions")
        .accessibilityValue("\(now). Today \(monitor.stats.sessions) seen, peak \(monitor.stats.peak) at once")
    }

    private func dot(_ color: Color, on: Bool) -> some View {
        Circle().fill(on ? color : color.opacity(0.35)).frame(width: 6, height: 6)
    }

    private func legend(_ name: String, _ color: Color, _ percent: Double, _ running: Bool) -> some View {
        HStack(spacing: 4) {
            dot(color, on: running)
            Text("\(name) \(ActivityRules.label(percent: percent, running: running))").monospacedDigit()
        }
        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.8)).lineLimit(1).fixedSize()
    }
}

/// The graph itself. It only redraws when the readings change, not while it glides.
/// Drawn with Core Graphics: a SwiftUI `Canvas` starts the GPU renderer, which keeps about 5 MB and briefly needs 50 MB when opened.
private struct ActivityCanvas: NSViewRepresentable, Equatable {
    let code: [Double], desktop: [Double], step: Double

    func makeNSView(context: Context) -> ActivityGraphView { ActivityGraphView() }
    func updateNSView(_ v: ActivityGraphView, context: Context) {
        guard v.graph != self else { return }
        v.graph = self; v.needsDisplay = true
    }

    func draw(_ gc: CGContext, _ size: CGSize) {
        let mid = size.height / 2, room = mid - 3
        gc.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.18))
        gc.fill(CGRect(x: 0, y: mid - 0.25, width: size.width, height: 0.5))
        series(gc, code, up: true, color: codeColor, mid: mid, room: room)
        series(gc, desktop, up: false, color: desktopColor, mid: mid, room: room)
    }

    private func series(_ gc: CGContext, _ values: [Double], up: Bool, color: Color, mid: Double, room: Double) {
        let pts = values.enumerated().map { i, v in
            CGPoint(x: Double(i) * step, y: mid + (up ? -1 : 1) * ActivityRules.level(v) * room)
        }
        guard let first = pts.first, let last = pts.last else { return }
        func shade(_ alpha: Double) -> CGColor { NSColor(color).withAlphaComponent(alpha).cgColor }
        // A smooth curve through the middle of each pair of points.
        let line = CGMutablePath(); line.move(to: first)
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i], m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            line.addQuadCurve(to: m, control: a)
        }
        line.addLine(to: last)
        line.addLine(to: CGPoint(x: last.x + step + 2, y: last.y)) // holds the newest value until the next reading
        let area = CGMutablePath(); area.addPath(line)
        area.addLine(to: CGPoint(x: last.x + step + 2, y: mid)); area.addLine(to: CGPoint(x: first.x, y: mid)); area.closeSubpath()
        if let fade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [shade(0.55), shade(0.04)] as CFArray, locations: nil) {
            gc.saveGState(); gc.addPath(area); gc.clip()
            gc.drawLinearGradient(fade, start: CGPoint(x: 0, y: up ? mid - room : mid + room), end: CGPoint(x: 0, y: mid),
                                  options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            gc.restoreGState()
        }
        gc.setStrokeColor(shade(1)); gc.setLineWidth(1.6); gc.setLineCap(.round); gc.setLineJoin(.round)
        gc.addPath(line); gc.strokePath()
        // A bright dot on the newest reading.
        let dot = CGRect(x: last.x - 3, y: last.y - 2.5, width: 5, height: 5)
        gc.setFillColor(shade(0.25)); gc.fillEllipse(in: dot.insetBy(dx: -2, dy: -2))
        gc.setFillColor(shade(1)); gc.fillEllipse(in: dot)
    }
}

private final class ActivityGraphView: NSView {
    var graph: ActivityCanvas?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil } // the tooltip belongs to the SwiftUI view around it
    override func setFrameSize(_ size: NSSize) { if size != frame.size { needsDisplay = true }; super.setFrameSize(size) }
    override func draw(_ dirtyRect: NSRect) {
        guard let gc = NSGraphicsContext.current?.cgContext else { return }
        graph?.draw(gc, bounds.size)
    }
}
