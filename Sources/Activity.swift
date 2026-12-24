import Combine
import Darwin
import Foundation

/// What is running: the Claude Code command line tool, or the Claude desktop app.
enum ActivityKind { case code, desktop }

/// How busy each of them is, as a share of one CPU core, and whether they are running at all.
struct ActivitySample: Equatable {
    var code = 0.0, desktop = 0.0
    var codeRunning = false, desktopRunning = false
    /// Claude Code processes seen (about one per session), each named by its process id and start time.
    var codeIDs: Set<String> = []
    /// How many of them used at least `ActivityRules.workingPercent` of a core during this reading. A process first seen in this reading never counts.
    var codeWorking = 0
    var codeSessions: Int { codeIDs.count }
}

/// The pure decisions behind the graph, kept apart from libproc so the tests can check them.
enum ActivityRules {
    /// Decides from a process's name and executable path whether it belongs to Claude Code or the Claude app.
    static func kind(name: String, path: String) -> ActivityKind? {
        // Chrome keeps this helper of its Claude extension running even when the app is closed.
        if path.hasSuffix("/chrome-native-host") { return nil }
        if path.contains("/Claude.app/") { return .desktop } // the app and all its helper processes
        // Started through a link, a process takes its name from the real file, which the native installer
        // names after the version (`.../claude/versions/2.1.0`), so the folder is matched too.
        if name == "claude" || path.contains("/claude/versions/") { return .code }
        return nil
    }

    /// Turns CPU use into a 0...1 height. The root keeps light activity visible next to a full core.
    static func level(_ percent: Double) -> Double { pow(min(max(percent, 0), 100) / 100, 0.5) }

    /// A Claude Code session counts as working when it uses at least this share of a core. Waiting for a reply costs almost nothing.
    static let workingPercent = 3.0

    /// "3 sessions · 2 working", for the line under the graph.
    static func sessionsLabel(sessions: Int, working: Int) -> String {
        sessions == 0 ? "No sessions" : "\(sessions) session\(sessions == 1 ? "" : "s") · \(working) working"
    }

    /// Words for the legend next to the graph.
    static func label(percent: Double, running: Bool) -> String {
        !running ? "off" : percent < 2 ? "idle" : "\(Int(percent.rounded()))%"
    }
}

/// Measures how much CPU time Claude's processes used since the last call, using the same numbers as Activity Monitor.
final class ActivitySampler {
    /// `started` tells a process from a later one that was given the same pid.
    private struct Tracked { var kind: ActivityKind?; var total: UInt64; var started: UInt64 }
    private var tracked: [pid_t: Tracked] = [:]
    private var scanned: [pid_t: (started: UInt64, isCode: Bool)] = [:]
    private var lastAt: UInt64?
    private let ticksToNanos: Double
    private let ownParent: pid_t?

    /// Claude Code started by `ownParent` isn't counted: Tokenotch's own usage checks are not the user's activity.
    init(ignoringChildrenOf ownParent: pid_t? = nil) {
        self.ownParent = ownParent
        var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
        ticksToNanos = Double(tb.numer) / Double(max(tb.denom, 1))
    }

    private func cpuTime(_ pid: pid_t) -> UInt64? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        return UInt64(Double(info.pti_total_user + info.pti_total_system) * ticksToNanos)
    }

    /// Start time in microseconds, and whether it is a process of this user to look at, or nil if it can't be read.
    private func owner(_ pid: pid_t) -> (started: UInt64, mine: Bool)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return (info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec, info.pbi_uid == getuid() && ownParent.map { pid_t(info.pbi_ppid) != $0 } ?? true)
    }

    private func classify(_ pid: pid_t) -> ActivityKind? {
        var name = [CChar](repeating: 0, count: 256), path = [CChar](repeating: 0, count: 4096)
        proc_name(pid, &name, UInt32(name.count))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
        func text(_ a: [CChar]) -> String { String(decoding: a.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
        return ActivityRules.kind(name: text(name), path: text(path))
    }

    /// The first call only sets a baseline: it reports nothing running and no CPU, but does list the Claude Code processes in `codeIDs`.
    func sample() -> ActivitySample {
        let now = DispatchTime.now().uptimeNanoseconds
        let count = Int(proc_listallpids(nil, 0))
        guard count > 0 else { return ActivitySample() }
        var pids = [pid_t](repeating: 0, count: count + 32)
        let got = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        let alive = Set(pids.prefix(max(got, 0)).filter { $0 > 0 })
        tracked = tracked.filter { alive.contains($0.key) }

        let elapsed = lastAt.map { Double(now - $0) } ?? 0
        var out = ActivitySample()
        for pid in alive {
            guard let who = owner(pid) else { continue }
            // New to us, or the pid now belongs to a different process: look at it by name once.
            if tracked[pid]?.started != who.started {
                let kind = who.mine ? classify(pid) : nil // other users' processes can't be measured and aren't ours to read
                tracked[pid] = Tracked(kind: kind, total: kind == nil ? 0 : cpuTime(pid) ?? 0, started: who.started)
                if kind == .code { out.codeIDs.insert("\(pid):\(who.started)") }
                if kind != nil, lastAt != nil { markRunning(kind, &out) }
                continue
            }
            guard let t = tracked[pid], let kind = t.kind, let total = cpuTime(pid) else { continue }
            let percent = elapsed > 0 && total >= t.total ? Double(total - t.total) / elapsed * 100 : 0
            tracked[pid]?.total = total
            if kind == .code { out.codeIDs.insert("\(pid):\(t.started)") }
            guard lastAt != nil else { continue }
            markRunning(kind, &out)
            if kind == .code {
                out.code += percent
                if percent >= ActivityRules.workingPercent { out.codeWorking += 1 }
            } else { out.desktop += percent }
        }
        lastAt = now
        return out
    }

    /// Claude Code sessions that exist right now, without measuring CPU. Only processes new since the last scan are looked
    /// at by name, so after the first call it costs about half a millisecond. Keeps its own memory, apart from `sample()`.
    func scanSessions() -> Set<String> {
        let count = Int(proc_listallpids(nil, 0))
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: count + 32)
        let got = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        let alive = Set(pids.prefix(max(got, 0)).filter { $0 > 0 })
        scanned = scanned.filter { alive.contains($0.key) }
        var out = Set<String>()
        for pid in alive {
            guard let who = owner(pid) else { continue }
            if scanned[pid]?.started != who.started {
                scanned[pid] = (who.started, who.mine && classify(pid) == .code)
            }
            if scanned[pid]?.isCode == true { out.insert("\(pid):\(who.started)") }
        }
        return out
    }

    /// Forgets everything seen so far, so a long pause can't confuse later readings with old ones.
    func reset() { tracked = [:]; lastAt = nil }

    private func markRunning(_ kind: ActivityKind?, _ s: inout ActivitySample) {
        if kind == .code { s.codeRunning = true } else if kind == .desktop { s.desktopRunning = true }
    }
}

/// A rolling window of the most recent readings, newest last.
struct ActivityHistory: Equatable {
    static let length = 60
    private(set) var code = [Double](repeating: 0, count: length)
    private(set) var desktop = [Double](repeating: 0, count: length)
    /// Claude Code and the Claude app added together.
    var total: [Double] { zip(code, desktop).map { $0 + $1 } }
    mutating func push(_ s: ActivitySample) {
        code.removeFirst(); code.append(s.code)
        desktop.removeFirst(); desktop.append(s.desktop)
    }
}

/// Claude Code sessions seen today: how many different ones, and the most at once.
/// Only what Tokenotch saw counts, so a session that began and ended between two readings is missed, and `peak` is a lower bound.
struct SessionStats: Equatable, Codable {
    var day = ""
    var peak = 0
    private(set) var seen: Set<String> = []
    var sessions: Int { seen.count }

    /// Adds a reading. Starts over when the day changes. Returns whether anything changed, so callers save only then.
    @discardableResult
    mutating func record(_ ids: Set<String>, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let today = Self.dayKey(now, calendar)
        var changed = false
        if day != today { self = SessionStats(day: today); changed = true }
        if !ids.isSubset(of: seen) { seen.formUnion(ids); changed = true }
        if ids.count > peak { peak = ids.count; changed = true }
        return changed
    }

    /// The local calendar day, as "2026-1-5" (no zero padding). Only ever compared for equality.
    static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
}

/// Takes a reading once a second, while the dropdown is open or the menu bar shows the graph, and otherwise only looks for
/// sessions once a minute. The dropdown's copy only changes while it is on screen, so a hidden graph causes no drawing at all.
@MainActor final class ActivityMonitor: ObservableObject {
    /// What the dropdown draws. Updated only while it is viewed.
    @Published private(set) var history = ActivityHistory()
    @Published private(set) var latest = ActivitySample()
    /// Today's session totals for the dropdown. Like `history`, updated only while it is viewed.
    @Published private(set) var stats = SessionStats()
    /// Always up to date, and saved to defaults under `statsKey` whenever it changes.
    private var recentStats = SessionStats()
    private static let statsKey = "sessionStats"
    /// Always up to date, for the menu bar.
    private(set) var recent = ActivityHistory()
    private var recentLatest = ActivitySample()
    /// When the newest reading arrived, so the graph can glide between readings.
    private(set) var lastAt = Date()
    /// Fires after every reading.
    let updates = PassthroughSubject<Void, Never>()
    /// Set while the dropdown is open. Showing it again brings its copy up to date at once.
    var isViewed = false {
        didSet { if isViewed && !oldValue { history = recent; latest = recentLatest; stats = recentStats } }
    }
    init() {
        if !CommandLine.arguments.contains("--fake-activity"), let data = UserDefaults.standard.data(forKey: Self.statsKey), let saved = try? JSONDecoder().decode(SessionStats.self, from: data) {
            recentStats = saved; stats = saved
        }
    }
    private let sampler = ActivitySampler(ignoringChildrenOf: getpid())
    private var timer: Timer?
    private var watcher: Timer?
    /// `--fake-activity` draws made-up waves, for screenshots and testing how the graph looks.
    private let fake = CommandLine.arguments.contains("--fake-activity")
    private var ticks = 0.0

    /// Starts the once-a-second readings in place of the minute scan. Does nothing if already running.
    func start() {
        guard timer == nil else { return }
        watcher?.invalidate(); watcher = nil
        // Don't show the minute from the last time as if it were now.
        recent = ActivityHistory(); recentLatest = ActivitySample()
        if isViewed { history = recent; latest = recentLatest }
        let baseline = sampler.sample()
        if !fake { note(baseline) } // a baseline, so the first real reading covers one second; its sessions still count
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = 0.2
    }

    /// Stops the once-a-second readings and goes back to the minute scan.
    func stop() {
        timer?.invalidate(); timer = nil; sampler.reset()
        startWatching()
    }

    /// While nothing else is sampled, looks for Claude Code sessions once a minute, so today's totals don't depend on the dropdown being open.
    /// Does nothing if already watching, so `stop()` can be called again and again.
    private func startWatching() {
        guard watcher == nil, !fake else { return }
        note(sampler.scanSessions())
        watcher = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; self.note(self.sampler.scanSessions()) }
        }
        watcher?.tolerance = 15
    }

    private func tick() {
        let s = fake ? synthetic() : sampler.sample()
        recent.push(s); recentLatest = s; lastAt = Date()
        note(s)
        if isViewed { history = recent; latest = s }
        updates.send()
    }

    private func note(_ s: ActivitySample) { note(s.codeIDs) }

    /// Adds the sessions seen in a reading to today's totals, and saves them only when they change.
    private func note(_ ids: Set<String>) {
        guard recentStats.record(ids) else { return }
        // `--fake-activity` totals are made up, so they are shown but never saved.
        if !fake, let data = try? JSONEncoder().encode(recentStats) { UserDefaults.standard.set(data, forKey: Self.statsKey) }
        if isViewed { stats = recentStats }
    }

    private func synthetic() -> ActivitySample {
        ticks += 1
        let burst = max(0, sin(ticks / 4.0)), wave = max(0, sin(ticks / 2.3 + 1))
        return ActivitySample(code: 6 + 80 * burst * burst + 8 * wave, desktop: 3 + 45 * wave * wave,
                              codeRunning: true, desktopRunning: true,
                              codeIDs: Set((0..<(2 + Int(burst * 2))).map { "fake\(Int(ticks / 12) + $0)" }), codeWorking: burst > 0.3 ? 2 : 1)
    }
}
