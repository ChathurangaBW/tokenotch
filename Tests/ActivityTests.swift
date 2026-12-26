import Foundation

@MainActor func activityTests() {
    func expect(_ n: String, _ ok: Bool) { check(n, ok ? 1 : 0, 1) }
    expect("the claude command is Claude Code", ActivityRules.kind(name: "claude", path: "/opt/homebrew/bin/claude") == .code)
    expect("the native installer's versioned file is Claude Code", ActivityRules.kind(name: "2.1.99", path: "/Users/x/.local/share/claude/versions/2.1.99") == .code)
    expect("a Homebrew install is Claude Code", ActivityRules.kind(name: "claude", path: "/opt/homebrew/Caskroom/claude-code/2.1.352/claude") == .code)
    expect("an npm install is Claude Code", ActivityRules.kind(name: "claude.exe", path: "/opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe") == .code)
    for path in ["/Users/x/.nvm/versions/node/v24.1.0/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe", "/usr/local/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe",
                 "/Users/x/project/node_modules/@anthropic-ai/claude-code/bin/claude.exe", "/Users/x/.volta/tools/image/packages/@anthropic-ai/claude-code/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe"] {
        expect("also from \(path.prefix(22))…", ActivityRules.kind(name: "claude.exe", path: path) == .code)
    }
    expect("programs with a similar name are ignored", ["claude.exe.old", "claude-monitor", "claudette", "myclaude.exe", "Claude", ""].allSatisfy { ActivityRules.kind(name: $0, path: "/usr/local/bin/" + $0) == nil })
    expect("the app stays the app, whatever its helper is called", ActivityRules.kind(name: "claude.exe", path: "/Applications/Claude.app/Contents/Resources/claude.exe") == .desktop)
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

    let file = try? JSONDecoder().decode(SessionFile.self, from: Data(#"{"pid":42,"startedAt":1000000,"status":"idle","cwd":"/x","name":"y"}"#.utf8))
    expect("a session file says busy or idle", file?.busy == false && SessionFile(pid: 1, status: "busy").busy == true && SessionFile(pid: 1).busy == nil)
    expect("a session file belongs to the process that wrote it", file?.matches(processStart: 999_500_000) == true)
    expect("but not to a later process with the same id", file?.matches(processStart: 1_005_000_000) == false)

    expect("an unknown status isn't working", SessionFile(pid: 1, status: "waiting").busy == false && SessionFile(pid: 1, status: "").busy == false)
    expect("its status decides whether a session is working", ActivityRules.isWorking(busy: true, percent: 0) && !ActivityRules.isWorking(busy: false, percent: 90))
    expect("without a status, CPU use does", ActivityRules.isWorking(busy: nil, percent: 3) && !ActivityRules.isWorking(busy: nil, percent: 2.9))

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

    let sampler = ActivitySampler(launcher: getpid()), others = ActivitySampler(ignoringChildrenOf: getpid())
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

        // The npm package's program, started through a link called "claude", as npm does.
        let package = dir.appendingPathComponent("node_modules/@anthropic-ai/claude-code/bin"), link = dir.appendingPathComponent("bin/claude")
        try! fm.createDirectory(at: package, withIntermediateDirectories: true); try! fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! fm.copyItem(at: busy, to: package.appendingPathComponent("claude.exe"))
        try! fm.createSymbolicLink(at: link, withDestinationURL: package.appendingPathComponent("claude.exe"))
        let fromNpm = Process(); fromNpm.executableURL = link; fromNpm.standardOutput = FileHandle.nullDevice; fromNpm.standardError = FileHandle.nullDevice
        let both = ActivitySampler(launcher: getpid()); try? fromNpm.run()
        let npmPid = "\(fromNpm.processIdentifier):"; func sees(_ ids: Set<String>) -> Bool { ids.contains { $0.hasPrefix(npmPid) } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3)); _ = both.sample()
        var exe = ActivitySample() // a busy machine can take a few readings to give it much CPU time
        for _ in 0..<8 where exe.code < 20 || !sees(exe.codeIDs) { RunLoop.main.run(until: Date().addingTimeInterval(0.5)); exe = both.sample() }
        expect("a busy npm install shows as Claude Code activity", exe.codeRunning && exe.code >= 20 && sees(exe.codeIDs))
        let light = both.sampleSessions()
        expect("with the graph off it is counted, but not measured or called working", sees(light.codeIDs) && light.code == 0 && light.desktop == 0 && !light.codeRunning && !light.desktopRunning)
        expect("both ways of looking find the same sessions", light.codeIDs == both.scanSessions() && light.codeIDs == exe.codeIDs)
        both.reset(); let again = both.sample()
        expect("switched on again, the first reading is a new baseline", again.code == 0 && !again.codeRunning && sees(again.codeIDs))
        fromNpm.terminate(); fromNpm.waitUntilExit()
        expect("a closed session is gone at the next look", !sees(both.sampleSessions().codeIDs) && !sees(both.sample().codeIDs))

        // The status file wins over CPU use, works for a process with any name, and is ignored once it is out of date.
        let folder = dir.appendingPathComponent("sessions"); try! fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let fromFiles = ActivitySampler(sessionFolder: folder)
        func write(_ pid: pid_t, _ status: String, startedAgo: Double) {
            let at = (Date().timeIntervalSince1970 - startedAgo) * 1000
            try! Data(#"{"pid":\#(pid),"startedAt":\#(at),"status":"\#(status)"}"#.utf8).write(to: folder.appendingPathComponent("\(pid).json"))
        }
        let npm = Process(); npm.executableURL = URL(fileURLWithPath: "/bin/sleep"); npm.arguments = ["20"]; try! npm.run()
        let npmID = "\(npm.processIdentifier):"
        func has(_ s: ActivitySample) -> Bool { s.codeIDs.contains { $0.hasPrefix(npmID) } }
        let none = fromFiles.sample()
        write(npm.processIdentifier, "idle", startedAgo: 0); let idle = fromFiles.sample()
        expect("a session is found by its file, whatever its process is called", !has(none) && has(idle))
        write(npm.processIdentifier, "busy", startedAgo: 3600)
        expect("a file left by an earlier process is ignored", !has(fromFiles.sample()))
        write(npm.processIdentifier, "busy", startedAgo: 0); let quiet = fromFiles.sampleSessions()
        expect("without measuring CPU, sessions and who is working are still known", has(quiet) && quiet.codeWorking == 1
               && quiet.code == 0 && !quiet.codeRunning)
        // Whatever else turns up in that folder, the good file still counts.
        for (i, text) in ["", "{", "null", "[]", "42", #"{"pid":"x"}"#, #"{"pid":-1,"status":"busy"}"#, #"{"pid":0}"#, #"{"pid":99999999999}"#, #"{"status":"busy"}"#, "\u{0}\u{1}"].enumerated() {
            try! Data(text.utf8).write(to: folder.appendingPathComponent("bad\(i).json")) }
        try! fm.createDirectory(at: folder.appendingPathComponent("folder.json"), withIntermediateDirectories: true)
        let messy = fromFiles.sampleSessions()
        expect("broken session files are skipped", messy.codeIDs == quiet.codeIDs && messy.codeWorking == 1)
        try! fm.removeItem(at: folder); expect("without the folder, nothing breaks", !has(fromFiles.sampleSessions()) && !has(fromFiles.sample()))
        npm.terminate(); npm.waitUntilExit()

        // Claude Code's own searches run from its program file. Stand-in: a "claude" that starts another "claude", and one left behind by its shell.
        let helper = Process(); helper.executableURL = dir.appendingPathComponent("parent/claude")
        try! fm.createDirectory(at: dir.appendingPathComponent("parent"), withIntermediateDirectories: true)
        try! #"""
        import Foundation
        let args = CommandLine.arguments
        let direct = Process(); direct.executableURL = URL(fileURLWithPath: args[1]); try! direct.run()
        // Like Claude Code, runs its shell in a new terminal session. The shell leaves a search behind and carries on.
        var attr: posix_spawnattr_t?; posix_spawnattr_init(&attr); posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
        let words: [String] = ["/bin/sh", "-c", "(\"$0\" & echo $! > \"$1\"); sleep 6", args[1], args[2]]
        var shell = pid_t(), argv: [UnsafeMutablePointer<CChar>?] = words.map { strdup($0) }; argv.append(nil)
        guard posix_spawn(&shell, "/bin/sh", nil, &attr, &argv, environ) == 0 else { exit(1) }
        while ((try? String(contentsOfFile: args[2], encoding: .utf8)) ?? "").isEmpty { usleep(20_000) }
        try! "\(direct.processIdentifier)".write(toFile: args[2] + ".direct", atomically: true, encoding: .utf8)
        sleep(6)
        """#.write(to: source, atomically: true, encoding: .utf8)
        let build = Process(); build.executableURL = compile.executableURL; build.arguments = [source.path, "-o", helper.executableURL!.path]
        build.standardOutput = FileHandle.nullDevice; build.standardError = FileHandle.nullDevice
        try! build.run(); build.waitUntilExit()
        let note = dir.appendingPathComponent("orphan").path
        helper.arguments = [busy.path, note]
        guard build.terminationStatus == 0, (try? helper.run()) != nil else { return expect("could build and start the stand-in for Claude Code", false) }
        for _ in 0..<40 where !fm.fileExists(atPath: note + ".direct") { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        func pid(_ path: String) -> String { ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "?").trimmingCharacters(in: .whitespacesAndNewlines) + ":" }
        let ids = ActivitySampler(launcher: getpid()).sample().codeIDs
        let orphan = pid_t(pid(note).dropLast()) ?? 0
        expect("the stand-in search is running, in a session of its own", orphan > 0 && kill(orphan, 0) == 0 && getsid(orphan) != getsid(0))
        expect("a session that starts helpers is one session", ids.contains { $0.hasPrefix("\(helper.processIdentifier):") }
               && !ids.contains { $0.hasPrefix(pid(note + ".direct")) })
        expect("a search left in the background isn't a session either", !ids.contains { $0.hasPrefix(pid(note)) } && pid(note) != "?:")
        helper.terminate(); helper.waitUntilExit()
        for f in [note, note + ".direct"] { if let p = pid_t(pid(f).dropLast()) { kill(p, SIGTERM) } }
    } else {
        expect("could build and start a test process", false)
    }
}
