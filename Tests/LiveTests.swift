import Foundation

@MainActor func liveTests() {
    func expect(_ n: String, _ ok: Bool) { check(n, ok ? 1 : 0, 1) }
    let fm = FileManager.default, tmp = fm.temporaryDirectory.appendingPathComponent("tokenotch-live-\(UUID().uuidString)")
    try! fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    let suite = "tokenotch-live-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
    defer { try? fm.removeItem(at: tmp); defaults.removePersistentDomain(forName: suite) }
    let config = tmp.appendingPathComponent(".claude.json"), feed = tmp.appendingPathComponent("live"), now = Date()
    let reset5 = Int(now.timeIntervalSince1970) + 9000, reset7 = reset5 + 200_000
    func cache(_ p: Double, at: Date, account: String = "a") {
        try! """
        {"oauthAccount":{"accountUuid":"\(account)","organizationUuid":"o","emailAddress":"a@example.com"},"cachedUsageUtilization":{"fetchedAtMs":\(Int(at.timeIntervalSince1970 * 1000)),"accountUuid":"\(account)",
        "utilization":{"seven_day":{"utilization":\(p.rounded(.up)),"utilization_precise":\(p),"resets_at":"\(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(reset7))))"}}}}
        """.write(to: config, atomically: true, encoding: .utf8)
    }
    func reply(_ session: String, _ five: Double, _ week: Double, at: Date) -> String {
        StatusLine.run(input: Data(#"{"session_id":"\#(session)","rate_limits":{"five_hour":{"used_percentage":\#(five),"resets_at":\#(reset5)},"seven_day":{"used_percentage":\#(week),"resets_at":\#(reset7)}}}"#.utf8), folder: feed, config: config, now: at)
    }
    cache(14.1, at: now - 600)
    let s = UsageStore(id: "default", dir: nil, defaults: defaults, config: config); s.load()

    expect("prints the same rounded numbers as Claude", reply("s1", 2.6, 15.2, at: now - 60) == "5h 3% · week 16%")
    s.apply(LiveFeed.read(feed))
    expect("live numbers replace older saved ones", s.weekly?.percent == 16 && s.session?.percent == 3 && s.isLive)
    s.load(); expect("re-reading the older file doesn't undo them", s.weekly?.percent == 16)
    _ = reply("s2", 5, 17, at: now - 30); _ = reply("s1", 2.6, 15.2, at: now - 10)
    s.apply(LiveFeed.read(feed)); expect("an idle session can't bring back old numbers", s.weekly?.percent == 17)
    _ = reply("s3", 4, 13, at: now - 8); s.apply(LiveFeed.read(feed)); expect("a long-idle session's first report is ignored", s.weekly?.percent == 17 && s.session?.percent == 5)
    cache(18.5, at: now - 5); s.load(); expect("a newer check wins over live", s.weekly?.percent == 19)
    s.apply(LiveFeed.read(feed)); expect("older live sample is ignored after that", s.weekly?.percent == 19)
    expect("month adds each increase once", abs(s.month.points - 18.5) < 0.001)
    let foreign = LiveSample(account: "b", at: now, session: nil, weekly: .init(percent: 99, resetsAt: nil))
    s.apply([foreign]); expect("another account's live numbers are ignored", s.weekly?.percent == 19)
    cache(2, at: now + 1); s.load(); s.apply(LiveFeed.read(feed)); expect("an early limit reset is not undone", s.weekly?.percent == 2)
    _ = reply("s2", 6, 3, at: now + 2); s.apply(LiveFeed.read(feed)); expect("live continues after the reset", s.weekly?.percent == 3 && s.session?.percent == 6)
    let d2 = UserDefaults(suiteName: suite + "-2")!; defer { d2.removePersistentDomain(forName: suite + "-2") }
    cache(14.8, at: now + 10); let t = UsageStore(id: "default", dir: nil, defaults: d2, config: config); t.load()
    for (i, w) in [15.0, 13, 15, 12, 16].enumerated() { _ = reply("m\(i)", 8, w, at: now + 11 + Double(i)); t.apply(LiveFeed.read(feed)) }
    cache(15.4, at: now + 20); t.load()
    expect("month isn't counted twice by old sessions or rounding", abs(t.month.points - 16) < 0.001)
    expect("no limits yet prints nothing", StatusLine.run(input: Data(#"{"session_id":"x"}"#.utf8), folder: feed, config: config) == "")
    expect("bad input is harmless", StatusLine.run(input: Data("nope".utf8), folder: feed, config: config) == "")
    expect("odd session names can't escape the folder", reply("../evil", 1, 1, at: now) == "" && !fm.fileExists(atPath: tmp.appendingPathComponent("evil.json").path))

    // Settings file
    let file = tmp.appendingPathComponent("settings.json"), support = tmp.appendingPathComponent("support"), app = tmp.appendingPathComponent("It's Tokenotch")
    let setup = LiveSetup(settings: file, support: support, binary: app.path)
    func text() -> String { try! String(contentsOf: file, encoding: .utf8) }
    func shell(_ stdin: String) -> String {
        let o = try! JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        let p = Process(), i = Pipe(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", (o["statusLine"] as! [String: Any])["command"] as! String]; p.standardInput = i; p.standardOutput = out
        try! p.run(); i.fileHandleForWriting.write(Data(stdin.utf8)); try! i.fileHandleForWriting.close()
        let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self)
    }
    let original = "{\n  \"hooks\": {\"Stop\": []},\n  \"theme\": \"dark\"\n}\n"
    try! original.write(to: file, atomically: true, encoding: .utf8)
    try! setup.turnOn(); expect("turning on adds one entry", setup.isOn && text().contains("\"theme\": \"dark\""))
    expect("does nothing if the app is deleted", shell("{}") == "")
    try! setup.turnOn(); expect("turning on twice keeps one entry", text().components(separatedBy: "\"statusLine\"").count == 2)
    try! setup.turnOff(); expect("turning off restores the file exactly", text() == original && !setup.isOn)

    let theirs = #"{"statusLine":{"type":"command","command":"read l; echo \"it's $l\"","padding":2},"theme":"dark"}"#
    try! theirs.write(to: file, atomically: true, encoding: .utf8)
    try! "#!/bin/sh\ncat > \"$(dirname \"$0\")/seen\"\n".write(to: app, atomically: true, encoding: .utf8)
    try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path)
    try! setup.turnOn()
    expect("an existing status line keeps its output", shell("hello") == "it's hello\n")
    expect("and Tokenotch gets the data too", (try? String(contentsOf: tmp.appendingPathComponent("seen"), encoding: .utf8)) == "hello")
    LiveSetup(settings: file, support: support, binary: app.path + "2").repair()
    expect("moving the app keeps their status line", shell("hey") == "it's hey\n" && text().contains("Tokenotch2"))
    try! setup.turnOff()
    let back = try! JSONSerialization.jsonObject(with: Data(text().utf8)) as! NSDictionary
    expect("their status line comes back", back.isEqual(try! JSONSerialization.jsonObject(with: Data(theirs.utf8))))
    try! "{ broken".write(to: file, atomically: true, encoding: .utf8)
    expect("a broken settings file is left alone", (try? setup.turnOn()) == nil && text() == "{ broken")
}
