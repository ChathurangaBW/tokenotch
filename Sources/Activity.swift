import Combine
import Darwin
import Foundation

/// What is running: the Claude Code command line tool, or the Claude desktop app.
enum ActivityKind { case code, desktop }

/// How busy each of them is, as a share of one CPU core, and whether they are running at all.
struct ActivitySample: Equatable {
    var code = 0.0, desktop = 0.0
    var codeRunning = false, desktopRunning = false
    /// Open Claude Code sessions, each named by its process id and start time.
    var codeIDs: Set<String> = []
    /// How many of them are working on something right now.
    var codeWorking = 0
    var codeSessions: Int { codeIDs.count }
    /// The same sessions with what the sessions panel shows about each, oldest first.
    var sessions: [SessionInfo] = []
}

/// One open Claude Code session, as the sessions panel lists it. Everything but the CPU use comes from Claude Code's session file.
struct SessionInfo: Equatable, Identifiable {
    /// The process id and start time, as in `ActivitySample.codeIDs`.
    let id: String
    /// Claude Code's own id for the session, which its status line also gets.
    var sessionID: String?
    var name: String?
    /// The folder it is working in.
    var folder: String?
    var working: Bool
    /// When it last changed between working and idle.
    var since: Date?
    /// Percent of one core, or nil when CPU use isn't measured.
    var cpu: Double?
    /// When its process started, in microseconds since 1970.
    var started: UInt64 = 0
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
        // The npm package names its program `claude.exe`, on the Mac too.
        if name == "claude" || name == "claude.exe" || path.contains("/claude/versions/") { return .code }
        return nil
    }

    /// Turns CPU use into a 0...1 height. The root keeps light activity visible next to a full core.
    static func level(_ percent: Double) -> Double { pow(min(max(percent, 0), 100) / 100, 0.5) }

    /// Used only for a session without a status file: it counts as working when it uses at least this share of a core.
    static let workingPercent = 3.0
    /// Claude Code's own status decides; CPU use is only a guess for when there is none.
    static func isWorking(busy: Bool?, percent: Double) -> Bool { busy ?? (percent >= workingPercent) }

    /// "3 sessions · 2 working", for the line under the graph.
    static func sessionsLabel(sessions: Int, working: Int) -> String {
        sessions == 0 ? "No sessions" : "\(sessions) session\(sessions == 1 ? "" : "s") · \(working) working"
    }

    /// Words for the legend next to the graph.
    static func label(percent: Double, running: Bool) -> String {
        !running ? "off" : percent < 2 ? "idle" : "\(Int(percent.rounded()))%"
    }
}

/// What Claude Code notes about each open session in `~/.claude/sessions/<process id>.json`. Only the fields below are read.
struct SessionFile: Decodable, Equatable {
    var pid: pid_t
    /// Milliseconds since 1970, a moment after the process started.
    var startedAt: Double?
    var status: String?
    var sessionId: String? = nil
    var name: String? = nil
    var cwd: String? = nil
    /// Milliseconds since 1970, when `status` last changed.
    var statusUpdatedAt: Double? = nil
    /// Whether it is working on a request, or nil if this version of Claude Code doesn't say.
    var busy: Bool? { status.map { $0 == "busy" } }
    /// False when the file was left behind by a session that is gone and `processStart` (microseconds) belongs to a later process.
    func matches(processStart: UInt64) -> Bool { startedAt.map { Double(processStart) / 1000 <= $0 + 1000 } ?? true }

    static func readAll(in folder: URL?) -> [pid_t: SessionFile] {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [:] }
        var out: [pid_t: SessionFile] = [:]
        for name in names where name.hasSuffix(".json") {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)),
                  let file = try? JSONDecoder().decode(SessionFile.self, from: data), file.pid > 0 else { continue }
            out[file.pid] = file
        }
        return out
    }
}

extension SessionFile {
    private enum Keys: String, CodingKey { case pid, startedAt, status, sessionId, name, cwd, statusUpdatedAt }
    /// Only the process id is required. A field of an unexpected type is dropped rather than losing the whole session.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        pid = try c.decode(pid_t.self, forKey: .pid)
        startedAt = try? c.decode(Double.self, forKey: .startedAt)
        status = try? c.decode(String.self, forKey: .status)
        sessionId = try? c.decode(String.self, forKey: .sessionId)
        name = try? c.decode(String.self, forKey: .name)
        cwd = try? c.decode(String.self, forKey: .cwd)
        statusUpdatedAt = try? c.decode(Double.self, forKey: .statusUpdatedAt)
    }
}

/// Measures how much CPU time Claude's processes used since the last call, using the same numbers as Activity Monitor.
final class ActivitySampler {
    /// `started` tells a process from a later one that was given the same pid.
    private struct Tracked { var kind: ActivityKind?; var total: UInt64; var started: UInt64; var isSession = false }
    private var tracked: [pid_t: Tracked] = [:]
    private var scanned: [pid_t: (started: UInt64, isSession: Bool)] = [:]
    private var lastAt: UInt64?
    private let ticksToNanos: Double
    private let ownParent: pid_t?
    private let sessionFolder: URL?
    private let launcher: pid_t?

    /// Claude Code started by `ownParent` isn't counted: Tokenotch's own usage checks are not the user's activity.
    /// `sessionFolder` is where Claude Code keeps its session files. What `launcher` starts itself is never taken for a helper
    /// of Claude Code, so the tests give the same result when Claude Code runs them.
    init(ignoringChildrenOf ownParent: pid_t? = nil, sessionFolder: URL? = nil, launcher: pid_t? = nil) {
        self.ownParent = ownParent; self.sessionFolder = sessionFolder; self.launcher = launcher
        var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
        ticksToNanos = Double(tb.numer) / Double(max(tb.denom, 1))
    }

    private func cpuTime(_ pid: pid_t) -> UInt64? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        return UInt64(Double(info.pti_total_user + info.pti_total_system) * ticksToNanos)
    }

    /// Start time in microseconds, whether it is a process of this user to look at, and its parent, or nil if it can't be read.
    private func owner(_ pid: pid_t) -> (started: UInt64, mine: Bool, parent: pid_t)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return (info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec, info.pbi_uid == getuid() && ownParent.map { pid_t(info.pbi_ppid) != $0 } ?? true, pid_t(info.pbi_ppid))
    }

    /// Claude Code runs its searches (`rg`, `grep`, `find`) and other helpers from its own program file, so they look just like
    /// a session. They are told apart by who started them: a search left running in the background has lost its parent, but still
    /// belongs to the terminal session of the command that Claude ran.
    private func startedByClaude(_ pid: pid_t) -> Bool {
        func leadsToClaude(_ start: pid_t) -> Bool {
            var at = start
            for _ in 0..<32 {
                guard at > 1 else { return false }
                if classify(at) == .code { return true }
                guard let next = owner(at)?.parent, next != at else { return false }
                at = next
            }
            return false
        }
        if let parent = owner(pid)?.parent {
            if parent == launcher { return false }
            if leadsToClaude(parent) { return true }
        }
        let leader = getsid(pid)
        return leader > 0 && leader != pid && leadsToClaude(leader)
    }

    /// The open sessions and how many are working. `found` are the processes that look like sessions, with their CPU use.
    /// Claude Code's own files decide when there are any. They also add sessions with another process name, such as npm installs.
    private func sessions(_ found: [pid_t: (started: UInt64, percent: Double)], measured: Bool) -> [SessionInfo] {
        let files = SessionFile.readAll(in: sessionFolder)
        func info(_ pid: pid_t, _ started: UInt64, _ file: SessionFile?, _ percent: Double, cpu: Double?) -> SessionInfo {
            SessionInfo(id: "\(pid):\(started)", sessionID: file?.sessionId, name: file?.name, folder: file?.cwd,
                        working: ActivityRules.isWorking(busy: file?.busy, percent: percent),
                        since: file?.statusUpdatedAt.map { Date(timeIntervalSince1970: $0 / 1000) },
                        cpu: cpu, started: started)
        }
        var out = found.map { pid, p in info(pid, p.started, files[pid].flatMap { $0.matches(processStart: p.started) ? $0 : nil }, p.percent, cpu: measured ? p.percent : nil) }
        for (pid, file) in files where found[pid] == nil {
            guard let who = owner(pid), who.mine, file.matches(processStart: who.started) else { continue }
            out.append(info(pid, who.started, file, 0, cpu: nil))
        }
        return out.sorted { ($0.started, $0.id) < ($1.started, $1.id) }
    }

    private func fill(_ out: inout ActivitySample, _ all: [SessionInfo]) {
        out.sessions = all
        out.codeIDs = Set(all.map(\.id))
        out.codeWorking = all.filter(\.working).count
    }

    private func classify(_ pid: pid_t) -> ActivityKind? {
        var name = [CChar](repeating: 0, count: 256), path = [CChar](repeating: 0, count: 4096)
        proc_name(pid, &name, UInt32(name.count))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
        func text(_ a: [CChar]) -> String { String(decoding: a.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
        return ActivityRules.kind(name: text(name), path: text(path))
    }

    /// The first call only sets a baseline: it reports nothing running and no CPU, but does list the open sessions.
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
        var found: [pid_t: (started: UInt64, percent: Double)] = [:]
        for pid in alive {
            guard let who = owner(pid) else { continue }
            // New to us, or the pid now belongs to a different process: look at it by name once.
            if tracked[pid]?.started != who.started {
                let kind = who.mine ? classify(pid) : nil // other users' processes can't be measured and aren't ours to read
                let isSession = kind == .code && !startedByClaude(pid)
                tracked[pid] = Tracked(kind: kind, total: kind == nil ? 0 : cpuTime(pid) ?? 0, started: who.started, isSession: isSession)
                if isSession { found[pid] = (who.started, 0) }
                if kind != nil, lastAt != nil { markRunning(kind, &out) }
                continue
            }
            guard let t = tracked[pid], let kind = t.kind, let total = cpuTime(pid) else { continue }
            let percent = elapsed > 0 && total >= t.total ? Double(total - t.total) / elapsed * 100 : 0
            tracked[pid]?.total = total
            if t.isSession { found[pid] = (t.started, percent) }
            guard lastAt != nil else { continue }
            markRunning(kind, &out)
            if kind == .code { out.code += percent } else { out.desktop += percent }
        }
        fill(&out, sessions(found, measured: elapsed > 0))
        lastAt = now
        return out
    }

    /// Claude Code sessions that exist right now.
    func scanSessions() -> Set<String> { sampleSessions().codeIDs }

    /// The open sessions and how many are working, without measuring CPU. Only processes new since the last scan are looked
    /// at by name, so after the first call it costs about half a millisecond. Keeps its own memory, apart from `sample()`.
    /// A session without a status file never counts as working here.
    func sampleSessions() -> ActivitySample {
        let count = Int(proc_listallpids(nil, 0))
        guard count > 0 else { return ActivitySample() }
        var pids = [pid_t](repeating: 0, count: count + 32)
        let got = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        let alive = Set(pids.prefix(max(got, 0)).filter { $0 > 0 })
        scanned = scanned.filter { alive.contains($0.key) }
        var found: [pid_t: (started: UInt64, percent: Double)] = [:]
        for pid in alive {
            guard let who = owner(pid) else { continue }
            if scanned[pid]?.started != who.started {
                scanned[pid] = (who.started, who.mine && classify(pid) == .code && !startedByClaude(pid))
            }
            if scanned[pid]?.isSession == true { found[pid] = (who.started, 0) }
        }
        var out = ActivitySample()
        fill(&out, sessions(found, measured: false))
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
    /// How many of them were really measured since it started, up to `length`. The rest are only zeros.
    private(set) var measured = 0
    /// Claude Code and the Claude app added together.
    var total: [Double] { zip(code, desktop).map { $0 + $1 } }
    mutating func push(_ s: ActivitySample) {
        measured = min(Self.length, measured + 1)
        code.removeFirst(); code.append(s.code)
        desktop.removeFirst(); desktop.append(s.desktop)
    }
}

/// Where the dropdown's graph puts its readings. The newest one starts just outside the right edge and glides in until the next
/// reading arrives. A new graph shows few readings, wide apart, and then slowly zooms out to the last minute, so it is never an
/// empty line that takes a minute to fill.
struct GraphMotion: Equatable {
    /// Seconds across the graph: when it is new, and when it is full.
    static let shortest = 7, longest = ActivityHistory.length - 2
    /// Readings to draw. The first is drawn twice, so there is a line from the start.
    let points: Int
    private let from: Double, to: Double

    init(measured: Int) {
        points = measured == 0 ? 0 : min(ActivityHistory.length, measured + 1)
        func span(_ n: Int) -> Double { Double(min(Self.longest, max(Self.shortest, n))) }
        from = span(points - 2); to = span(points - 1)
    }
    /// How far a reading is from the left edge just after the newest one arrived. `age` 0 is the newest.
    func start(age: Int, width: Double) -> Double { width - Double(age - 1) * width / from }
    /// What the whole line does until the next reading: move by `shift` while its width changes by `scale`.
    var scale: Double { from / to }
    func shift(width: Double) -> Double { from == to ? -width / from : 0 }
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
    /// When the newest reading arrived.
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
    private let sampler = ActivitySampler(ignoringChildrenOf: getpid(),
                                          sessionFolder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions"))
    private var timer: Timer?
    private var watcher: Timer?
    /// `--fake-activity` draws made-up waves, for screenshots and testing how the graph looks.
    private let fake = CommandLine.arguments.contains("--fake-activity")
    private var ticks = 0.0
    /// Whether the once-a-second readings measure CPU use, or only look at the sessions.
    private var cpu = true

    /// Starts the once-a-second readings in place of the minute scan. Does nothing if already running the same way.
    func start(cpu: Bool) {
        guard timer == nil || cpu != self.cpu else { return }
        self.cpu = cpu
        timer?.invalidate(); sampler.reset()
        watcher?.invalidate(); watcher = nil
        // Don't show the minute from the last time as if it were now.
        // The first sample is a baseline, so the first real reading covers the time since then. It has no CPU use yet, but does have the open sessions.
        recent = ActivityHistory(); recentLatest = read()
        note(recentLatest)
        if isViewed { history = recent; latest = recentLatest }
        // The first reading comes sooner, so the graph starts at once.
        let t = Timer(fire: Date().addingTimeInterval(0.3), interval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.05 // the graph glides from one reading to the next
        RunLoop.main.add(t, forMode: .common) // also while a menu is open
        timer = t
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

    private func read() -> ActivitySample { fake ? synthetic() : cpu ? sampler.sample() : sampler.sampleSessions() }

    private func tick() {
        let s = read()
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
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let made = [("checkout-flow", "shop", true, 240.0, 31.0), ("fix-flaky-tests", "api", true, 40, 10), ("docs-site", "docs", false, 720, 0)]
        let rows = made.enumerated().map { i, m in
            SessionInfo(id: "fake\(i)", sessionID: "fake-\(i)", name: m.0, folder: home + "/code/" + m.1, working: m.2,
                        since: Date().addingTimeInterval(-m.3), cpu: cpu ? m.4 : nil, started: UInt64(i))
        }
        return ActivitySample(code: 6 + 80 * burst * burst + 8 * wave, desktop: 3 + 45 * wave * wave,
                              codeRunning: true, desktopRunning: true,
                              codeIDs: Set(rows.map(\.id)), codeWorking: 2, sessions: rows)
    }
}
