import AppKit
import SwiftUI
import ServiceManagement

let coral = Color(red: 0.85, green: 0.47, blue: 0.34)
let coralText = Color(red: 0.96, green: 0.64, blue: 0.51) // lighter, for contrast on the blur
let claudeAppURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")

/// The spark artwork is read from the installed Claude app, not bundled.
let sparkImage: NSImage? = claudeAppURL.flatMap {
    NSImage(contentsOf: $0.appendingPathComponent("Contents/Resources/TrayIconTemplate@3x.png"))
} ?? NSImage(systemSymbolName: "sparkle", accessibilityDescription: nil)

@MainActor final class PanelState: ObservableObject {
    @Published var open = false
    @Published var notch = CGSize(width: 190, height: 32)
}

/// Notch outline: flares into the screen edge at the top, rounded at the bottom.
struct NotchShape: Shape {
    var top: CGFloat, bottom: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(top, bottom) } set { top = newValue.first; bottom = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: .init(x: r.minX, y: r.minY))
        p.addQuadCurve(to: .init(x: r.minX + top, y: r.minY + top), control: .init(x: r.minX + top, y: r.minY))
        p.addLine(to: .init(x: r.minX + top, y: r.maxY - bottom))
        p.addQuadCurve(to: .init(x: r.minX + top + bottom, y: r.maxY), control: .init(x: r.minX + top, y: r.maxY))
        p.addLine(to: .init(x: r.maxX - top - bottom, y: r.maxY))
        p.addQuadCurve(to: .init(x: r.maxX - top, y: r.maxY - bottom), control: .init(x: r.maxX - top, y: r.maxY))
        p.addLine(to: .init(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: .init(x: r.maxX, y: r.minY), control: .init(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// The system's own behind-window blur, as used by macOS menus and HUDs.
struct Blur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .vibrantDark)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

struct PanelBackground: View {
    let shape: NotchShape
    let open: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque
    var body: some View {
        ZStack {
            // Shadow around the panel only, so it doesn't darken the blur.
            shape.fill(.black).shadow(color: .black.opacity(open ? 0.35 : 0), radius: 10, y: 4)
                .overlay(shape.fill(.black).blendMode(.destinationOut)).compositingGroup()
            if opaque { shape.fill(.black) } else {
                Blur().clipShape(shape)
                shape.fill(.black.opacity(0.5)) // keeps white text readable over bright windows
            }
            shape.stroke(.white.opacity(open ? 0.12 : 0), lineWidth: 1)
        }
    }
}

struct Meter: View {
    let title: String, detail: String
    let percent: Double?
    let open: Bool, warning: Double, critical: Double
    var caption: String? = nil
    /// How much of the period has passed, 0 to 1. Usage left of the mark is on pace.
    var pace: Double? = nil
    var body: some View {
        let v = percent ?? 0
        let color = v >= critical ? Color.red : v >= warning ? .orange : coral
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                Spacer(minLength: 8)
                Text(percent.map { "\(Int($0.rounded()))%" } ?? "–")
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Capsule().fill(color).frame(width: open && v > 0 ? max(5, g.size.width * min(v, 100) / 100) : 0)
                    if let pace {
                        Capsule().fill(.white).frame(width: 2, height: 8)
                            .offset(x: (g.size.width * pace).rounded() - 1)
                            .opacity(open ? 0.85 : 0)
                            .frame(height: 4) // overhang without thickening the bar
                    }
                }
            }
            .frame(height: 4)
            .animation(.spring(response: 0.8, dampingFraction: 0.85).delay(0.15), value: open)
            .animation(.spring(response: 0.6), value: v)
            if let caption {
                Text(caption).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The Claude spark: turns when the panel opens or syncs, and breathes while open.
struct Spark: View {
    let open: Bool, refreshing: Bool
    @State private var angle = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !open || reduceMotion)) { t in
            let wave = reduceMotion ? 0 : sin(t.date.timeIntervalSinceReferenceDate * 2.2)
            Image(nsImage: sparkImage ?? NSImage()).renderingMode(.template).resizable().interpolation(.high)
                .foregroundStyle(coral)
                .scaleEffect(1 + 0.07 * wave)
        }
        .frame(width: 44, height: 44)
        .rotationEffect(.degrees(angle))
        .scaleEffect(open || reduceMotion ? 1 : 0.3)
        .animation(.spring(response: 0.6, dampingFraction: 0.55), value: open)
        .onChange(of: open) { _, on in if on { turn() } }
        .onChange(of: refreshing) { _, on in if on && open { turn() } }
        .padding(-7) // the artwork has a wide transparent margin
        .accessibilityHidden(true)
    }
    private func turn() {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 1.1)) { angle += 360 }
    }
}

struct HoverIcon: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(width: 26, height: 22)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(configuration.isPressed ? 0.26 : hover ? 0.15 : 0)))
            .contentShape(Rectangle()).onHover { hover = $0 }
    }
}

struct NotchView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var state: PanelState
    @AppStorage("secondBar") private var secondBar = "month"
    @State private var contentHeight: CGFloat = 420
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let open = state.open
        ZStack(alignment: .top) {
            // Effects stay on the background only: applied to the text they rasterise and blur it.
            PanelBackground(shape: NotchShape(top: open ? 8 : 0, bottom: open ? 18 : 0), open: open)
            content
                .frame(width: 280)
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { g in
                    Color.clear.onAppear { contentHeight = g.size.height }
                        .onChange(of: g.size.height) { _, h in contentHeight = h }
                })
                .opacity(open ? 1 : 0)
                .frame(width: open ? PanelLayout.panelWidth : state.notch.width, height: open ? contentHeight : state.notch.height, alignment: .top)
                .clipped()
        }
        .frame(width: open ? PanelLayout.panelWidth : state.notch.width + 10, height: open ? contentHeight : state.notch.height, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.78), value: open)
        .animation(.spring(response: 0.35), value: contentHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private func resets(_ l: Limit?) -> String {
        guard let d = l?.resetsAt else { return l == nil ? "Waiting for data" : "Not started" }
        let s = d.timeIntervalSinceNow
        if s <= 0 { return "Resetting now" }
        let m = Int(s / 60), h = m / 60
        let left = h >= 24 ? "\(h / 24)d \(h % 24)h" : h > 0 ? "\(h)h \(m % 60)m" : "\(m)m"
        return "Resets in \(left)"
    }

    private func elapsed(_ l: Limit?, _ length: TimeInterval) -> Double? {
        guard let r = l?.resetsAt else { return nil }
        return min(1, max(0, 1 - r.timeIntervalSinceNow / length))
    }
    private var monthElapsed: Double? {
        guard store.weekly != nil, let m = Calendar.current.dateInterval(of: .month, for: Date()) else { return nil }
        return Date().timeIntervalSince(m.start) / m.duration
    }

    private func meter(_ title: String, _ detail: String, _ p: Double?, caption: String? = nil, pace: Double? = nil) -> Meter {
        Meter(title: title, detail: detail, percent: p, open: state.open, warning: store.warning, critical: store.critical, caption: caption, pace: pace)
    }

    private var content: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    Spark(open: state.open, refreshing: store.refreshing)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(store.account.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(store.account.plan).font(.system(size: 11, weight: .semibold)).foregroundStyle(coralText).fixedSize()
                                .help(store.account.since.map { "Subscribed since " + $0.formatted(.dateTime.month(.wide).year()) } ?? "")
                        }
                        Text(store.account.email).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                meter("Weekly", resets(store.weekly), store.weekly?.percent,
                      caption: store.shares.isEmpty ? nil
                        : store.shares.map { "\($0.name) \(Int($0.percentOfLimit))%" }.joined(separator: "  ·  "),
                      pace: elapsed(store.weekly, 7 * 86400))
                    .help("The white mark shows how much of the week has passed.")
                meter("Monthly", "Estimate since \(store.month.trackedSince.formatted(.dateTime.month(.abbreviated).day()))",
                      store.weekly == nil ? nil : store.month.percent(), pace: monthElapsed)
                    .help("Claude has no monthly limit. This compares the weekly usage seen by this app with a month of weekly allowances.")
                meter("Session", resets(store.session), store.session?.percent, pace: elapsed(store.session, 5 * 3600))
                    .help("The white mark shows how much of the 5-hour session has passed.")
                if let c = store.credits { meter("Credits", "Extra usage this month", c.percent) }

                HStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(store.error != nil ? .orange : store.claudeRunning ? .green : .gray).frame(width: 6, height: 6)
                            .help(store.claudeRunning ? "Claude is open" : "Claude is closed")
                        Text(store.error ?? store.fetchedAt.map { "Synced \(ago($0, ctx.date))" } ?? "Syncing…").monospacedDigit()
                    }
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Button { store.refresh() } label: {
                        Image(systemName: "arrow.clockwise")
                            .rotationEffect(.degrees(store.refreshing && !reduceMotion ? 360 : 0))
                            .animation(store.refreshing ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: store.refreshing)
                    }
                    .disabled(store.refreshing).help("Sync now").accessibilityLabel("Sync now")
                    Button { if let u = claudeAppURL { NSWorkspace.shared.open(u) } } label: { Image(systemName: "arrow.up.forward.app") }
                        .disabled(claudeAppURL == nil).help("Open Claude").accessibilityLabel("Open Claude")
                    Menu {
                        Picker("Second menu bar meter", selection: $secondBar) {
                            Text("Monthly").tag("month"); Text("Current session").tag("session")
                        }
                        Toggle("Open at login", isOn: Binding(get: { atLogin }, set: { on in
                            if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                            atLogin = SMAppService.mainApp.status == .enabled
                        }))
                        Divider()
                        Button("Quit") { NSApp.terminate(nil) }
                    } label: { Image(systemName: "gearshape") }
                    .menuStyle(.button).menuIndicator(.hidden).fixedSize().help("Settings").accessibilityLabel("Settings")
                }
                .buttonStyle(HoverIcon()).font(.system(size: 12))
            }
            .padding(.horizontal, 16).padding(.bottom, 13)
            .padding(.top, 14)
        }
    }

    private func ago(_ d: Date, _ now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(d)))
        return s < 60 ? "\(s)s ago" : s < 3600 ? "\(s / 60)m ago" : "\(s / 3600)h ago"
    }
}
