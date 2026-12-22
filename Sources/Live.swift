import Foundation

/// Usage that Claude Code received with its latest reply, passed on through its status line.
struct LiveSample: Codable, Equatable {
    struct Window: Codable, Equatable { var percent: Double; var resetsAt: Date? }
    var account: String
    var at: Date        // when these numbers were new
    var seen: Date?     // when they were last repeated
    var session: Window?
    var weekly: Window?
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
            try? JSONEncoder().encode(LiveSample(account: account, at: repeated ? last!.at : now, seen: now, session: five, weekly: seven)).write(to: file, options: .atomic)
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
        case unreadable, changed, temporaryPath, hooksDisabled, lostOriginal
        var message: String {
            switch self {
            case .unreadable: "Claude Code's settings file has an error"
            case .changed: "Settings just changed. Try again."
            case .temporaryPath: "Move Tokenotch to Applications first"
            case .hooksDisabled: "Hooks are disabled in Claude Code settings"
            case .lostOriginal: "Can't find your original status line, so it was left as it is."
            }
        }
    }
    var settings = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    var support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tokenotch")
    var binary = Bundle.main.executablePath ?? ""
    private var saved: URL { support.appendingPathComponent("previous-statusline.json") }

    private static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private static let passthrough = "\"$i\" | sh -c "
    /// The original command inside a wrapper made by `command(wrapping:)`, or nil if it can't be read back.
    static func unwrap(_ wrapper: String) -> String? {
        guard let r = wrapper.range(of: passthrough) else { return nil }
        let q = wrapper[r.upperBound...]
        guard q.count >= 2, q.first == "'", q.last == "'" else { return nil }
        return String(q.dropFirst().dropLast()).replacingOccurrences(of: "'\\''", with: "'")
    }

    /// The status line command to install. Any existing status line keeps running and keeps its output;
    /// if Tokenotch is deleted, the command does nothing extra.
    func command(wrapping old: String?) -> String {
        let b = Self.quote(binary)
        guard let old else { return "[ -x \(b) ] && \(b) --statusline || true" }
        return "i=$(cat); [ -x \(b) ] && printf %s \"$i\" | \(b) --statusline >/dev/null; printf %s \(Self.passthrough)\(Self.quote(old))"
    }

    private func read() throws -> (Data, [String: Any]) {
        guard FileManager.default.fileExists(atPath: settings.path) else { return (Data("{}".utf8), [:]) }
        guard let d = try? Data(contentsOf: settings), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw Problem.unreadable }
        return (d, o)
    }
    private func current(_ o: [String: Any]) -> String? { (o["statusLine"] as? [String: Any])?["command"] as? String }
    private func ours(_ c: String?) -> Bool { c?.contains("--statusline") == true && c?.contains("Tokenotch") == true }

    /// Whether the settings file currently runs our status line. Reads the file on every call.
    var isOn: Bool { (try? read()).map { ours(current($0.1)) } ?? false }

    /// Installs our status line, wrapping any existing one, and keeps a backup of the file so it can be put back.
    /// Also re-points an existing entry at this copy of the app.
    func turnOn() throws {
        // macOS runs a just-downloaded app from a path that disappears later.
        guard !binary.contains("/AppTranslocation/") else { throw Problem.temporaryPath }
        var (data, o) = try read()
        guard o["disableAllHooks"] as? Bool != true else { throw Problem.hooksDisabled } // also turns status lines off
        let fm = FileManager.default
        try fm.createDirectory(at: support, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // A status line that isn't an object is invalid; leave the file for the user to fix rather than lose it.
        if let v = o["statusLine"], !(v is [String: Any]), !(v is NSNull) { throw Problem.unreadable }
        var old = o["statusLine"] as? [String: Any]
        if ours(current(o)) {
            // The saved copy can be gone (for example after clearing Application Support), but the
            // original command is still inside our wrapper.
            old = try originalLine(o)
            // Keep the recovered copy so turning Live sync off can put it back.
            if let old, savedLine() == nil { try JSONSerialization.data(withJSONObject: old).write(to: saved, options: .atomic) }
        } else {
            // Keep the exact original so it can be put back.
            let backup = support.appendingPathComponent("settings-backup.json")
            try data.write(to: backup, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path) // settings can hold secrets
            try? fm.removeItem(at: saved)
            if let old { try JSONSerialization.data(withJSONObject: old).write(to: saved, options: .atomic) }
        }
        var line = old ?? ["type": "command"]
        line["command"] = command(wrapping: old?["command"] as? String)
        o["statusLine"] = line
        try write(o, original: data)
    }

    /// Puts back the status line that was there before, or the whole backed-up file if nothing else has changed since.
    func turnOff() throws {
        var (data, o) = try read()
        guard ours(current(o)) else { return }
        let original = try originalLine(o) // refuses, rather than deleting their status line, if it can't be found
        o["statusLine"] = original
        // If nothing else changed since Live sync was turned on, put back the exact original file.
        let backup = try? Data(contentsOf: support.appendingPathComponent("settings-backup.json"))
        let exact = backup.flatMap { b in (try? JSONSerialization.jsonObject(with: b) as? NSDictionary)?.isEqual(o as NSDictionary) == true ? b : nil }
        try write(o, original: data, replacement: exact)
        try? FileManager.default.removeItem(at: saved)
    }

    /// Points the status line at this copy of the app, which may have moved since Live sync was turned on.
    func repair() { if isOn, let c = (try? read()).flatMap({ current($0.1) }), !binary.contains("/AppTranslocation/"), !c.contains(Self.quote(binary)) { try? turnOn() } }

    /// The status line that was in place before ours: the saved copy, else read back from our wrapper.
    /// Nil means there was none; throws if there was one that can't be found.
    private func originalLine(_ o: [String: Any]) throws -> [String: Any]? {
        if let line = savedLine() { return line }
        guard let c = current(o), c.contains(Self.passthrough) else { return nil }
        guard let original = Self.unwrap(c) else { throw Problem.lostOriginal }
        return (o["statusLine"] as? [String: Any] ?? [:]).merging(["command": original]) { _, new in new }
    }

    private func savedLine() -> [String: Any]? {
        (try? Data(contentsOf: saved)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private func write(_ o: [String: Any], original: Data, replacement: Data? = nil) throws {
        // Someone's settings may be a link into a dotfiles folder; write to the real file.
        let target = settings.resolvingSymlinksInPath()
        let out = try replacement ?? edited(o, original)
        if FileManager.default.fileExists(atPath: target.path), try Data(contentsOf: target) != original { throw Problem.changed }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let mode = try? FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions]
        try out.write(to: target, options: .atomic)
        if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path) }
    }

    /// Adds, replaces or removes only the `statusLine` member where possible, leaving the rest of the file exactly as it was.
    private func edited(_ o: [String: Any], _ original: Data) throws -> Data {
        var bytes = Array(original)
        func same(_ b: [UInt8]) -> Bool {
            (try? JSONSerialization.jsonObject(with: Data(b)) as? NSDictionary)?.isEqual(o as NSDictionary) == true
        }
        let member = JSONSpan.member("statusLine", in: bytes)
        // Claude Code keeps the last of two repeated keys and an escaped key is invisible to the scanner;
        // in either case splicing would edit the wrong copy, so rewrite the file instead.
        let hadKey = (try? JSONSerialization.jsonObject(with: original) as? [String: Any])?["statusLine"] != nil
        if let member, JSONSpan.member("statusLine", in: bytes, after: member.valueEnd) != nil { return try pretty(o) }
        if member == nil, hadKey { return try pretty(o) }
        if let line = o["statusLine"] {
            let json = Array(try JSONSerialization.data(withJSONObject: line, options: [.withoutEscapingSlashes, .sortedKeys]))
            if let member {
                bytes.replaceSubrange(member.valueStart..<member.valueEnd, with: json)
            } else if let brace = bytes.firstIndex(of: UInt8(ascii: "{")) {
                let after = bytes[(brace + 1)...].first(where: { !JSONSpan.isSpace($0) })
                let tail = after == UInt8(ascii: "}") ? "\n" : ","
                bytes.insert(contentsOf: Array(("\n  \"statusLine\": ").utf8) + json + Array(tail.utf8), at: brace + 1)
            }
        } else if let member {
            bytes.removeSubrange(JSONSpan.removal(of: member, in: bytes))
        }
        return same(bytes) ? Data(bytes) : try pretty(o)
    }

    private func pretty(_ o: [String: Any]) throws -> Data {
        return try JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys])
    }
}

/// Finds a top-level member of a JSON object in its raw bytes, so it can be edited without reformatting the file.
enum JSONSpan {
    struct Member { var start: Int, valueStart: Int, valueEnd: Int }

    static func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D }

    /// Index just after the string that starts at `i`.
    private static func stringEnd(_ b: [UInt8], _ i: Int) -> Int {
        var j = i + 1
        while j < b.count {
            if b[j] == UInt8(ascii: "\\") { j += 2; continue }
            if b[j] == UInt8(ascii: "\"") { return j + 1 }
            j += 1
        }
        return b.count
    }

    /// Index just after the value that starts at `i`.
    private static func valueEnd(_ b: [UInt8], _ i: Int) -> Int {
        guard i < b.count else { return b.count }
        if b[i] == UInt8(ascii: "\"") { return stringEnd(b, i) }
        var depth = 0, j = i
        while j < b.count {
            let c = b[j]
            if c == UInt8(ascii: "\"") { j = stringEnd(b, j); continue }
            if c == UInt8(ascii: "{") || c == UInt8(ascii: "[") { depth += 1 }
            else if c == UInt8(ascii: "}") || c == UInt8(ascii: "]") {
                if depth == 0 { return j }
                depth -= 1
                if depth == 0 { return j + 1 }
            } else if depth == 0 && (c == UInt8(ascii: ",") || isSpace(c)) { return j }
            j += 1
        }
        return b.count
    }

    /// The member called `key` directly inside the outermost object, or nil.
    /// With `after`, only looks past that index, which must lie inside the outermost object.
    static func member(_ key: String, in b: [UInt8], after: Int = 0) -> Member? {
        let want = Array(key.utf8)
        var depth = after == 0 ? 0 : 1, i = after
        while i < b.count {
            let c = b[i]
            if c == UInt8(ascii: "\"") {
                let end = stringEnd(b, i)
                if depth == 1, end - i - 2 == want.count, Array(b[(i + 1)..<(end - 1)]) == want {
                    var k = end
                    while k < b.count, isSpace(b[k]) { k += 1 }
                    if k < b.count, b[k] == UInt8(ascii: ":") {
                        var v = k + 1
                        while v < b.count, isSpace(b[v]) { v += 1 }
                        return Member(start: i, valueStart: v, valueEnd: valueEnd(b, v))
                    }
                }
                i = end; continue
            }
            if c == UInt8(ascii: "{") || c == UInt8(ascii: "[") { depth += 1 }
            else if c == UInt8(ascii: "}") || c == UInt8(ascii: "]") { depth -= 1 }
            i += 1
        }
        return nil
    }

    /// The bytes to delete to drop a member, with its line and one separating comma, so the rest stays valid.
    static func removal(of m: Member, in b: [UInt8]) -> Range<Int> {
        var start = m.start
        while start > 0, b[start - 1] == 0x20 || b[start - 1] == 0x09 { start -= 1 }
        if start > 0, b[start - 1] == 0x0A { start -= 1; if start > 0, b[start - 1] == 0x0D { start -= 1 } }
        let end = m.valueEnd
        var k = end
        while k < b.count, b[k] == 0x20 || b[k] == 0x09 { k += 1 }
        if k < b.count, b[k] == UInt8(ascii: ",") { return start..<(k + 1) }
        // Last member: the comma before it goes instead.
        var p = m.start - 1
        while p >= 0, isSpace(b[p]) { p -= 1 }
        if p >= 0, b[p] == UInt8(ascii: ",") { return p..<end }
        return start..<end
    }
}
