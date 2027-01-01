import Foundation

/// Usage that Claude Code received with its latest reply, passed on through its status line.
struct LiveSample: Codable, Equatable {
    struct Window: Codable, Equatable { var percent: Double; var resetsAt: Date? }
    var account: String
    var at: Date        // when these numbers were new
    var seen: Date?     // when they were last repeated
    var session: Window?
    var weekly: Window?
    /// The model's short name, and how full the session's context is in percent. For the sessions panel.
    var model: String? = nil
    var context: Double? = nil
}

/// Runs as Claude Code's status line command: `Tokenotch --statusline`.
/// It gets JSON on stdin after each reply, so it makes no requests of its own.
enum StatusLine {
    static func run(input: Data, folder: URL = LiveFeed.folder, config: URL = defaultConfig(), now: Date = Date()) -> String {
        guard let root = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              let limits = root["rate_limits"] as? [String: Any],
              let id = root["session_id"] as? String, !id.isEmpty,
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return "" }
        func window(_ k: String) -> LiveSample.Window? {
            guard let d = limits[k] as? [String: Any], let p = percentage(d["used_percentage"]) else { return nil }
            return .init(percent: p, resetsAt: num(d["resets_at"]).map { Date(timeIntervalSince1970: $0) })
        }
        let five = window("five_hour"), seven = window("seven_day")
        guard five != nil || seven != nil else { return "" }
        let file = folder.appendingPathComponent(id + ".json")
        // Idle sessions repeat old numbers, so only a change counts as news.
        let last = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(LiveSample.self, from: $0) }
        let repeated = last?.session == five && last?.weekly == seven
        if let account = repeated ? last?.account : accountID(config) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let model = (root["model"] as? [String: Any])?["display_name"] as? String
            let context = percentage((root["context_window"] as? [String: Any])?["used_percentage"])
            try? JSONEncoder().encode(LiveSample(account: account, at: repeated ? last!.at : now, seen: now, session: five, weekly: seven,
                                                 model: model, context: context)).write(to: file, options: .atomic)
        }
        return [five.map { "5h \(shown($0.percent))%" }, seven.map { "week \(shown($0.percent))%" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// Whole percent as Claude shows it: rounded up.
    static func shown(_ p: Double) -> Int { Int((p - 0.0001).rounded(.up)) }

    static func defaultConfig() -> URL {
        let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        return (dir ?? FileManager.default.homeDirectoryForCurrentUser).appendingPathComponent(".claude.json")
    }
    private static func accountID(_ config: URL) -> String? {
        guard let d = try? Data(contentsOf: config), let r = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return (r["oauthAccount"] as? [String: Any])?["accountUuid"] as? String
    }
}

/// The folder where the status line command leaves samples, one file per Claude Code session.
enum LiveFeed {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Tokenotch/live")

    /// What one session's status line last reported, or nil if it hasn't yet.
    static func sample(session id: String, in folder: URL = folder) -> LiveSample? {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
              let d = try? Data(contentsOf: folder.appendingPathComponent(id + ".json")) else { return nil }
        return try? JSONDecoder().decode(LiveSample.self, from: d)
    }

    /// All recent samples. Files from sessions unused for a week are deleted.
    static func read(_ folder: URL = folder, now: Date = Date()) -> [LiveSample] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { f in
            guard let d = try? Data(contentsOf: f), let s = try? JSONDecoder().decode(LiveSample.self, from: d) else { return nil }
            if now.timeIntervalSince(s.seen ?? s.at) > 7 * 86400 { try? FileManager.default.removeItem(at: f); return nil }
            return s
        }.sorted { $0.at < $1.at }
    }
}

/// Adds or removes the `statusLine` entry in Claude Code's settings.
struct LiveSetup {
    enum Problem: Error {
        case unreadable, unsafe, changed, temporaryPath, hooksDisabled
        var message: String {
            switch self {
            case .unreadable: "Claude Code's settings file has an error"
            case .unsafe: "Can't safely edit your statusLine setting"
            case .changed: "Settings just changed. Try again."
            case .temporaryPath: "Move Tokenotch to Applications first"
            case .hooksDisabled: "Hooks are disabled in Claude Code settings"
            }
        }
    }
    var settings = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    var support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tokenotch")
    var binary = Bundle.main.executablePath ?? ""
    private var backup: URL { support.appendingPathComponent("settings-backup.json") }
    private var saved: URL { support.appendingPathComponent("previous-statusline.json") }

    private static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Any existing status line keeps running and keeps its output. If Tokenotch is deleted, the command does nothing extra.
    func command(wrapping old: String?) -> String {
        let b = Self.quote(binary)
        guard let old else { return "[ -x \(b) ] && \(b) --statusline || true" }
        return "i=$(cat); [ -x \(b) ] && printf %s \"$i\" | \(b) --statusline >/dev/null; printf %s \"$i\" | sh -c \(Self.quote(old))"
    }

    /// The entry that was there before ours, or nil if there was none. The saved copy can be lost, for example when
    /// Application Support is cleared, but the original command is also inside our own. Throws if it can't be told.
    private func previous(_ o: [String: Any]) throws -> [String: Any]? {
        if let line = savedLine() { return line }
        guard var line = o["statusLine"] as? [String: Any], let c = current(o) else { return nil }
        if c.hasPrefix("[ -x "), c.hasSuffix(" --statusline || true") { return nil }
        guard c.hasPrefix("i=$(cat); [ -x "), let r = c.range(of: "; printf %s \"$i\" | sh -c '"), c.hasSuffix("'") else { throw Problem.unsafe }
        line["command"] = c[r.upperBound...].dropLast().replacingOccurrences(of: "'\\''", with: "'")
        return line
    }

    private func read() throws -> (Data, [String: Any]) {
        guard FileManager.default.fileExists(atPath: settings.path) else { return (Data("{}".utf8), [:]) }
        guard let d = try? Data(contentsOf: settings), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw Problem.unreadable }
        return (d, o)
    }
    private func current(_ o: [String: Any]) -> String? { (o["statusLine"] as? [String: Any])?["command"] as? String }
    private func ours(_ c: String?) -> Bool { c?.contains("--statusline") == true && c?.contains("Tokenotch") == true }

    var isOn: Bool { (try? read()).map { ours(current($0.1)) } ?? false }

    func turnOn() throws {
        // macOS runs a just-downloaded app from a path that disappears later.
        guard !binary.contains("/AppTranslocation/") else { throw Problem.temporaryPath }
        var (data, o) = try read()
        guard o["disableAllHooks"] as? Bool != true else { throw Problem.hooksDisabled } // also turns status lines off
        if let v = o["statusLine"], !(v is [String: Any]), !(v is NSNull) { throw Problem.unsafe } // not something we could wrap
        guard Self.canEdit(data, o) else { throw Problem.unsafe }
        let fm = FileManager.default
        try fm.createDirectory(at: support, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var old = o["statusLine"] as? [String: Any]
        if ours(current(o)) { old = try previous(o) } else {
            // Keep the exact original so it can be put back.
            try data.write(to: backup, options: .atomic)
            protectBackup()
            try? fm.removeItem(at: saved)
        }
        if let old { try JSONSerialization.data(withJSONObject: old).write(to: saved, options: .atomic) }
        var line = old ?? ["type": "command"]
        line["command"] = command(wrapping: old?["command"] as? String)
        o["statusLine"] = line
        guard let out = try edited(o, data) else { throw Problem.unsafe }
        try write(out, original: data)
    }

    func turnOff() throws {
        var (data, o) = try read()
        guard ours(current(o)) else { return }
        let rewritten = data == (try? pretty(o)) // 1.3.1 and older could reformat the whole file
        o["statusLine"] = try previous(o)
        let backup = try? Data(contentsOf: backup)
        let before = backup.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if rewritten, let backup, let before, (before as NSDictionary).isEqual(o) {
            try write(backup, original: data)
        } else {
            // Put the entry back as it was typed, if the backup still has the same one.
            var typed: Data?
            if let backup, let old = before?["statusLine"] as? NSDictionary, old.isEqual(o["statusLine"]) { typed = JSONEntry.find("statusLine", in: backup).map { backup[$0.value] } }
            try write(edited(o, data, entry: typed) ?? pretty(o), original: data)
        }
        try? FileManager.default.removeItem(at: saved)
    }

    /// The app may have moved since Live sync was turned on.
    func repair() {
        protectBackup()
        guard isOn, let c = (try? read()).flatMap({ current($0.1) }), !binary.contains("/AppTranslocation/"), !c.contains(Self.quote(binary)) else { return }
        try? turnOn()
    }

    /// Settings can hold secrets, so only the user may read the copy.
    private func protectBackup() { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path) }

    private func savedLine() -> [String: Any]? {
        (try? Data(contentsOf: saved)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private func write(_ out: Data, original: Data) throws {
        // Someone's settings may be a link into a dotfiles folder; write to the real file.
        let target = settings.resolvingSymlinksInPath()
        if FileManager.default.fileExists(atPath: target.path), try Data(contentsOf: target) != original { throw Problem.changed }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let mode = try? FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions]
        try out.write(to: target, options: .atomic)
        if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path) }
    }

    /// False for a repeated or oddly escaped entry, where the text we'd edit isn't the one that counts.
    private static func canEdit(_ d: Data, _ o: [String: Any]) -> Bool {
        guard let e = JSONEntry.find("statusLine", in: d) else { return o["statusLine"] == nil }
        return JSONEntry.find("statusLine", in: d, from: e.value.upperBound) == nil
    }

    /// Adds, replaces or removes only the `statusLine` entry, leaving every other byte as it was. Nil if that can't be done.
    private func edited(_ o: [String: Any], _ original: Data, entry typed: Data? = nil) throws -> Data? {
        var d = original
        let found = JSONEntry.find("statusLine", in: d)
        if let line = o["statusLine"] {
            let value = try typed ?? JSONSerialization.data(withJSONObject: line, options: [.withoutEscapingSlashes, .sortedKeys])
            if let found { d.replaceSubrange(found.value, with: value) } else if let brace = d.firstIndex(of: UInt8(ascii: "{")) {
                let empty = d[(brace + 1)...].first { !JSONEntry.isSpace($0) } == UInt8(ascii: "}")
                d.insert(contentsOf: Data("\n  \"statusLine\": ".utf8) + value + Data((empty ? "" : ",").utf8), at: brace + 1)
            }
        } else if let found { d.removeSubrange(found.removal(in: d)) }
        return (try? JSONSerialization.jsonObject(with: d) as? NSDictionary)?.isEqual(o) == true ? d : nil
    }

    private func pretty(_ o: [String: Any]) throws -> Data {
        return try JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys])
    }
}

/// Where a top-level entry sits in the text of a valid JSON object, so it can be edited without reformatting the rest.
struct JSONEntry {
    let key: Int, value: Range<Int>

    static func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D }

    /// `from` must be 0 or just after a top-level value.
    static func find(_ name: String, in d: Data, from: Int = 0) -> JSONEntry? {
        let b = [UInt8](d), quote = UInt8(ascii: "\""), want = Array("\"\(name)\"".utf8)
        func skipSpace(_ i: Int) -> Int { var i = i; while i < b.count, isSpace(b[i]) { i += 1 }; return i }
        func stringEnd(_ i: Int) -> Int {
            var i = i + 1
            while i < b.count, b[i] != quote { i += b[i] == UInt8(ascii: "\\") ? 2 : 1 }
            return min(i + 1, b.count)
        }
        var i = from, depth = from == 0 ? 0 : 1, key: Int?, start = 0
        while i < b.count {
            switch b[i] {
            case quote:
                let end = stringEnd(i)
                if key == nil, depth == 1, Array(b[i..<end]) == want {
                    let colon = skipSpace(end)
                    if colon < b.count, b[colon] == UInt8(ascii: ":") { key = i; start = skipSpace(colon + 1); i = start; continue }
                }
                i = end; continue
            case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"), UInt8(ascii: ","):
                if let key, depth == 1 { // the value ended here
                    var end = i; while isSpace(b[end - 1]) { end -= 1 }
                    return JSONEntry(key: key, value: start..<end)
                }
                if b[i] != UInt8(ascii: ",") { depth -= 1 }
            default: break
            }
            i += 1
        }
        return nil
    }

    /// The entry with the space before it and one comma.
    func removal(in d: Data) -> Range<Int> {
        let comma = UInt8(ascii: ",")
        var start = key, end = value.upperBound
        while start > 0, Self.isSpace(d[start - 1]) { start -= 1 }
        while end < d.count, Self.isSpace(d[end]) { end += 1 }
        if end < d.count, d[end] == comma { return start..<(end + 1) }
        if start > 0, d[start - 1] == comma { start -= 1 }
        return start..<value.upperBound
    }
}
