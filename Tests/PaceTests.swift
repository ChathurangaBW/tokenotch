import Foundation

@MainActor func paceTests() {
    func expect(_ n: String, _ ok: Bool) { check(n, ok ? 1 : 0, 1) }
    let start = Date(timeIntervalSince1970: 1_800_000_000), hour = 3600.0, five = 5 * hour, end = start.addingTimeInterval(five)
    func at(_ m: Double) -> Date { start.addingTimeInterval(m * 60) }
    func limit(_ p: Double, _ reset: Date? = nil) -> Limit { Limit(percent: p.rounded(.up), precise: p, resetsAt: reset ?? end) }
    func minutes(_ o: Pace.Outlook?, _ now: Date) -> Double { if case .runsOut(let d) = o { return d.timeIntervalSince(now) / 60 }; return -1 }

    expect("time in words", span(80 * 60) == "1h 20m" && span(299) == "4m" && span(27 * hour) == "1d 3h" && span(-5) == "0m")
    var p = Pace(); expect("no data, no estimate", p.outlook(now: at(60)) == nil && p.text(now: at(60)) == nil)
    p.record(limit(50), length: five, at: at(100))
    check("right after starting: average since the window began", minutes(p.outlook(now: at(100)), at(100)), 100)
    expect("in words", p.text(now: at(100)) == "At this pace, limit reached in 1h 40m")
    expect("counts down between readings", p.text(now: at(110)) == "At this pace, limit reached in 1h 30m")
    expect("no estimate from old data", p.outlook(now: at(116)) == nil)
    // 50% in the first 100 minutes, then a pause: the estimate follows what happened lately.
    for m in stride(from: 105.0, through: 160, by: 5) { p.record(limit(50), length: five, at: at(m)) }
    expect("a pause means it lasts", p.outlook(now: at(160)) == .lasts && p.text(now: at(160)) == "At this pace, it lasts until the reset")
    for m in 1...45 { p.record(limit(50 + Double(m)), length: five, at: at(160 + Double(m))) }
    check("busy again: 1% a minute, 5% left", minutes(p.outlook(now: at(205)), at(205)), 5)
    expect("only the last 45 minutes are kept", p.points.count < 50)
    p.record(limit(99.5), length: five, at: at(206)); expect("nearly there", p.text(now: at(206)) == "At this pace, limit reached in under 5m")
    p.record(limit(100), length: five, at: at(207)); expect("reached", p.outlook(now: at(207)) == .reached && p.text(now: at(290)) == "Limit reached")
    expect("nothing after the reset", p.outlook(now: at(301)) == nil)
    let next = end.addingTimeInterval(five)
    p.record(limit(2, next), length: five, at: at(305)); expect("too early in a new window", p.outlook(now: at(305)) == nil)
    p.record(limit(4, next), length: five, at: at(320)); check("a new window starts over", minutes(p.outlook(now: at(320)), at(320)), -1)
    expect("slow use lasts", p.outlook(now: at(320)) == .lasts)
    var e = Pace(); e.record(limit(80), length: five, at: at(100)); e.record(limit(3), length: five, at: at(101))
    expect("an early reset forgets the old pace", e.outlook(now: at(101)) == nil)
    var same = Pace(); same.record(limit(10), length: five, at: at(60)); let copy = same; same.record(limit(10), length: five, at: at(60))
    expect("the same reading twice changes nothing", same == copy)
    var none = Pace(); none.record(nil, length: five, at: at(5)); none.record(Limit(percent: 0, precise: 0, resetsAt: nil), length: five, at: at(5)); expect("a window that hasn't started", none == Pace())

    // Alerts: once per level and window.
    var log = AlertLog(); let now = at(60)
    func due(_ p: Double, _ reset: Date? = nil, _ when: Date? = nil) -> Int { log.due("a", limit(p, reset), warning: 75, critical: 90, now: when ?? now) ?? 0 }
    expect("quiet below 75%", due(74) == 0)
    expect("alert at 75%, once", due(75) == 1 && due(76) == 0 && due(74) == 0 && due(80) == 0)
    expect("alert at 90%, once", due(90) == 2 && due(95) == 0 && due(100) == 0)
    let saved = try! JSONDecoder().decode(AlertLog.self, from: JSONEncoder().encode(log))
    expect("remembered after a restart", saved == log)
    expect("a reset time that moves a little is the same window", due(96, end.addingTimeInterval(30)) == 0)
    expect("the next window alerts again", due(10, next, at(301)) == 0 && due(78, next, at(400)) == 1)
    expect("an early reset alerts again", due(5, next, at(401)) == 0 && due(75, next, at(402)) == 1)
    log = AlertLog(); expect("straight past both levels: one alert", due(93) == 2 && due(94) == 0)
    expect("nothing for a window that has ended", due(95, start) == 0)
    expect("limits are kept apart", log.due("b", limit(80), warning: 75, critical: 90, now: now) == 1)
    expect("no data, no alert", log.due("c", nil, warning: 75, critical: 90, now: now) == nil)

    // The whole way: a usage file, the account's numbers, one alert each, and none again after a restart.
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tokenotch-pace-\(getpid())"), suite = "tokenotch-tests-\(getpid())-pace"
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
    let d = UserDefaults(suiteName: suite)!; defer { d.removePersistentDomain(forName: suite) }
    let file = dir.appendingPathComponent("c.json"), iso = ISO8601DateFormatter()
    func write(_ s: Double, _ w: Double) {
        let u: [String: Any] = ["five_hour": ["utilization": s, "resets_at": iso.string(from: Date().addingTimeInterval(2 * hour))], "seven_day": ["utilization": w, "resets_at": iso.string(from: Date().addingTimeInterval(50 * hour))]]
        let root: [String: Any] = ["oauthAccount": ["accountUuid": "u", "emailAddress": "a@example.com"], "cachedUsageUtilization": ["accountUuid": "u", "fetchedAtMs": Date().timeIntervalSince1970 * 1000, "utilization": u]]
        try! JSONSerialization.data(withJSONObject: root).write(to: file)
    }
    func manager() -> (AccountManager, () -> [LimitAlert]) {
        final class Box { var list: [LimitAlert] = [] }
        let m = AccountManager(defaults: d, root: dir, primaryConfig: file), box = Box(); m.onAlert = { box.list.append($0) }; return (m, { box.list })
    }
    var (m, got) = manager()
    write(60, 20); m.selected.load(); m.checkAlerts(); expect("no alert at 60%", got().isEmpty)
    write(76, 20); m.selected.load(); m.checkAlerts(); m.checkAlerts()
    expect("one alert at 76%", got().count == 1 && got()[0].title == "Session limit: 76% used" && !got()[0].critical && got()[0].account == nil)
    expect("it says when it resets and how long it lasts", got()[0].body.hasPrefix("Resets in 1h 59m. At this pace, limit reached in 35m."))
    (m, got) = manager(); m.selected.load(); m.checkAlerts(); expect("not again after a restart", got().isEmpty)
    write(91, 77); m.selected.load(); m.checkAlerts()
    expect("90% and the weekly limit", got().map(\.title) == ["Session limit: 91% used", "Weekly limit: 77% used"] && got()[0].critical && !got()[1].critical)
}
