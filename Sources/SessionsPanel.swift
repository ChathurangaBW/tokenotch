import AppKit
import SwiftUI

/// Reports the pointer arriving and leaving, also in a panel that isn't the key window of an app that isn't active,
/// where SwiftUI's `onHover` can stay silent.
struct HoverArea: NSViewRepresentable {
    let onChange: (Bool) -> Void

    final class Area: NSView {
        var onChange: (Bool) -> Void = { _ in }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { onChange(true) }
        override func mouseExited(with event: NSEvent) { onChange(false) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil } // clicks and tooltips belong to what is in front
    }

    func makeNSView(context: Context) -> Area { let v = Area(); v.onChange = onChange; return v }
    func updateNSView(_ v: Area, context: Context) { v.onChange = onChange }
}

/// The list of open Claude Code sessions, shown beside the dropdown.
struct SessionsView: View {
    @ObservedObject var manager: AccountManager
    @ObservedObject var state: PanelState
    @ObservedObject var monitor: ActivityMonitor
    let onReveal: (String) -> Void
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let visible = state.sessionsShown && shown
        content
            .frame(width: PanelLayout.sideWidth)
            .fixedSize(horizontal: false, vertical: true)
            .background(PanelBackground(open: true))
            .background(HoverArea { over in state.hovering { $0.overPanel = over } })
            .opacity(visible ? 1 : 0)
            .scaleEffect(visible || reduceMotion ? 1 : 0.94, anchor: .topTrailing)
            .offset(x: visible || reduceMotion ? 0 : 24)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.28, dampingFraction: 0.75), value: visible)
            .padding(.top, PanelLayout.menuBarGap)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea()
            .onAppear { shown = true }
    }

    private var content: some View {
        // Drawn again with every reading, once a second, which keeps the ages current.
        let all = monitor.latest.sessions, list = SessionRules.visible(all), now = Date()
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Sessions").font(.system(size: 12, weight: .semibold))
                    .help("Claude Code sessions open on this Mac\nA filled green dot is working, a hollow one is idle\nRest on a row for its details")
                Spacer(minLength: 8)
                Text("\(all.count) open · \(monitor.latest.codeWorking) working").font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
            }
            .padding(.horizontal, 8)
            if all.isEmpty { note("No Claude Code sessions are open.") }
            VStack(spacing: 5) {
                ForEach(list.rows) { s in
                    SessionRow(info: s, live: manager.liveOn ? s.sessionID.flatMap { LiveFeed.sample(session: $0) } : nil, now: now, onReveal: onReveal)
                }
            }
            if list.hidden > 0 {
                let listed = Set(list.rows.map(\.id))
                note("And \(list.hidden) more").help(all.filter { !listed.contains($0.id) }.map(SessionRules.name).joined(separator: "\n"))
            }
            if !manager.liveOn && !all.isEmpty {
                note("Turn on Live sync to see model and context")
                    .help("Gear > Live sync with Claude Code\nAdds each session's model and context after its next reply")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 13)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)).padding(.horizontal, 8)
    }
}

/// One session: its name and state, with Live sync its model and how full its context is, then its folder and CPU use.
private struct SessionRow: View {
    let info: SessionInfo
    let live: LiveSample?
    let now: Date
    let onReveal: (String) -> Void
    @State private var hover = false

    var body: some View {
        let state = (info.working ? "Working" : "Idle") + (info.since.map { " " + SessionRules.age($0, now: now) } ?? "")
        Button { if let f = info.folder { onReveal(f) } } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    // Filled or hollow, so the two states don't differ by colour alone.
                    Circle().fill(info.working ? .green : .clear).overlay(Circle().strokeBorder(info.working ? .green : .white.opacity(0.6), lineWidth: 1.5))
                        .frame(width: 7, height: 7)
                    Text(SessionRules.name(info)).font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 8)
                    Text(state).fixedSize()
                }
                if live?.model != nil || live?.context != nil { context.padding(.leading, 13) }
                HStack {
                    Text(info.folder.map { SessionRules.folder($0, home: FileManager.default.homeDirectoryForCurrentUser.path) } ?? "")
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    if let cpu = SessionRules.cpu(info.cpu, hasContext: live?.context != nil) { Text("CPU \(Int(cpu.rounded()))%").fixedSize() }
                }
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.75))
                .padding(.leading, 13)
            }
            .font(.system(size: 11)).monospacedDigit().foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(hover ? 0.16 : 0.08)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(hover ? 0.5 : 0), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(HoverArea { hover = $0 })
        .help(HoverText.session(info, model: live?.model, context: live?.context, now: now))
        .accessibilityElement(children: .combine)
    }

    /// The model, and how full the session's context is, which is what tells when to compact or start over.
    private var context: some View {
        HStack(spacing: 8) {
            if let model = live?.model { Text(model) }
            if let p = live?.context {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        Capsule().fill(SessionRules.nearlyFull(p) ? .orange : codeColor).frame(width: g.size.width * min(max(p, 0), 100) / 100)
                    }
                }
                .frame(minWidth: 40).frame(height: 5)
                Text("context \(Int(p.rounded()))%").fixedSize()
            }
        }
        .padding(.vertical, 1)
    }
}

extension AppDelegate {
    /// Opens or closes the sessions panel beside the dropdown. Its window and views exist only while it is showing.
    func showSessions(_ show: Bool) {
        sideHiding?.cancel(); sideHiding = nil
        guard show, state.open, let screen = panel.screen ?? NSScreen.main else {
            guard let side = sidePanel else { return }
            let hide = DispatchWorkItem { MainActor.assumeIsolated { [weak self] in
                self?.panel.removeChildWindow(side); side.orderOut(nil); side.contentView = nil; self?.sidePanel = nil } }
            sideHiding = hide // the view fades out first
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: hide)
            return
        }
        guard sidePanel == nil else { return } // still there from a moment ago; its view follows `sessionsShown`
        let side = NotchPanel(contentRect: PanelLayout.sideFrame(screen: screen.frame, main: panel.frame),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        side.isOpaque = false; side.backgroundColor = .clear; side.hasShadow = false
        side.level = panel.level; side.collectionBehavior = panel.collectionBehavior
        side.hidesOnDeactivate = false; side.isReleasedWhenClosed = false
        side.allowsToolTipsWhenApplicationIsInactive = true
        side.colorSpace = .sRGB
        side.onEscape = { [weak self] in self?.close() }
        let host = NSHostingView(rootView: SessionsView(manager: manager, state: state, monitor: state.activity) { [weak self] folder in
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder, isDirectory: true)])
            self?.close()
        })
        host.sizingOptions = []; host.safeAreaRegions = []
        side.contentView = host
        sidePanel = side
        panel.addChildWindow(side, ordered: .below)
    }
}
