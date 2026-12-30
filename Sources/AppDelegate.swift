import AppKit
import Combine
import ServiceManagement
import SwiftUI

/// A borderless panel that can sit over the menu bar and take Escape without activating the app.
final class NotchPanel: NSPanel {
    var onEscape: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } // may cover the menu bar
    override func cancelOperation(_ sender: Any?) { onEscape() }
}

/// Owns the menu bar item and the panel, and redraws the icon when usage changes.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let manager = AccountManager(primaryConfig: demoConfigFromArguments()), state = PanelState()
    let updater = Updater()
    var store: UsageStore { manager.selected }
    var item: NSStatusItem!
    var panel: NotchPanel!
    /// Holds the sessions panel beside the dropdown while it is showing.
    var sidePanel: NotchPanel?
    /// Removes the sessions panel once its view has faded out; cancelled if it is wanted again before then.
    var sideHiding: DispatchWorkItem?
    var bag = Set<AnyCancellable>()
    var monitor: Any?
    var appearance: NSKeyValueObservation?
    var drawn = ""
    var lastWeekly: String?
    var angle: CGFloat = 0
    var spin: Timer?
    /// The latest limit alert, until the dropdown is opened.
    var unseen: LimitAlert?

    func applicationDidFinishLaunching(_ n: Notification) {
        // Only one copy may run, and the newest version wins: updating replaces the old copy rather than being turned away by it.
        let me = NSRunningApplication.current
        if let id = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0 != me && !$0.isTerminated }
            let theirs = others.map { app -> SingleInstance.Other in
                let bundle = app.bundleURL.flatMap { Bundle(url: $0) }
                let installed = bundle?.executableURL.flatMap(SingleInstance.installed)
                let started = SingleInstance.started(pid: app.processIdentifier)
                return .init(version: SingleInstance.version(bundle?.infoDictionary), launched: started ?? .distantPast,
                             staleOnDisk: SingleInstance.isStale(executableInstalled: installed, launched: started))
            }
            switch SingleInstance.decide(mine: SingleInstance.version(Bundle.main.infoDictionary), launched: SingleInstance.started(pid: me.processIdentifier) ?? Date(), others: theirs) {
            case .quit: return NSApp.terminate(nil)
            case .replaceOthers: Self.retire(others)
            case .proceed: break
            }
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "Tokenotch"
        item.button?.target = self
        item.button?.action = #selector(toggle)
        appearance = item.button?.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.draw() } } }

        panel = NotchPanel(contentRect: .init(origin: .zero, size: PanelLayout.window),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .init(NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.allowsToolTipsWhenApplicationIsInactive = true // Tokenotch is hardly ever the active app
        panel.isReleasedWhenClosed = false
        panel.onEscape = { [weak self] in self?.close() }
        panel.colorSpace = .sRGB // the display's own profile would keep several MB of colour tables in memory

        manager.objectWillChange.merge(with: NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in }.eraseToAnyPublisher())
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] in self?.draw() }.store(in: &bag)
        // The activity readings run while the dropdown is open, or all the time if the menu bar shows them.
        state.$open.sink { [weak self] open in DispatchQueue.main.async { MainActor.assumeIsolated {
            self?.state.activity.isViewed = open; self?.syncActivity() } } }.store(in: &bag)
        state.$sessionsShown.removeDuplicates().sink { [weak self] shown in DispatchQueue.main.async { MainActor.assumeIsolated {
            self?.showSessions(shown) } } }.store(in: &bag)
        // The menu bar only changes with each reading if it shows the graph.
        state.activity.updates.sink { [weak self] in
            if Self.showsActivity { self?.draw() } }.store(in: &bag)
        manager.onAlert = { [weak self] alert in
            guard Alerts.isOn else { return }
            Alerts.shared.show(alert)
            self?.badge(alert)
        }
        Alerts.shared.onClick = { [weak self] in if self?.state.open == false { self?.open() } }
        Alerts.shared.listen()
        if Alerts.isOn { Alerts.shared.ask() }
        manager.start(); draw()
        updater.onFound = { Alerts.shared.show($0) }
        Alerts.shared.onUpdate = { [weak self] in Task { await self?.updater.check(); await self?.updater.install() } } // it may have been started by that click
        if !CommandLine.arguments.contains("--pin-open") { updater.start() }
        if CommandLine.arguments.contains("--updated") { // the copy that installed this one was asked to open it
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in open(); manager.show("Updated to \(updater.version)") }
        }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() } } // its position belongs to the old layout
        // A theme can start or end at midnight, or when the clock or time zone changes. macOS also sends these after sleep.
        for change in [Notification.Name.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(forName: change, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.draw() } }
        }

        // macOS runs a just-downloaded app from a temporary path; wait until it is in Applications.
        if !UserDefaults.standard.bool(forKey: "didSetLogin"), !Bundle.main.bundlePath.contains("/AppTranslocation/") {
            do { try SMAppService.mainApp.register(); UserDefaults.standard.set(true, forKey: "didSetLogin") }
            catch { NSLog("Open at login failed: \(error)") }
        }
        runDevTools()
    }

    func applicationWillTerminate(_ n: Notification) { manager.cancelSignIn() }

    /// Asks older copies to quit and waits a moment for them to go, forcing any that don't, so only one menu bar item is left.
    private static func retire(_ old: [NSRunningApplication]) {
        old.forEach { $0.terminate() }
        let end = Date().addingTimeInterval(3)
        while old.contains(where: { !$0.isTerminated }), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        old.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
    }

    /// The menu bar shows the session and weekly limits, as Claude does, or the weekly limit and the monthly estimate.
    static var showsSession: Bool { UserDefaults.standard.string(forKey: "secondBar") != "month" }
    /// CPU use is measured and drawn unless turned off. Without it there is no graph, in the dropdown or in the menu bar.
    static var showsCPU: Bool { UserDefaults.standard.object(forKey: "cpuGraph") == nil || UserDefaults.standard.bool(forKey: "cpuGraph") }
    /// The activity line over the session bar is off unless chosen: it needs a CPU reading every second.
    static var showsActivity: Bool { showsCPU && showsSession && UserDefaults.standard.bool(forKey: "menuBarActivity") }

    /// Starts or stops the activity readings: needed while the dropdown is open, or for the menu bar graph.
    func syncActivity() {
        if state.open || Self.showsActivity { state.activity.start(cpu: Self.showsCPU) } else { state.activity.stop() }
    }

    /// How bright a colour looks, 0 (black) to 1 (white).
    private static func luminance(_ c: NSColor) -> CGFloat {
        guard let rgb = c.usingColorSpace(.sRGB) else { return 0.5 }
        return 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
    }

    /// A tiny graph of the last 30 seconds of activity, drawn over the session bar. The line is dark over a light bar
    /// and light over a dark one, with a thin edge in the opposite shade so it stays readable over the dim track too.
    private static func drawActivity(_ values: [Double], in rect: NSRect, over fill: NSColor) {
        guard values.count > 1 else { return }
        let dark = luminance(fill) > 0.45
        let line = dark ? NSColor(white: 0.04, alpha: 1) : NSColor(white: 0.98, alpha: 1)
        let edge = dark ? NSColor.white : NSColor.black
        let step = rect.width / CGFloat(values.count - 1), path = NSBezierPath()
        for (i, v) in values.enumerated() {
            let pt = NSPoint(x: rect.minX + CGFloat(i) * step, y: rect.minY + 0.5 + CGFloat(ActivityRules.level(v)) * (rect.height - 1))
            if i == 0 { path.move(to: pt) } else { path.line(to: pt) }
        }
        path.lineJoinStyle = .round; path.lineCapStyle = .round
        edge.withAlphaComponent(0.45).setStroke(); path.lineWidth = 2.4; path.stroke()
        line.setStroke(); path.lineWidth = 1.2; path.stroke()
    }

    /// macOS keeps notifications silent in a Focus, so the menu bar shows an alert too: a badge until the dropdown is opened, and a few hops.
    func badge(_ alert: LimitAlert) {
        guard !state.open else { return }
        unseen = alert; draw()
        for i in 0..<5 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 6) { [weak self] in
                MainActor.assumeIsolated { if self?.unseen?.id == alert.id { self?.spinIcon() } } }
        }
    }

    func draw() {
        guard let button = item?.button else { return }
        if let alert = unseen, Date() >= alert.until || !Alerts.isOn { unseen = nil }
        let useSession = Self.showsSession, showActivity = Self.showsActivity
        syncActivity()
        // The session limit is shared by Claude Code and the Claude app, so the menu bar line adds them together.
        let recent = state.activity.recent.total.suffix(30).map { $0 }
        let known = store.weekly != nil
        let week = ("W", store.weekly?.percent)
        let rows: [(String, Double?)] = useSession ? [("S", store.session?.percent), week] : [week, ("M", known ? store.month.percent() : nil)]
        let theme = Theme.current(UserDefaults.standard.string(forKey: "theme"))
        if state.theme != theme { state.theme = theme }
        let (warning, critical) = (store.warning, store.critical)
        var ink = NSColor.white
        button.effectiveAppearance.performAsCurrentDrawingAppearance {
            ink = NSColor.labelColor.usingColorSpace(.sRGB) ?? .white }

        // Setting the image re-fires the appearance observer, so only draw real changes.
        let turn = angle
        let activityKey = showActivity ? "\(recent.map { Int($0) })" : ""
        let key = "\(manager.stores.count) \(store.identity) \(turn) \(rows) \(warning) \(critical) \(ink) \(theme) \(unseen?.title ?? "") \(activityKey)"
        guard key != drawn else { return }
        drawn = key
        // Clawd hops when this account's weekly number changes.
        let now = "\(store.id) \(Int((store.weekly?.percent ?? 0).rounded()))"
        if let last = lastWeekly, last != now { spinIcon() }
        lastWeekly = now

        // Drawn once into a bitmap: a drawing closure would be run again on every repaint of the menu bar.
        let img = Self.bitmapImage(size: .init(width: 108, height: 22), appearance: button.effectiveAppearance) {
            let clawd = Look.of(theme).menuBar, tall = clawd.size.height > 14
            let y = tall ? 1 : 4, hop = (tall ? 1 : 2) * abs(sin(turn * .pi / 180)) // a hat leaves room for a smaller hop
            clawd.draw(at: .init(x: 10 - clawd.size.width / 2, y: CGFloat(y) + hop), from: .zero, operation: .sourceOver, fraction: 1)
            if let alert = unseen { // an exclamation mark at his shoulder, with a clear edge around it
                let dot = NSRect(x: 12, y: 1, width: 9, height: 9)
                let context = NSGraphicsContext.current
                context?.compositingOperation = .clear; NSBezierPath(ovalIn: dot.insetBy(dx: -1, dy: -1)).fill()
                context?.compositingOperation = .sourceOver
                (alert.critical ? NSColor.systemRed : .systemOrange).setFill(); NSBezierPath(ovalIn: dot).fill()
                NSColor.white.setFill()
                NSRect(x: 15.75, y: 4.5, width: 1.5, height: 4).fill(); NSRect(x: 15.75, y: 2.5, width: 1.5, height: 1.5).fill()
            }
            for (i, row) in rows.enumerated() {
                let y: CGFloat = i == 0 ? 12 : 1
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold), .foregroundColor: ink]
                NSAttributedString(string: row.0, attributes: attrs).draw(at: .init(x: 22, y: y - 1))
                let track = NSRect(x: 34, y: y + 2, width: 40, height: 5)
                ink.withAlphaComponent(0.25).setFill()
                NSBezierPath(roundedRect: track, xRadius: 2.5, yRadius: 2.5).fill()
                if let p = row.1, p > 0 {
                    (p >= critical ? NSColor.systemRed : p >= warning ? .systemOrange : ink).setFill()
                    // Cut to the track's shape, so the length is exact for small numbers too.
                    NSGraphicsContext.saveGraphicsState()
                    NSBezierPath(roundedRect: track, xRadius: 2.5, yRadius: 2.5).addClip()
                    NSRect(x: 34, y: y + 2, width: max(1.5, 40 * min(p, 100) / 100), height: 5).fill()
                    NSGraphicsContext.restoreGraphicsState()
                }
                let t = NSAttributedString(string: row.1.map { "\(Int($0.rounded()))%" } ?? "–", attributes: attrs)
                t.draw(at: .init(x: (108 - t.size().width).rounded(.down), y: y - 1))
            }
            if showActivity { // one line over the session bar
                let p = rows[0].1 ?? 0
                let barColor = p >= critical ? NSColor.systemRed : p >= warning ? .systemOrange : ink
                Self.drawActivity(recent, in: NSRect(x: 34, y: 13.5, width: 40, height: 7), over: barColor)
            }
        }
        button.image = img
        func spoken(_ p: Double?) -> String { p.map { "\(Int($0.rounded()))%" } ?? "unknown" }
        let label = "Claude usage: " + (useSession ? "session \(spoken(rows[0].1)), weekly \(spoken(rows[1].1))" : "weekly \(spoken(rows[0].1)), monthly estimate \(spoken(rows[1].1))")
            + (manager.stores.count > 1 ? " (\(store.account.email))" : "")
            + (unseen.map { "\n\($0.title)" + ($0.account.map { " (\($0))" } ?? "") } ?? "")
        if button.toolTip != label { button.setAccessibilityLabel(label); button.toolTip = label }
    }

    /// Renders `draw` at 2x into a fixed image, using the menu bar's own appearance for dynamic colours.
    private static func bitmapImage(size: NSSize, appearance: NSAppearance, draw: () -> Void) -> NSImage {
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return NSImage(size: size) }
        rep.size = size // in points, before the drawing context is made, so drawing uses point coordinates
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return NSImage(size: size) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        appearance.performAsCurrentDrawingAppearance(draw)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    /// Two hops of the menu bar Clawd, when opened or when the numbers change.
    func spinIcon() {
        guard spin == nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let start = Date()
        spin = .scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return }
                let p = min(1, Date().timeIntervalSince(start) / 0.9)
                self.angle = p >= 1 ? 0 : 360 * p * p * (3 - 2 * p)
                if p >= 1 { timer.invalidate(); self.spin = nil }
                self.draw()
            }
        }
    }

    private var pending: DispatchWorkItem?
    @objc func toggle() { state.open ? close() : open() }

    /// Builds the dropdown the first time it is needed: until then the app uses about a third less memory.
    private func buildPanel() {
        guard !(panel.contentView is NSHostingView<NotchView>) else { return }
        let host = NSHostingView(rootView: NotchView(manager: manager, updater: updater, state: state))
        host.sizingOptions = []; host.safeAreaRegions = []
        panel.contentView = host
        host.layoutSubtreeIfNeeded() // drawn closed once, so the first opening animates too
    }

    func open() {
        let mouse = NSEvent.mouseLocation
        let icon = item.button?.window?.frame ?? .zero
        func menuBar(_ s: NSScreen) -> CGFloat {
            // With an auto-hidden menu bar visibleFrame fills the screen, so also use the icon and notch heights.
            max(NSStatusBar.system.thickness, s.frame.maxY - s.visibleFrame.maxY, icon.height, s.safeAreaInsets.top)
        }
        // Use the clicked display; when opened by keyboard or VoiceOver, use the one holding the icon.
        let clicked = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) && mouse.y >= $0.frame.maxY - menuBar($0) }
        guard let screen = clicked ?? NSScreen.screens.first(where: { $0.frame.intersects(icon) }) ?? NSScreen.main else { return }
        let anchor = screen.frame.intersects(icon) ? icon.midX : clicked != nil ? mouse.x : screen.frame.maxX
        state.notch = .init(width: max(60, icon.width), height: 0)
        panel.setFrame(PanelLayout.frame(screen: screen.frame, menuBar: menuBar(screen), anchorX: anchor), display: true)
        buildPanel()
        panel.makeKeyAndOrderFront(nil)
        next { self.state.open = true }
        manager.refresh(.opened)
        unseen = nil
        spinIcon(); draw()
        // `--pin-open` (development) keeps it open when clicking elsewhere, for measuring and screenshots.
        if !CommandLine.arguments.contains("--pin-open") { monitor = monitor ?? NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // The menu bar button toggles by itself.
                if let f = self.item.button?.window?.frame, f.contains(NSEvent.mouseLocation) { return }
                self.close()
            }
        } }
    }

    func close() {
        state.open = false
        state.resetSessions()
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        next(after: 0.45) { self.panel.orderOut(nil) }
    }

    /// The last step of opening or closing. It replaces one still waiting, so hiding the old dropdown can't hide a new one.
    private func next(after delay: TimeInterval = 0, _ step: @escaping @MainActor () -> Void) {
        pending?.cancel()
        let item = DispatchWorkItem { MainActor.assumeIsolated(step) }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
}
