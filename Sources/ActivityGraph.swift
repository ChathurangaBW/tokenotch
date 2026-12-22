import SwiftUI

/// Cool colours that stand out from the warm usage bars.
let codeColor = Color(red: 0.30, green: 0.86, blue: 1.0)
let desktopColor = Color(red: 0.66, green: 0.58, blue: 1.0)

/// A live up-and-down graph of what Claude Code (above the line) and the Claude app (below it) are doing right now.
struct ActivityGraph: View {
    @ObservedObject var monitor: ActivityMonitor
    let open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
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
            .frame(height: 58)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .help("How hard Claude Code and the Claude app are working on this Mac. This is not your usage limit.")
            .accessibilityElement()
            .accessibilityLabel("CPU activity")
            .accessibilityValue("Claude Code \(ActivityRules.label(percent: monitor.latest.code, running: monitor.latest.codeRunning)), Claude \(ActivityRules.label(percent: monitor.latest.desktop, running: monitor.latest.desktopRunning))")
        }
    }

    private func legend(_ name: String, _ color: Color, _ percent: Double, _ running: Bool) -> some View {
        HStack(spacing: 4) {
            Circle().fill(running ? color : color.opacity(0.35)).frame(width: 6, height: 6)
            Text("\(name) \(ActivityRules.label(percent: percent, running: running))").monospacedDigit()
        }
        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.8)).lineLimit(1).fixedSize()
    }
}

/// The graph itself. It only redraws when the readings change, not while it glides.
private struct ActivityCanvas: View, Equatable {
    let code: [Double], desktop: [Double], step: Double

    var body: some View { Canvas { gc, size in draw(&gc, size) } }

    private func draw(_ gc: inout GraphicsContext, _ size: CGSize) {
        let mid = size.height / 2, room = mid - 3
        gc.fill(Path(CGRect(x: 0, y: mid - 0.25, width: size.width, height: 0.5)), with: .color(.white.opacity(0.18)))
        series(&gc, size, code, up: true, color: codeColor, mid: mid, room: room)
        series(&gc, size, desktop, up: false, color: desktopColor, mid: mid, room: room)
    }

    private func series(_ gc: inout GraphicsContext, _ size: CGSize, _ values: [Double], up: Bool, color: Color,
                        mid: Double, room: Double) {
        let pts = values.enumerated().map { i, v in
            CGPoint(x: Double(i) * step, y: mid + (up ? -1 : 1) * ActivityRules.level(v) * room)
        }
        guard let first = pts.first, let last = pts.last else { return }
        // A smooth curve through the middle of each pair of points.
        var line = Path(); line.move(to: first)
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i], m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            line.addQuadCurve(to: m, control: a)
        }
        line.addLine(to: last)
        line.addLine(to: CGPoint(x: last.x + step + 2, y: last.y)) // holds the newest value until the next reading
        var area = line
        area.addLine(to: CGPoint(x: last.x + step + 2, y: mid)); area.addLine(to: CGPoint(x: first.x, y: mid)); area.closeSubpath()
        let edge = CGPoint(x: 0, y: up ? mid - room : mid + room)
        gc.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.55), color.opacity(0.04)]),
                                            startPoint: edge, endPoint: CGPoint(x: 0, y: mid)))
        gc.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        // A bright dot on the newest reading.
        let dot = CGRect(x: last.x - 3, y: last.y - 2.5, width: 5, height: 5)
        gc.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(color.opacity(0.25)))
        gc.fill(Path(ellipseIn: dot), with: .color(color))
    }
}
