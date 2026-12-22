import AppKit
import SwiftUI

struct Limit: Equatable { var percent: Double; var resetsAt: Date? }
struct Share: Equatable, Identifiable { var id: String; var name: String; var percentOfLimit: Double }
struct Account: Equatable { var name = "Claude user"; var email = ""; var plan = "Claude"; var since: Date? }

/// Claude publishes no monthly plan limit, so this adds up weekly usage as it is
/// observed and compares it with the weekly allowances that fit in the calendar month.
struct MonthTracker: Codable, Equatable {
    var month = ""
    var points = 0.0            // 100 points = one full weekly allowance
    var lastPercent: Double?
    var lastReset: Date?
    var trackedSince = Date()
    var account = ""

    static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: d)
        return "\(c.year!)-\(c.month!)"
    }
    mutating func record(_ percent: Double, reset: Date?, account id: String, now: Date = Date()) {
        if account != id { self = MonthTracker(); account = id; trackedSince = now }
        let delta: Double
        if let last = lastPercent {
            let sameWindow = abs((reset ?? now).timeIntervalSince(lastReset ?? now)) < 3600
            // A big fall inside one window means the limit was reset early.
            delta = (!sameWindow || percent < last - 1) ? percent : max(0, percent - last)
        } else { delta = percent }
        let k = Self.key(now)
        if month != k { month = k; points = 0 }
        points += delta
        // Ignore small downward jitter so it isn't counted twice on the way back up.
        if let last = lastPercent, delta == 0 { lastPercent = max(last, percent) } else { lastPercent = percent }
        lastReset = reset
    }
    func percent(now: Date = Date()) -> Double {
        let days = Double(Calendar.current.range(of: .day, in: .month, for: now)?.count ?? 30)
        return min(100, points / (days / 7))
    }
}

func parseDate(_ v: Any?) -> Date? {
    guard let s = v as? String else { return nil }
    let f = ISO8601DateFormatter()
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.date(from: s)
}
func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

@MainActor final class UsageStore: ObservableObject {
    @Published var session: Limit?
    @Published var weekly: Limit?
    @Published var credits: Limit?
    @Published var shares: [Share] = []
    @Published var account = Account()
    @Published var month = MonthTracker()
    @Published var fetchedAt: Date?
    @Published var refreshing = false
    @Published var error: String?
    @Published var claudeRunning = false
    @Published var warning = 75.0
    @Published var critical = 90.0

    private let config = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
    private var lastModified: Date?
    private var timers: [Timer] = []

    func start() {
        if let d = UserDefaults.standard.data(forKey: "month"),
           let m = try? JSONDecoder().decode(MonthTracker.self, from: d) { month = m }
        tick(); refresh()
        // Cheap modification check: shows Claude Code's own updates within 2 seconds.
        timers.append(.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() } })
        // Claude Code refetches at most once a minute.
        timers.append(.scheduledTimer(withTimeInterval: 65, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() } })
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() } }
    }

    private func tick() {
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").isEmpty
        if running != claudeRunning { claudeRunning = running }
        let m = (try? FileManager.default.attributesOfItem(atPath: config.path))?[.modificationDate] as? Date
        if m != lastModified { lastModified = m; load() }
    }

    func load() {
        guard let data = try? Data(contentsOf: config),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let o = root["oauthAccount"] as? [String: Any] ?? [:]
        let tier = (o["organizationRateLimitTier"] as? String ?? "") + (o["userRateLimitTier"] as? String ?? "")
        var plan = (o["organizationType"] as? String ?? "claude").split(separator: "_").map(\.capitalized).joined(separator: " ")
        if tier.contains("20x") { plan += " 20x" } else if tier.contains("5x") { plan += " 5x" }
        account = Account(name: o["displayName"] as? String ?? o["fullName"] as? String ?? "Claude user",
                          email: o["emailAddress"] as? String ?? "", plan: plan,
                          since: parseDate(o["subscriptionCreatedAt"]))

        guard let cache = root["cachedUsageUtilization"] as? [String: Any],
              let u = cache["utilization"] as? [String: Any],
              let ms = num(cache["fetchedAtMs"]) else { return }
        let id = cache["accountUuid"] as? String ?? ""
        // After switching accounts the cache can still describe the old one.
        if let current = o["accountUuid"] as? String, current != id {
            session = nil; weekly = nil; credits = nil; shares = []; fetchedAt = nil
            return
        }
        func limit(_ k: String) -> Limit? {
            guard let d = u[k] as? [String: Any], let p = num(d["utilization_precise"]) ?? num(d["utilization"]) else { return nil }
            return Limit(percent: p, resetsAt: parseDate(d["resets_at"]))
        }
        session = limit("five_hour"); weekly = limit("seven_day")
        let extra = u["extra_usage"] as? [String: Any]
        credits = extra?["is_enabled"] as? Bool == true ? limit("extra_usage") : nil
        if let m = u["meter"] as? [String: Any] { warning = num(m["warning"]) ?? 75; critical = num(m["critical"]) ?? 90 }
        let rows = (u["seven_day_breakdown"] as? [String: Any])?["rows"] as? [[String: Any]] ?? []
        shares = rows.compactMap { r in
            guard let k = r["key"] as? String, let p = num(r["percent_of_limit"]), p > 0 else { return nil }
            return Share(id: k, name: r["display_name"] as? String ?? k, percentOfLimit: p)
        }
        let stamp = Date(timeIntervalSince1970: ms / 1000)
        if stamp != fetchedAt {
            fetchedAt = stamp
            if let w = weekly {
                month.record(w.percent, reset: w.resetsAt, account: id)
                UserDefaults.standard.set(try? JSONEncoder().encode(month), forKey: "month")
            }
        }
    }

    /// Asks the Claude Code CLI for `/usage`. It makes no model call and uses no tokens,
    /// and this app never sees the login token.
    func refresh() {
        guard !refreshing else { return }
        let home = NSHomeDirectory()
        guard let cli = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first(where: FileManager.default.isExecutableFile) else { error = "Claude Code CLI not found"; return }
        refreshing = true
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cli)
        p.arguments = ["-p", "/usage", "--no-session-persistence", "--setting-sources", "", "--strict-mcp-config", "--output-format", "json"]
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tokenotch")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        p.currentDirectoryURL = dir
        p.environment = ["HOME": home, "USER": NSUserName(), "PATH": "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { proc in
            let ok = proc.terminationStatus == 0
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.refreshing = false
                self.load()
                let stale = self.fetchedAt.map { Date().timeIntervalSince($0) > 300 } ?? true
                self.error = !ok || stale ? "Can't sync. Check Claude Code is signed in." : nil
            } }
        }
        do { try p.run() } catch { refreshing = false; self.error = "Couldn't run Claude Code"; return }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30) { if p.isRunning { p.terminate() } }
    }
}
