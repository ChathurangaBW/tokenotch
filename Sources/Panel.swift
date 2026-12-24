import AppKit
import ServiceManagement
import SwiftUI

let coral = Color(red: 0.85, green: 0.47, blue: 0.34)
let coralText = Color(red: 0.96, green: 0.64, blue: 0.51) // lighter, for contrast on the blur
let claudeAppURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")

/// The spark artwork is read from the installed Claude app, not bundled.
@MainActor let sparkImage: NSImage? = claudeAppURL.flatMap {
    NSImage(contentsOf: $0.appendingPathComponent("Contents/Resources/TrayIconTemplate@3x.png"))
} ?? NSImage(systemSymbolName: "sparkle", accessibilityDescription: nil)

/// Whether the panel is open, and the size it grows from when it opens.
@MainActor final class PanelState: ObservableObject {
    @Published var open = false
    @Published var notch = CGSize(width: 190, height: 32)
    /// Live readings for the activity graph; sampled while the dropdown is open or the menu bar shows the session line.
    let activity = ActivityMonitor()
}

/// The system's own see-through material: Liquid Glass on macOS 26, where the older blur is drawn as flat grey, and that blur before it.
struct Glass: NSViewRepresentable {
    static let radius: CGFloat = 18
    /// Liquid Glass darkens what is behind it by itself, so nothing is added to it.
    static var isLiquid: Bool {
        #if canImport(AppKit, _version: 2600)
        if #available(macOS 26, *) { return true }
        #endif
        return false
    }
    func makeNSView(context: Context) -> NSView {
        #if canImport(AppKit, _version: 2600) // needs the macOS 26 SDK
        if #available(macOS 26, *) {
            let v = NSGlassEffectView()
            v.cornerRadius = Self.radius
            v.appearance = NSAppearance(named: .darkAqua)
            return v
        }
        #endif
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .vibrantDark)
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

/// The panel's backdrop: plain Liquid Glass, the older blur with a dimming layer, or solid black when Reduce Transparency is on.
struct PanelBackground: View {
    let open: Bool
    private let shape = RoundedRectangle(cornerRadius: Glass.radius, style: .continuous)
    @Environment(\.accessibilityReduceTransparency) private var opaque
    var body: some View {
        ZStack {
            // Shadow around the panel only, so it doesn't darken the glass.
            shape.fill(.black).shadow(color: .black.opacity(open ? 0.35 : 0), radius: 10, y: 4)
                .overlay(shape.fill(.black).blendMode(.destinationOut)).compositingGroup()
            if opaque { shape.fill(.black) } else {
                Glass().clipShape(shape)
                // The older blur needs dimming to keep white text readable over bright windows.
                if !Glass.isLiquid { shape.fill(.black.opacity(0.5)) }
            }
            if opaque || !Glass.isLiquid { shape.strokeBorder(.white.opacity(open ? 0.14 : 0), lineWidth: 1) } // Liquid Glass has its own edge
        }
    }
}

/// A labelled usage bar that turns orange and red at Claude's own warning levels.
struct Meter: View {
    let title: String, detail: String
    let percent: Double?
    let open: Bool, warning: Double, critical: Double
    var caption: String? = nil
    /// How much of the period has passed, 0 to 1. Usage left of the mark is on pace.
    var pace: Double? = nil
    @AppStorage("theme") private var theme = "default"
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
                    // The stripes sweep in from the left when the Christmas theme is chosen.
                    Capsule().fill(color)
                        .overlay(Capsule().fill(ImagePaint(image: Image(nsImage: candyStripes))).mask(alignment: .leading) {
                            Rectangle().scaleEffect(x: theme == "christmas" && v < warning ? 1 : 0, anchor: .leading)
                        })
                        .frame(width: open && v > 0 ? max(5, g.size.width * min(v, 100) / 100) : 0)
                        .animation(.easeInOut(duration: 0.7), value: theme)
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

/// Borderless icon button for the panel's footer, highlighted on hover and press.
struct HoverIcon: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(width: 26, height: 22)
            .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(configuration.isPressed ? 0.26 : hover ? 0.15 : 0)))
            .contentShape(Rectangle()).onHover { hover = $0 }
    }
}

/// Capsule button for the sign-in prompts; dims itself when disabled.
struct PillButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 11, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.32 : hover && enabled ? 0.24 : 0.16)))
            .opacity(enabled ? 1 : 0.45).contentShape(Capsule()).onHover { hover = $0 }
    }
}

/// The panel itself: grows out of the menu bar icon and shows the selected account.
struct NotchView: View {
    @ObservedObject var manager: AccountManager
    @ObservedObject var state: PanelState
    private var store: UsageStore { manager.selected }
    @AppStorage("secondBar") private var secondBar = "session"
    @AppStorage("menuBarActivity") private var menuBarActivity = false
    @AppStorage("theme") private var theme = "default"
    @State private var contentHeight: CGFloat = 420
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let open = state.open
        ZStack(alignment: .top) {
            // Effects stay on the background only: applied to the text they rasterise and blur it.
            PanelBackground(open: open).opacity(open ? 1 : 0)
            if theme == "christmas" {
                ZStack(alignment: .bottom) {
                    Snow(open: open)
                    SnowDrift().fill(.white.opacity(0.85)).frame(height: 9)
                }
                .opacity(open ? 1 : 0).clipShape(RoundedRectangle(cornerRadius: Glass.radius, style: .continuous))
                .transition(.opacity)
            }
            content
                .frame(width: PanelLayout.panelWidth)
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { g in
                    Color.clear.onAppear { contentHeight = g.size.height }
                        .onChange(of: g.size.height) { _, h in contentHeight = h }
                })
                .opacity(open ? 1 : 0)
                .frame(width: open ? PanelLayout.panelWidth : state.notch.width, height: open ? contentHeight : state.notch.height, alignment: .top)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .frame(width: open ? PanelLayout.panelWidth : state.notch.width + 10, height: open ? contentHeight : state.notch.height, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.78), value: open)
        .animation(.easeInOut(duration: 0.8), value: theme)
        .animation(.spring(response: 0.35), value: contentHeight)
        .padding(.top, PanelLayout.menuBarGap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: open) { _, on in
            if on { atLogin = SMAppService.mainApp.status == .enabled; manager.checkLive() } }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private var themeSwap: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .offset(y: -40).combined(with: .opacity),
                                              removal: .scale(scale: 0.2).combined(with: .opacity))
    }

    /// Closes the dropdown, which floats above ordinary windows, and then shows About.
    private func showAbout() {
        (NSApp.delegate as? AppDelegate)?.close()
        AppInfo.showAbout()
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
        TimelineView(.periodic(from: .now, by: state.open ? 1 : 3600)) { ctx in
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    // Clawd drops in with a bounce while the spark shrinks away, and the other way round.
                    ZStack {
                        if theme == "christmas" { SantaClawd(open: state.open).transition(themeSwap) }
                        else { Spark(open: state.open, refreshing: store.refreshing).transition(themeSwap) }
                    }
                    .animation(reduceMotion ? .easeInOut(duration: 0.3) : .spring(response: 0.55, dampingFraction: 0.55), value: theme)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline) {
                            accountMenu
                            Spacer(minLength: 8)
                            Text(store.signedOut ? "" : store.account.plan).font(.system(size: 11, weight: .semibold)).foregroundStyle(coralText).fixedSize()
                                .help(store.account.since.map { "Subscribed since " + $0.formatted(.dateTime.month(.wide).year()) } ?? "")
                        }
                        Text(store.signedOut ? "Not signed in" : store.account.email).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                ActivityGraph(monitor: state.activity, open: state.open)

                if manager.signIn != nil { signInView }
                else if manager.cliMissing { prompt("Claude Code isn't installed", "Tokenotch uses it to sign in and read your usage.") {
                    Button("Get Claude Code") { NSWorkspace.shared.open(URL(string: "https://code.claude.com/docs/en/setup")!) } } }
                else if store.signedOut || store.expired { prompt(store.expired ? "Your sign-in has expired" : "Sign in to see your usage",
                    "Opens Claude's sign-in page in your browser.") {
                    Button("Sign In") { manager.beginSignIn(store) }
                    Button("Use SSO") { manager.beginSignIn(store, sso: true) } } }
                else { meters }

                HStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(store.error != nil || manager.notice != nil ? .orange : store.claudeRunning ? .green : .gray).frame(width: 6, height: 6)
                            .help(store.claudeRunning ? "Claude is open" : "Claude is closed")
                        Text(manager.notice ?? store.error ?? status(ctx.date)).monospacedDigit().lineLimit(2)
                    }
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Button { manager.refresh(.manual) } label: {
                        Image(systemName: "arrow.clockwise")
                            .rotationEffect(.degrees(store.refreshing && !reduceMotion ? 360 : 0))
                            .animation(store.refreshing ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: store.refreshing)
                    }
                    .disabled(store.refreshing).help("Sync now").accessibilityLabel("Sync now")
                    Button { NSWorkspace.shared.open(claudeAppURL ?? URL(string: "https://claude.ai")!) } label: { Image(systemName: "arrow.up.forward.app") }
                        .help("Open Claude").accessibilityLabel("Open Claude")
                    Menu {
                        Text(AppInfo.versionLine)
                        Button("About Tokenotch…") { showAbout() }
                        Button("Tokenotch on GitHub") { NSWorkspace.shared.open(AppInfo.repo) }
                        Divider()
                        Picker("Menu bar shows", selection: $secondBar) {
                            Text("Session and Weekly").tag("session"); Text("Weekly and Monthly").tag("month")
                        }
                        Toggle("Activity line in menu bar", isOn: $menuBarActivity).disabled(secondBar == "month")
                        Picker("Theme", selection: $theme) {
                            Text("Standard").tag("default"); Text("Christmas").tag("christmas")
                        }
                        Toggle("Live sync with Claude Code", isOn: Binding(get: { manager.liveOn }, set: { manager.setLive($0) }))
                        Toggle("Open at login", isOn: Binding(get: { atLogin }, set: { on in
                            do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                            catch { manager.show("Couldn't change Open at login") }
                            atLogin = SMAppService.mainApp.status == .enabled
                            if on && SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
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

    @ViewBuilder private var meters: some View {
        meter("Weekly", resets(store.weekly), store.weekly?.percent,
              caption: store.shares.isEmpty ? nil
                : store.shares.map { "\($0.name) \(Int($0.percentOfLimit))%" }.joined(separator: "  ·  "),
              pace: elapsed(store.weekly, 7 * 86400))
            .help("The white mark shows how much of the week has passed.")
        meter("Monthly", "Estimate since \(store.month.since().formatted(.dateTime.month(.abbreviated).day()))",
              store.weekly == nil ? nil : store.month.percent(), pace: monthElapsed)
            .help("Claude has no monthly limit. This compares the weekly usage seen by this app with a month of weekly allowances.")
        meter("Session", resets(store.session), store.session?.percent, pace: elapsed(store.session, 5 * 3600))
            .help("The white mark shows how much of the 5-hour session has passed.")
        if let c = store.credits { meter("Credits", "Extra usage this month", c.percent) }
    }

    private func status(_ now: Date) -> String {
        if manager.signIn != nil { return "Waiting for sign-in" }
        if manager.cliMissing || store.signedOut || store.expired { return "Not syncing" }
        return store.fetchedAt.map { (store.isLive ? "Live · " : "Synced ") + ago($0, now) } ?? "Syncing…"
    }

    private func label(_ s: UsageStore) -> String {
        if s.signedOut { return s.dir == nil ? "Claude Code (signed out)" : "Signed out" }
        let who = s.account.email.isEmpty ? s.account.name : s.account.email
        return who + (s.weekly.map { "  ·  \(Int($0.percent.rounded()))% weekly" } ?? "")
    }

    private var accountMenu: some View {
        Menu {
            ForEach(manager.stores, id: \.id) { s in
                Toggle(label(s), isOn: Binding(get: { s === store }, set: { _ in manager.select(s) }))
            }
            Divider()
            Menu("Add Account") {
                Button("Claude Subscription…") { manager.beginSignIn() }
                Button("Single Sign-On (SSO)…") { manager.beginSignIn(sso: true) }
            }.disabled(manager.signIn != nil || manager.cliMissing)
            let added = manager.stores.filter { $0.dir != nil }
            if !added.isEmpty {
                Menu("Remove Account") {
                    ForEach(added, id: \.id) { s in Button(s.signedOut ? "Signed out" : s.account.email) { manager.remove(s) } }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(store.signedOut ? "Claude" : store.account.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.7)
            }.contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("Switch or add accounts").accessibilityLabel("Account: \(store.account.name)")
    }

    private func prompt(_ title: String, _ detail: String, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) { buttons() }.buttonStyle(PillButton()).padding(.top, 5)
        }
    }

    private var signInView: some View {
        prompt("Finish signing in in your browser",
               "It uses the Claude account your browser is signed in to. For another account, open the link in a private window, then paste the code it shows.") {
            Button("Copy Link") {
                guard let u = manager.signIn?.url else { return }
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(u.absoluteString, forType: .string)
            }.disabled(manager.signIn?.url == nil)
            Button("Paste Code") { manager.submit(code: NSPasteboard.general.string(forType: .string) ?? "") }
            Button("Cancel") { manager.cancelSignIn() }
        }
    }

    private func ago(_ d: Date, _ now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(d)))
        return s < 60 ? "\(s)s ago" : s < 3600 ? "\(s / 60)m ago" : s < 172_800 ? "\(s / 3600)h ago" : "\(s / 86400)d ago"
    }
}
