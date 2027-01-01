import Foundation

@MainActor func sessionTests() {
    func expect(_ n: String, _ ok: Bool) { check(n, ok ? 1 : 0, 1) }
    let now = Date(timeIntervalSince1970: 1_798_200_000)
    func ago(_ s: Double) -> String { SessionRules.age(now.addingTimeInterval(-s), now: now) }
    expect("ages use the largest whole unit", ago(40) == "40s" && ago(250) == "4m" && ago(7300) == "2h" && ago(200_000) == "2d" && ago(-5) == "0s")
    expect("the home folder is written as ~", SessionRules.folder("/Users/x/code", home: "/Users/x") == "~/code"
           && SessionRules.folder("/Users/x", home: "/Users/x") == "~" && SessionRules.folder("/Users/xy/code", home: "/Users/x") == "/Users/xy/code")

    func s(_ id: String, working: Bool = false, name: String? = nil, folder: String? = nil) -> SessionInfo {
        SessionInfo(id: id, name: name, folder: folder, working: working)
    }
    expect("a session is named after itself, its folder or Claude Code", SessionRules.name(s("a", name: "n", folder: "/x/y")) == "n"
           && SessionRules.name(s("a", name: "", folder: "/x/y")) == "y" && SessionRules.name(s("a")) == "Claude Code")
    let many = [s("a"), s("b"), s("c", working: true), s("d"), s("e", working: true)]
    let cut = SessionRules.visible(many, limit: 3)
    expect("working sessions are kept, in the order given", cut.rows.map(\.id) == ["a", "c", "e"] && cut.hidden == 2)
    expect("a short list is left alone", SessionRules.visible(many, limit: 5).hidden == 0)

    expect("without context a row shows any processor use", SessionRules.cpu(1, hasContext: false) == 1 && SessionRules.cpu(nil, hasContext: false) == nil)
    expect("beside a context bar it shows only a busy one", SessionRules.cpu(4, hasContext: true) == nil && SessionRules.cpu(9.6, hasContext: true) == 9.6
           && SessionRules.cpu(35, hasContext: true) == 35 && SessionRules.cpu(nil, hasContext: true) == nil)

    expect("the bar turns orange when the label reads 70", SessionRules.nearlyFull(69.6) && !SessionRules.nearlyFull(69.4))

    let row = HoverText.session(SessionInfo(id: "a", name: "n", folder: "/x/y", working: true, since: now), model: "Opus", context: 72, now: now)
    expect("a row's hover text has its details", row.hasPrefix("n\n/x/y\nWorking since today at ") && row.contains("Model: Opus")
           && row.contains("72% used · 28% left") && row.contains("/compact") && row.hasSuffix("Finder"))
    let bare = HoverText.session(s("a"), model: nil, context: nil, now: now)
    expect("and says nothing it doesn't know", bare == "Claude Code\nIdle")
    let ahead = HoverText.limit("Weekly limit", percent: 60, resetsAt: now.addingTimeInterval(3600), elapsed: 0.5, warning: 75, critical: 90, now: now)
    expect("a limit's hover text says what is left and the pace", ahead.contains("60% used · 40% left") && ahead.contains("past the mark") && ahead.contains("Orange from 75%"))
    expect("and waits without numbers", HoverText.limit("Weekly limit", percent: nil, resetsAt: nil, elapsed: nil, warning: 75, critical: 90) == "Weekly limit\nWaiting for Claude's numbers")

    func day(_ n: Double) -> String { HoverText.when(now.addingTimeInterval(n * 86400), now: now) }
    expect("near days are named, and a week off has its date", day(0).hasPrefix("today at ") && day(1).hasPrefix("tomorrow at ") && day(-1).hasPrefix("yesterday at ")
           && day(7).hasPrefix(now.addingTimeInterval(7 * 86400).formatted(.dateTime.month(.abbreviated).day())))

    var h = SessionsHover()
    h.overLine = true; expect("it opens after a short pause", h.delay(shown: false) == SessionsHover.openDelay && h.wanted)
    h.overLine = false; expect("and closes after a longer one", h.delay(shown: true) == SessionsHover.closeDelay && !h.wanted)
    h.overPanel = true; expect("moving into the panel keeps it open", h.delay(shown: true) == nil && h.wanted)
    h.toggle(); h.overPanel = false
    expect("a click pins it", h.pinned && h.delay(shown: true) == nil && h.wanted)
    h.overLine = true; h.toggle()
    expect("a second click closes it at once, under the pointer", h.delay(shown: true) == 0 && !h.wanted)
    h.overLine = false; _ = h.delay(shown: false); h.overLine = true
    expect("and it opens again after the pointer has left", h.delay(shown: false) == SessionsHover.openDelay)
    var k = SessionsHover(); k.toggle()
    expect("a click from the keyboard opens it at once", k.delay(shown: false) == 0 && k.wanted)

    let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
    func visibleSide(_ f: CGRect) -> CGRect { f.insetBy(dx: (f.width - PanelLayout.sideWidth) / 2, dy: 0) }
    var bad = 0
    for w in [1024.0, 1470, 3840] {
        for origin in [0.0, -w] {
            let scr = CGRect(x: origin, y: 0, width: w, height: screen.height)
            for a in stride(from: scr.minX, through: scr.maxX, by: 7) {
                let main = PanelLayout.frame(screen: scr, menuBar: 37, anchorX: a)
                let side = visibleSide(PanelLayout.sideFrame(screen: scr, main: main))
                let panel = main.insetBy(dx: (main.width - PanelLayout.panelWidth) / 2, dy: 0)
                if side.intersects(panel) || side.minX < scr.minX || side.maxX > scr.maxX || side.maxY != panel.maxY { bad += 1 }
            }
        }
    }
    expect("the sessions panel stays on screen and beside the dropdown", bad == 0)
    let left = PanelLayout.frame(screen: screen, menuBar: 37, anchorX: 0), right = PanelLayout.frame(screen: screen, menuBar: 37, anchorX: 1470)
    expect("it goes on the left, or on the right without room there", PanelLayout.sideFrame(screen: screen, main: right).midX < right.midX
           && PanelLayout.sideFrame(screen: screen, main: left).midX > left.midX)

    let file = try? JSONDecoder().decode(SessionFile.self, from: Data(#"{"pid":1,"status":"busy","name":7,"cwd":"/x","sessionId":"ab-1","statusUpdatedAt":5000}"#.utf8))
    expect("a field of the wrong type doesn't lose the session", file?.busy == true && file?.name == nil && file?.cwd == "/x" && file?.sessionId == "ab-1" && file?.statusUpdatedAt == 5000)

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tokenotch-session-tests")
    try? FileManager.default.removeItem(at: folder)
    defer { try? FileManager.default.removeItem(at: folder) }
    let config = folder.appendingPathComponent("config.json"), feed = folder.appendingPathComponent("live")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? Data(#"{"oauthAccount":{"accountUuid":"u"}}"#.utf8).write(to: config)
    _ = StatusLine.run(input: Data(#"{"session_id":"ab-1","model":{"display_name":"Opus"},"context_window":{"used_percentage":72},"rate_limits":{"five_hour":{"used_percentage":5}}}"#.utf8),
                       folder: feed, config: config, now: now)
    let live = LiveFeed.sample(session: "ab-1", in: feed)
    expect("the status line keeps the model and context", live?.model == "Opus" && live?.context == 72)
    expect("an id that isn't one reads nothing", LiveFeed.sample(session: "../config", in: feed) == nil)
}
