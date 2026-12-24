import Foundation

/// A length of time as "2d 3h", "1h 20m" or "5m".
func span(_ seconds: TimeInterval) -> String {
    let m = Int(max(0, seconds) / 60), h = m / 60
    return h >= 24 ? "\(h / 24)d \(h % 24)h" : h > 0 ? "\(h)h \(m % 60)m" : "\(m)m"
}

/// Estimates when a limit will be reached, from how fast it was used lately.
struct Pace: Equatable {
    struct Point: Equatable { var at: Date; var percent: Double }
    enum Outlook: Equatable { case reached, runsOut(Date), lasts }

    /// How far back "lately" goes. Long enough to cover pauses between replies, short enough to notice a change of pace.
    static let lookback: TimeInterval = 45 * 60
    private(set) var points: [Point] = []
    private var reset: Date?

    /// Adds a reading of a window that ends at `limit.resetsAt` and lasts `length`.
    mutating func record(_ limit: Limit?, length: TimeInterval, at: Date) {
        guard let limit, let end = limit.resetsAt else { return }
        if reset.map({ abs($0.timeIntervalSince(end)) > 600 }) ?? true {
            // A new window. It started empty, so there is an average to go by even right after the app starts.
            reset = end; points = [Point(at: end.addingTimeInterval(-length), percent: 0)]
        }
        guard let last = points.last, at > last.at else { return }
        if limit.precise < last.percent - 3 { points = [] } // the limit was reset early, so what came before says nothing
        points.append(Point(at: at, percent: limit.precise))
        // Keep one point older than the lookback, to measure from.
        while points.count > 2, points[1].at <= at.addingTimeInterval(-Self.lookback) { points.removeFirst() }
    }

    /// What happens if use goes on like this, or nil when there is too little or too old data to say.
    func outlook(now: Date = Date()) -> Outlook? {
        guard let reset, reset > now, let last = points.last else { return nil }
        if last.percent >= 100 { return .reached }
        guard let first = points.first, now.timeIntervalSince(last.at) < 900 else { return nil }
        // Measured from exactly one lookback ago, on the line between the two points around that moment.
        var from = first
        let start = last.at.addingTimeInterval(-Self.lookback)
        if points.count > 1, first.at < start {
            let next = points[1], share = start.timeIntervalSince(first.at) / next.at.timeIntervalSince(first.at)
            from = Point(at: start, percent: first.percent + (next.percent - first.percent) * min(1, share))
        }
        let time = last.at.timeIntervalSince(from.at)
        guard time >= 600 else { return nil }
        let rate = (last.percent - from.percent) / time
        guard rate > 0 else { return .lasts }
        let end = last.at.addingTimeInterval((100 - last.percent) / rate)
        return end < reset ? .runsOut(end) : .lasts
    }

    /// The outlook in words. An estimate isn't exact to the minute, so it is rounded to 5 minutes.
    func text(now: Date = Date()) -> String? {
        switch outlook(now: now) {
        case nil: return nil
        case .reached: return "Limit reached"
        case .lasts: return "At this pace, it lasts until the reset"
        case .runsOut(let end):
            let left = end.timeIntervalSince(now)
            return "At this pace, limit reached in " + (left < 300 ? "under 5m" : span((left / 300).rounded() * 300))
        }
    }
}

/// A warning that a limit is nearly used up.
struct LimitAlert: Equatable {
    var id: String          // a later alert about the same limit replaces the earlier one
    var title: String
    var body: String
    var account: String?
    var critical: Bool
    var until: Date         // when the limit resets and the alert means nothing any more
}

/// Remembers which alerts were given, so each level is announced once per window, also after a restart.
struct AlertLog: Codable, Equatable {
    struct Entry: Codable, Equatable { var level: Int; var reset: Date }
    private(set) var entries: [String: Entry] = [:]

    /// The level to announce now: 1 at the warning level, 2 at the critical level, or nil when there is nothing new.
    mutating func due(_ key: String, _ limit: Limit?, warning: Double, critical: Double, now: Date = Date()) -> Int? {
        guard let limit, let reset = limit.resetsAt, reset > now else { return nil }
        let level = limit.percent >= critical ? 2 : limit.percent >= warning ? 1 : 0
        var known = entries[key].map { abs($0.reset.timeIntervalSince(reset)) > 600 ? 0 : $0.level } ?? 0
        if limit.percent < warning - 10 { known = 0 } // reset early
        guard level > known else {
            if known == 0, entries[key] != nil { entries[key] = nil }
            return nil
        }
        entries = entries.filter { $0.value.reset > now }
        entries[key] = Entry(level: level, reset: reset)
        return level
    }
}
