import Foundation

@MainActor func activityTests() {
    func expect(_ n: String, _ ok: Bool) { check(n, ok ? 1 : 0, 1) }
    expect("the claude command is Claude Code", ActivityRules.kind(name: "claude", path: "/opt/homebrew/bin/claude") == .code)
    expect("the native installer's versioned file is Claude Code", ActivityRules.kind(name: "2.1.99", path: "/Users/x/.local/share/claude/versions/2.1.99") == .code)
    expect("a Homebrew install is Claude Code", ActivityRules.kind(name: "claude", path: "/opt/homebrew/Caskroom/claude-code/2.1.352/claude") == .code)
    expect("the app and its helpers are the desktop app", ActivityRules.kind(name: "Claude Helper", path: "/Applications/Claude.app/Contents/Frameworks/Claude Helper.app/Contents/MacOS/Claude Helper") == .desktop)
    expect("Chrome's helper doesn't make a closed app look open", ActivityRules.kind(name: "chrome-native-host", path: "/Applications/Claude.app/Contents/Helpers/chrome-native-host") == nil)
    expect("other apps are ignored", ActivityRules.kind(name: "Safari", path: "/Applications/Safari.app/Contents/MacOS/Safari") == nil
           && ActivityRules.kind(name: "Aibo", path: "/Applications/Claude Duet.app/Contents/MacOS/Aibo") == nil
           && ActivityRules.kind(name: "zsh", path: "/bin/zsh") == nil)

    expect("levels stay between 0 and 1", ActivityRules.level(-5) == 0 && ActivityRules.level(0) == 0 && ActivityRules.level(100) == 1 && ActivityRules.level(900) == 1)
    expect("light activity stays visible", ActivityRules.level(4) > 0.15 && ActivityRules.level(25) < ActivityRules.level(50))
    expect("labels", ActivityRules.label(percent: 50, running: false) == "off" && ActivityRules.label(percent: 1, running: true) == "idle"
           && ActivityRules.label(percent: 36.4, running: true) == "36%")

    expect("session labels", ActivityRules.sessionsLabel(sessions: 0, working: 0) == "No sessions"
           && ActivityRules.sessionsLabel(sessions: 1, working: 0) == "1 session · 0 working"
           && ActivityRules.sessionsLabel(sessions: 3, working: 2) == "3 sessions · 2 working")

    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let noon = Date(timeIntervalSince1970: 1_798_200_000), tomorrow = noon.addingTimeInterval(86400)
    var st = SessionStats()
    expect("the first reading is a change", st.record(["a", "b"], now: noon, calendar: cal) && st.sessions == 2 && st.peak == 2)
    expect("the same sessions again change nothing", !st.record(["a", "b"], now: noon, calendar: cal))
    expect("a session that ends doesn't lower the totals", !st.record(["a"], now: noon, calendar: cal) && st.sessions == 2 && st.peak == 2)
    st.record(["a", "c"], now: noon, calendar: cal)
    expect("a new session counts once, the peak is the most at once", st.sessions == 3 && st.peak == 2)
    st.record(["a", "c", "d"], now: noon, calendar: cal)
    expect("the peak rises with more at once", st.peak == 3 && st.sessions == 4)
    st.record(["a"], now: tomorrow, calendar: cal)
    expect("a new day starts over", st.sessions == 1 && st.peak == 1)
    let saved = try? JSONDecoder().decode(SessionStats.self, from: JSONEncoder().encode(st))
    expect("stats survive saving and loading", saved == st)

    var h = ActivityHistory()
    for i in 1...75 { h.push(ActivitySample(code: Double(i), desktop: 0, codeRunning: true, desktopRunning: false)) }
    expect("history keeps the latest minute, newest last", h.code.count == ActivityHistory.length && h.code.last == 75 && h.code.first == 16 && h.desktop.count == 60)

    // A real busy process called "claude" must show up as Claude Code activity. Other Claude processes
    // may be running on the machine, so compare against what was there before.
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("tokenotch-activity-\(UUID().uuidString)")
    try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let source = dir.appendingPathComponent("busy.swift"), busy = dir.appendingPathComponent("claude")
    try! "import Foundation\nlet end = Date().addingTimeInterval(6)\nwhile Date() < end {}\n".write(to: source, atomically: true, encoding: .utf8)
    let compile = Process()
    compile.executableURL = URL(fileURLWithPath: "/usr/bin/swiftc")
    compile.arguments = [source.path, "-o", busy.path]
    compile.standardOutput = FileHandle.nullDevice; compile.standardError = FileHandle.nullDevice
    try? compile.run(); compile.waitUntilExit()

    let sampler = ActivitySampler(), others = ActivitySampler(ignoringChildrenOf: getpid())
    let first = sampler.sample()
    expect("the first reading is only a baseline", first.code == 0 && !first.codeRunning)
    RunLoop.main.run(until: Date().addingTimeInterval(1))
    let before = sampler.sample(); _ = others.sample()
    let p = Process(); p.executableURL = busy
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    if compile.terminationStatus == 0, (try? p.run()) != nil {
        RunLoop.main.run(until: Date().addingTimeInterval(0.3)); _ = sampler.sample(); _ = others.sample() // it is picked up
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        let busyNow = sampler.sample(), withoutOurs = others.sample()
        expect("a busy claude process shows as Claude Code activity", busyNow.codeRunning && busyNow.code > before.code + 30)
        let mine = "\(p.processIdentifier):"
        expect("it is counted as a session, and as working", busyNow.codeIDs.contains { $0.hasPrefix(mine) } && busyNow.codeWorking >= 1)
        expect("but not when this app started it", withoutOurs.code < busyNow.code - 30)
        expect("a quick scan sees it too", others.scanSessions().isDisjoint(with: busyNow.codeIDs.filter { $0.hasPrefix(mine) })
               && sampler.scanSessions().contains { $0.hasPrefix(mine) })
        expect("and not as a session either", !withoutOurs.codeIDs.contains { $0.hasPrefix(mine) })
        p.terminate(); p.waitUntilExit()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        expect("and goes away once it exits", sampler.sample().code < busyNow.code - 30)
    } else {
        expect("could build and start a test process", false)
    }
}
