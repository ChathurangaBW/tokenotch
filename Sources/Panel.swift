import AppKit
import ServiceManagement
import SwiftUI

let coral = Color(red: 0.85, green: 0.47, blue: 0.34)
let coralText = Color(red: 0.96, green: 0.64, blue: 0.51) // lighter, for contrast on the blur
let claudeAppURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")

/// Clawd's shape for the menu bar, with holes for his eyes. The dropdown draws its own, so that he can move.
@MainActor let clawdImage: NSImage? = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png").flatMap(NSImage.init(contentsOf:)).map {
    $0.size = NSSize(width: 18, height: 14); return $0
}

/// Whether the panel is open, and the size it grows from when it opens.
@MainActor final class PanelState: ObservableObject {
    @Published var open = false
    /// The theme in use today; the app delegate keeps it up to date.
    @Published var theme = Theme.current(UserDefaults.standard.string(forKey: "theme"))
    @Published var notch = CGSize(width: 190, height: 32)
    /// Live readings for the activity graph; sampled while the dropdown is open or the menu bar shows the session line.
    let activity = ActivityMonitor()

    /// Whether the sessions panel is showing beside the dropdown.
    @Published private(set) var sessionsShown = false
    /// Whether a click is keeping it open.
    @Published private(set) var sessionsPinned = false
    private var hover = SessionsHover()
    private var hoverWork: DispatchWorkItem?

    /// Takes a change of where the pointer is, or of the pin, and shows or hides the sessions panel after its delay.
    func hovering(_ change: (inout SessionsHover) -> Void) {
        guard open else { return } // the closing dropdown can still report the pointer
        change(&hover)
        sessionsPinned = hover.pinned
        hoverWork?.cancel(); hoverWork = nil
        guard let delay = hover.delay(shown: sessionsShown) else { return }
        let show = hover.wanted
        let work = DispatchWorkItem { MainActor.assumeIsolated { [weak self] in self?.sessionsShown = show } }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Hides the sessions panel at once and forgets the pointer and the pin, for when the dropdown closes.
    func resetSessions() {
        hoverWork?.cancel(); hoverWork = nil
        hover = SessionsHover()
        sessionsShown = false
        sessionsPinned = false
    }
}

/// The system's own see-through material: Liquid Glass on macOS 26, where the older blur is drawn as flat grey, and that blur before it.
struct Glass: NSViewRepresentable {
    static let radius: CGFloat = 18
    /// Liquid Glass darkens what is behind it by itself, but not enough over a white page.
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

/// The panel's backdrop: Liquid Glass with its bright parts held back, the older blur with a dimming layer, or solid black when Reduce Transparency is on.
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
                // Keeps the text readable over bright windows. Liquid Glass only has its bright parts held back, so it stays clear over
                // everything else; the older blur is dimmed as a whole.
                if Glass.isLiquid { shape.fill(Color(white: 0.2)).opacity(0.85).blendMode(.darken) } else { shape.fill(.black.opacity(0.5)) }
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
    let theme: Theme
    var caption: String? = nil
    /// How much of the period has passed, 0 to 1. Usage left of the mark is on pace.
    var pace: Double? = nil
    /// Keeps the previous season's bar while it sweeps out.
    @State private var last: Bar?
    var body: some View {
        let v = percent ?? 0
        let level = v >= critical ? 2 : v >= warning ? 1 : 0
        let color = [coral, .orange, .red][level]
        let drawn = level == 0 ? Look.of(theme).bar : nil // a warning is always plain orange or red
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                Spacer(minLength: 8)
                Text(percent.map { "\(Int($0.rounded()))%" } ?? "–")
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    // Changes at once. Rolling digits while the panel moves would leave every size they pass through in memory for good.
                    .contentTransition(.identity)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    // A season's bar sweeps in from the left when its theme is chosen.
                    Capsule().fill(color).opacity(drawn == nil ? 1 : 0)
                        .overlay {
                            Capsule().fill(ImagePaint(image: Image(nsImage: candyStripes[level]))).mask(alignment: .leading) {
                                Rectangle().scaleEffect(x: theme == .christmas ? 1 : 0, anchor: .leading)
                            }
                        }
                        .overlay(alignment: .topLeading) {
                            if let bar = (drawn ?? last), level == 0 {
                                Image(nsImage: bar.tile).resizable(resizingMode: .tile).interpolation(.none)
                                    .frame(height: bar.tile.size.height)
                                    .mask(alignment: .leading) { Rectangle().scaleEffect(x: drawn == nil ? 0 : 1, anchor: .leading) }
                                    .offset(y: bar.top)
                            }
                        }
                        .overlay(alignment: .trailing) {
                            if let tip = drawn?.tip { Image(nsImage: tip).interpolation(.none).offset(x: tip.size.width / 2).transition(.opacity) }
                        }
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
        .onChange(of: theme, initial: true) { _, new in if let bar = Look.of(new).bar { last = bar } }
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
    /// The one to choose: in Clawd's colour.
    var main = false
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 11, weight: main ? .semibold : .medium)).lineLimit(1).fixedSize().padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(main ? .black : .white)
            .background(Capsule().fill(main ? coralText.opacity(configuration.isPressed ? 0.75 : hover && enabled ? 0.9 : 1)
                                            : .white.opacity(configuration.isPressed ? 0.32 : hover && enabled ? 0.24 : 0.16)))
            .opacity(enabled ? 1 : 0.45).contentShape(Capsule()).onHover { hover = $0 }
    }
}

/// The panel itself: grows out of the menu bar icon and shows the selected account.
struct NotchView: View {
    @ObservedObject var manager: AccountManager
    @ObservedObject var updater: Updater
    @ObservedObject var state: PanelState
    private var store: UsageStore { manager.selected }
    private var theme: Theme { state.theme }
    @State private var contentHeight: CGFloat = 420
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @AppStorage("cpuGraph") private var cpuGraph = true
    @StateObject private var menus = OpenMenus()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let open = state.open
        ZStack(alignment: .top) {
            // Effects stay on the background only: applied to the text they rasterise and blur it.
            PanelBackground(open: open).opacity(open ? 1 : 0)
            if theme != .standard {
                ZStack(alignment: .bottom) {
                    Snow(open: open, look: .of(theme))
                    Ground(look: .of(theme))
                }
                .id(theme)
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

    private func resets(_ l: Limit?) -> String {
        guard let d = l?.resetsAt else { return l == nil ? "Waiting for data" : "Not started" }
        let s = d.timeIntervalSinceNow
        if s <= 0 { return "Resetting now" }
        return "Resets in \(span(s))"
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
        Meter(title: title, detail: detail, percent: p, open: state.open, warning: store.warning, critical: store.critical, theme: theme, caption: caption, pace: pace)
    }

    private var content: some View {
        TimelineView(.periodic(from: .now, by: state.open ? 1 : 3600)) { ctx in
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    // The new theme's Clawd drops in with a bounce while the other one shrinks away.
                    ZStack {
                        Clawd(open: state.open, refreshing: store.refreshing, theme: theme).id(theme).transition(themeSwap)
                            .help("Clawd, keeping an eye on your limits\nGear > Theme dresses him up")
                    }
                    .animation(reduceMotion ? .easeInOut(duration: 0.3) : .spring(response: 0.55, dampingFraction: 0.55), value: theme)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline) {
                            accountMenu
                            Spacer(minLength: 8)
                            Text(store.signedOut ? "" : store.account.plan).font(.system(size: 11, weight: .semibold)).foregroundStyle(coralText).fixedSize()
                                .help(store.account.since.map { "Your Claude plan\nSubscribed since " + $0.formatted(.dateTime.month(.wide).year()) } ?? "Your Claude plan")
                        }
                        Text(store.signedOut ? "Not signed in" : store.account.email).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1).truncationMode(.middle)
                            .help(store.signedOut ? "Use Sign In below" : "The account these limits belong to\n" + store.account.email)
                    }
                }
                ActivityGraph(monitor: state.activity, open: state.open, cpu: cpuGraph, sessionsShown: state.sessionsShown, sessionsPinned: state.sessionsPinned,
                              onHover: { over in state.hovering { $0.overLine = over } },
                              onClick: { state.hovering { $0.toggle() } })

                if manager.signIn != nil { signInView }
                else if manager.cliMissing { prompt("Claude Code isn't installed", "Tokenotch uses it to sign in and read your usage.") {
                    Button("Get Claude Code") { NSWorkspace.shared.open(URL(string: "https://code.claude.com/docs/en/setup")!) } } }
                else if store.signedOut || store.expired { prompt(store.expired ? "Your sign-in has expired" : "Sign in to see your usage",
                    "Opens Claude's sign-in page in your browser.") {
                    Button("Sign In") { manager.beginSignIn(store) }
                    Button("Use SSO") { manager.beginSignIn(store, sso: true) } } }
                else { meters }
                if updater.state != .none { updateRow }

                HStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(store.error != nil || manager.notice != nil ? .orange : store.claudeRunning ? .green : .gray).frame(width: 6, height: 6)
                            .help(store.claudeRunning ? "Green: the Claude app is open" : "Grey: the Claude app is closed")
                        Text(manager.notice ?? store.error ?? status(ctx.date)).monospacedDigit().lineLimit(2)
                            .help(syncHelp(ctx.date))
                    }
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Button { manager.refresh(.manual) } label: {
                        Image(systemName: "arrow.clockwise")
                            .rotationEffect(.degrees(store.refreshing && !reduceMotion ? 360 : 0))
                            .animation(store.refreshing ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: store.refreshing)
                            .geometryGroup() // or a line that appears above as it starts to spin makes it go up and down as well
                    }
                    .disabled(store.refreshing).help("Sync now\nAsks Claude Code for your latest usage").accessibilityLabel("Sync now")
                    Button { NSWorkspace.shared.open(claudeAppURL ?? URL(string: "https://claude.ai")!) } label: { Image(systemName: "arrow.up.forward.app") }
                        .help(claudeAppURL == nil ? "Open claude.ai in your browser" : "Open the Claude app").accessibilityLabel("Open Claude")
                    GearMenu(model: menus.held(.init(liveOn: manager.liveOn, atLogin: atLogin, update: updater.state.release?.version)), manager: manager, updater: updater, atLogin: $atLogin).equatable()
                }
                .buttonStyle(HoverIcon()).font(.system(size: 12))
            }
            // The rest slides up as the graph fades out, in step with the panel's height.
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.35), value: cpuGraph)
            .padding(.horizontal, 16).padding(.bottom, 13)
            .padding(.top, 14)
        }
    }

    /// A new version, with the button that installs it.
    @ViewBuilder private var updateRow: some View {
        switch updater.state {
        case .none: EmptyView()
        case .available(let r):
            HStack(spacing: 6) {
                Text("Version \(r.version)").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Button("What's New") { NSWorkspace.shared.open(Release.page) }.buttonStyle(PillButton()).help("Opens the release notes in your browser")
                Button("Update") { Task { await updater.install() } }.buttonStyle(PillButton(main: true)).help("Downloads it, checks it and restarts Tokenotch")
            }
        case .installing(let r):
            Text("Updating to \(r.version)…").font(.system(size: 12, weight: .semibold)).lineLimit(1).frame(height: 22)
        case .failed(let r, let why):
            prompt("Couldn't update to \(r.version)", why) {
                Button("Try Again") { Task { await updater.install() } }
                Button("Download It Yourself") { NSWorkspace.shared.open(Release.page) }
            }
        }
    }

    @ViewBuilder private var meters: some View {
        meter("Weekly", resets(store.weekly), store.weekly?.percent,
              caption: store.shares.isEmpty ? nil
                : store.shares.map { "\($0.name) \(Int($0.percentOfLimit))%" }.joined(separator: "  ·  "),
              pace: elapsed(store.weekly, 7 * 86400))
            .help(HoverText.limit("Weekly limit", percent: store.weekly?.percent, resetsAt: store.weekly?.resetsAt,
                                  elapsed: elapsed(store.weekly, 7 * 86400), warning: store.warning, critical: store.critical))
        meter("Monthly", "Estimate since \(store.month.since().formatted(.dateTime.month(.abbreviated).day()))",
              store.weekly == nil ? nil : store.month.percent(), pace: monthElapsed)
            .help("Monthly estimate\nClaude has no monthly limit, so this adds up the weekly usage this app has seen\n100% is a month's worth of weekly allowances")
        meter("Session", resets(store.session), store.session?.percent, caption: store.pace.text(), pace: elapsed(store.session, 5 * 3600))
            .help(HoverText.limit("Session limit (5 hours)", percent: store.session?.percent, resetsAt: store.session?.resetsAt,
                                  elapsed: elapsed(store.session, 5 * 3600), warning: store.warning, critical: store.critical)
                  + "\nThe estimate under the bar goes by the last 45 minutes")
        if let c = store.credits {
            meter("Credits", "Extra usage this month", c.percent).help("Extra usage beyond your plan's limits, this month")
        }
    }

    private func status(_ now: Date) -> String {
        if manager.signIn != nil { return "Waiting for sign-in" }
        if manager.cliMissing || store.signedOut || store.expired { return "Not syncing" }
        return store.fetchedAt.map { (store.isLive ? "Live · " : "Synced ") + ago($0, now) } ?? "Syncing…"
    }

    /// Where the numbers come from and when they were last new, for the line at the bottom.
    private func syncHelp(_ now: Date) -> String {
        let source = store.isLive ? "Live: from your latest Claude Code reply" : "Asked from Claude Code"
        return (manager.notice ?? store.error).map { $0 + "\n" } .map { $0 + source } ?? store.fetchedAt.map { source + "\nNew " + HoverText.when($0, now: now) } ?? source
    }

    private func label(_ s: UsageStore) -> String {
        if s.signedOut { return s.dir == nil ? "Claude Code (signed out)" : "Signed out" }
        let who = s.account.email.isEmpty ? s.account.name : s.account.email
        return who + (s.weekly.map { "  ·  \(Int($0.percent.rounded()))% weekly" } ?? "")
    }

    private var accountMenu: some View {
        AccountMenu(model: menus.held(.init(
            name: store.signedOut ? "Claude" : store.account.name,
            rows: manager.stores.map { .init(id: $0.id, label: label($0), selected: $0 === store, removable: $0.dir == nil ? nil : $0.signedOut ? "Signed out" : $0.account.email) },
            canAdd: manager.signIn == nil && !manager.cliMissing)), manager: manager).equatable()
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
