import Foundation

/// The pure decisions behind the sessions panel, kept apart from the views so the tests can check them.
enum SessionRules {
    /// The most rows the panel lists; the rest are counted in one line under them.
    static let limit = 6
    /// The least processor use, in percent, that a row with a context bar still mentions.
    static let busyCPU = 10.0

    /// The processor use a row shows: any reading while there is no context to go by, and after that only a busy one.
    static func cpu(_ cpu: Double?, hasContext: Bool) -> Double? {
        guard let cpu, !hasContext || cpu.rounded() >= busyCPU else { return nil }
        return cpu
    }

    /// The fill, in percent, at which a context bar turns orange.
    static let fullContext = 70.0

    /// Whether a context is full enough to stand out. Rounded like the label beside the bar.
    static func nearlyFull(_ context: Double) -> Bool { context.rounded() >= fullContext }

    /// How long ago, in the largest whole unit: "40s", "4m", "2h", "3d".
    static func age(_ since: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(since)))
        return s < 60 ? "\(s)s" : s < 3600 ? "\(s / 60)m" : s < 86400 ? "\(s / 3600)h" : "\(s / 86400)d"
    }

    /// The folder with the home folder written as "~".
    static func folder(_ path: String, home: String) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// The session's name, or else its folder's, or else just what it is.
    static func name(_ s: SessionInfo) -> String {
        if let n = s.name, !n.isEmpty { return n }
        if let f = s.folder, !f.isEmpty { return URL(fileURLWithPath: f).lastPathComponent }
        return "Claude Code"
    }

    /// Which rows to list and how many are left out. Working sessions are kept first, and the order stays as given.
    static func visible(_ all: [SessionInfo], limit: Int = limit) -> (rows: [SessionInfo], hidden: Int) {
        guard all.count > limit else { return (all, 0) }
        let kept = Set((all.filter(\.working) + all.filter { !$0.working }).prefix(limit).map(\.id))
        return (all.filter { kept.contains($0.id) }, all.count - limit)
    }
}

/// Where the pointer is, and so whether the sessions panel should be open.
struct SessionsHover: Equatable {
    /// Long enough that passing over the line doesn't open the panel, and leaving has time to cross to the panel.
    static let openDelay = 0.15, closeDelay = 0.3

    var overLine = false, overPanel = false
    /// Set by a click, which keeps it open wherever the pointer goes.
    private(set) var pinned = false
    /// Set by a click that closes it, until the pointer leaves, so it doesn't open again under the pointer.
    private var dismissed = false
    private var clicked = false

    var wanted: Bool { pinned || (!dismissed && (overLine || overPanel)) }

    /// A click on the sessions line: pins it open, or closes a pinned one.
    mutating func toggle() {
        if pinned { pinned = false; dismissed = true } else { pinned = true; dismissed = false }
        clicked = true
    }

    /// Seconds to wait before it becomes `wanted`, or nil if it already is.
    mutating func delay(shown: Bool) -> Double? {
        defer { clicked = false }
        if !overLine && !overPanel { dismissed = false }
        guard wanted != shown else { return nil }
        return clicked ? 0 : wanted ? Self.openDelay : Self.closeDelay
    }
}
