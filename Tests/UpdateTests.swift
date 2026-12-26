import Foundation

/// Runs async work to its end from the tests' ordinary code.
@MainActor private func finish<T>(_ work: @escaping @MainActor () async -> T) -> T {
    var result: T?
    Task { result = await work() }
    while result == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    return result!
}

private struct Result: Sendable { var problem: UpdateProblem? }
private func problem(_ r: Release, over app: URL, id: String) async -> Result {
    do { try await UpdateInstaller.install(r, over: app, id: id); return Result() } catch { return Result(problem: error) }
}

@MainActor func updateTests() {
    func expect(_ name: String, _ ok: Bool) { check(name, ok ? 1 : 0, 1) }
    let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("tokenotch-update-\(UUID().uuidString)")
    defer { chmod(dir.appendingPathComponent("locked").path, 0o755); try? fm.removeItem(at: dir) }
    try! fm.createDirectory(at: dir, withIntermediateDirectories: true)

    // Versions
    for (a, b, newer) in [("1.6.0", "1.5.1", true), ("1.10.0", "1.9.9", true), ("2.0", "1.99.99", true), ("1.6.0.1", "1.6.0", true), ("1.6", "1.6.0", false), ("1.5.1", "1.5.1", false), ("1.5.0", "1.5.1", false), ("0.9", "1.0", false)] {
        expect("version \(a) \(newer ? "is" : "isn't") newer than \(b)", (Release.compare(a, b) == .orderedDescending) == newer)
    }

    // GitHub's answer
    let sum = String(repeating: "ab", count: 32), good = Release.downloads + "v1.6.0/Tokenotch.zip"
    func answer(tag: String = "v1.6.0", draft: Bool = false, pre: Bool = false, name: String = "Tokenotch.zip", size: Int = 1000, digest: String? = nil, url: String? = nil) -> Data {
        try! JSONSerialization.data(withJSONObject: ["tag_name": tag, "draft": draft, "prerelease": pre, "body": "notes", "assets": [
            ["name": "Source.zip", "size": 5, "digest": "sha256:" + sum, "browser_download_url": Release.downloads + "x"],
            ["name": name, "size": size, "digest": digest ?? "sha256:" + sum, "browser_download_url": url ?? good]]])
    }
    let read = Release.parse(answer())
    expect("reads a release", read == Release(version: "1.6.0", zip: URL(string: good)!, sha256: sum, size: 1000) && read!.isNewer(than: "1.5.1"))
    let refused: [(String, Data)] = [
        ("a draft", answer(draft: true)), ("a prerelease", answer(pre: true)), ("no zip", answer(name: "Other.zip")), ("an empty zip", answer(size: 0)), ("a huge zip", answer(size: 900_000_000)),
        ("no checksum", answer(digest: "")), ("another kind of checksum", answer(digest: "md5:" + sum)), ("a short checksum", answer(digest: "sha256:abcd")),
        ("another site", answer(url: "https://example.com/Tokenotch.zip")), ("another project", answer(url: "https://github.com/someone/tokenotch/releases/download/v1.6.0/Tokenotch.zip")),
        ("an unprotected link", answer(url: good.replacingOccurrences(of: "https", with: "http"))), ("a way out of the folder", answer(url: Release.downloads + "../../../x/Tokenotch.zip")),
        ("a strange tag", answer(tag: "latest")), ("a tag with a path", answer(tag: "v1.6/../..")), ("a tag like an option", answer(tag: "-1.6.0")),
        ("GitHub's limit message", Data(#"{"message":"API rate limit exceeded"}"#.utf8)), ("a web page", Data("<html>".utf8)), ("nothing", Data())]
    // The file that comes with each release
    func file(_ version: String = "1.6.0", _ sha: String? = nil, _ size: Any = 1000) -> Data { try! JSONSerialization.data(withJSONObject: ["version": version, "sha256": sha ?? sum, "size": size]) }
    expect("reads latest.json the same way", Release.parse(file()) == read)
    for (what, data) in [("a path as version", file("../../x")), ("a version with a line break", file("1.6.0\n")), ("a short checksum", file("1.6.0", "ab")), ("a checksum with a line break", file("1.6.0", sum + "\n")), ("no size", file("1.6.0", nil, 0)), ("a size in words", file("1.6.0", nil, "big")), ("half a file", file().dropLast(5))] {
        expect("refuses latest.json with \(what)", Release.parse(data) == nil)
    }
    for (what, data) in refused { expect("refuses \(what)", Release.parse(data) == nil) }

    // A made-up app, packed like a real release
    let id = "test.tokenotch.update"
    @discardableResult func sh(_ s: String) -> Int32 { let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", s]; p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; try! p.run(); p.waitUntilExit(); return p.terminationStatus }
    func makeApp(_ at: URL, version: String, id: String = id, needs: String = "14.0", sign: Bool = true, after: String = "") {
        let bin = at.appendingPathComponent("Contents/MacOS")
        try! fm.createDirectory(at: bin, withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleExecutable": "Tokenotch", "CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": needs]
        try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: at.appendingPathComponent("Contents/Info.plist"))
        try! fm.copyItem(atPath: "/usr/bin/true", toPath: bin.appendingPathComponent("Tokenotch").path)
        if sign { expect("made app \(version) \(id) for the tests", sh("codesign --force -s - '\(at.path)'") == 0) }
        if !after.isEmpty { sh("cd '\(at.path)/Contents' && \(after)") }
    }
    var made = 0
    func pack(_ version: String, inside: String? = nil, id: String = id, needs: String = "14.0", sign: Bool = true, after: String = "", name: String = "Tokenotch.app") -> Release {
        made += 1
        let app = dir.appendingPathComponent("pack\(made)/\(name)"), zip = dir.appendingPathComponent("pack\(made).zip")
        makeApp(app, version: inside ?? version, id: id, needs: needs, sign: sign, after: after)
        sh("ditto -c -k --keepParent '\(app.path)' '\(zip.path)'")
        let data = try! Data(contentsOf: zip)
        return Release(version: version, zip: zip, sha256: UpdateInstaller.sha256(data), size: data.count)
    }
    let folder = dir.appendingPathComponent("Applications"), app = folder.appendingPathComponent("Tokenotch.app")
    makeApp(app, version: "1.0.0")
    func installed() -> String? { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }
    func install(_ r: Release, over: URL? = nil) -> UpdateProblem? {
        finish { await problem(r, over: over ?? app, id: id) }.problem
    }
    expect("knows a checksum", UpdateInstaller.sha256(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

    let fine = pack("1.1.0")
    let bad: [(String, Release, UpdateProblem)] = [
        ("a wrong checksum", Release(version: "1.1.0", zip: fine.zip, sha256: sum, size: fine.size), .damaged),
        ("a cut-off download", Release(version: "1.1.0", zip: fine.zip, sha256: fine.sha256, size: fine.size + 1), .damaged),
        ("a missing download", Release(version: "1.1.0", zip: dir.appendingPathComponent("none.zip"), sha256: sum, size: 10), .offline),
        ("a different app", pack("1.1.0", id: "com.example.other"), .damaged),
        ("another version than promised", pack("1.1.0", inside: "0.9.0"), .damaged),
        ("a changed program", pack("1.1.0", after: "printf x >> MacOS/Tokenotch"), .damaged),
        ("a changed Info.plist", pack("1.1.0", after: "sed -i '' 's/14.0/13.0/' Info.plist"), .damaged),
        ("an added file", pack("1.1.0", after: "mkdir Resources; echo x > Resources/extra"), .damaged),
        ("an unsigned app", pack("1.1.0", sign: false, after: "codesign --remove-signature MacOS/Tokenotch"), .damaged),
        ("another name", pack("1.1.0", name: "Other.app"), .damaged),
        ("a version for a newer macOS", pack("1.1.0", needs: "99.0"), .needsNewerMac)]
    for (what, r, problem) in bad { expect("stops at \(what), and keeps the app", install(r) == problem && installed() == "1.0.0") }
    let junk = dir.appendingPathComponent("junk.zip"); try! Data("not a zip".utf8).write(to: junk)
    expect("stops at something that isn't a zip", install(Release(version: "1.1.0", zip: junk, sha256: UpdateInstaller.sha256(Data("not a zip".utf8)), size: 9)) == .damaged && installed() == "1.0.0")

    let locked = dir.appendingPathComponent("locked"); makeApp(locked.appendingPathComponent("Tokenotch.app"), version: "1.0.0"); chmod(locked.path, 0o555)
    expect("says so when the folder is read-only", install(fine, over: locked.appendingPathComponent("Tokenotch.app")) == .folder)
    let moved = dir.appendingPathComponent("AppTranslocation/Tokenotch.app"); makeApp(moved, version: "1.0.0")
    expect("doesn't try in macOS's temporary copy", install(fine, over: moved) == .folder)

    expect("installs a good one", install(fine) == nil && installed() == "1.1.0" && sh("codesign --verify --strict '\(app.path)'") == 0)
    expect("and leaves nothing behind", (try? fm.contentsOfDirectory(atPath: folder.path)) == ["Tokenotch.app"])

    // From looking to restarting
    let had = UserDefaults.standard.string(forKey: "announcedVersion"); UserDefaults.standard.removeObject(forKey: "announcedVersion")
    defer { UserDefaults.standard.set(had, forKey: "announcedVersion"); UserDefaults.standard.removeObject(forKey: "checkUpdates") }
    let api = dir.appendingPathComponent("latest.json")
    func publish(_ r: Release) { try! answer(tag: "v" + r.version, size: r.size, digest: "sha256:" + r.sha256, url: r.zip.absoluteString).write(to: api) }
    let u = Updater(); var found: [String] = [], opened = 0, opens = true
    u.sources = [api]; u.downloads = dir.absoluteString; u.app = app; u.id = id; u.version = "1.1.0"
    u.onFound = { found.append($0.version) }; u.relaunch = { _ in opened += 1; return opens }; u.patience = .milliseconds(100)
    expect("no answer is not an update", finish { await u.check() } == .unknown && u.state == .none)
    publish(fine); expect("the same version is the newest", finish { await u.check() } == .newest && u.state == .none && found.isEmpty)
    let gone = dir.appendingPathComponent("gone.json"), broken = dir.appendingPathComponent("broken.json"); try! Data("{".utf8).write(to: broken)
    u.sources = [gone, broken, api]; expect("asks the next place when one doesn't answer", finish { await u.check() } == .newest); u.sources = [api]
    let next = pack("1.2.0"); publish(next)
    expect("finds a new one", finish { await u.check() } == .found("1.2.0") && u.state == .available(next) && found == ["1.2.0"])
    _ = finish { await u.check() }; expect("and announces it once", found == ["1.2.0"])
    try! fm.moveItem(at: next.zip, to: dir.appendingPathComponent("away.zip"))
    finish { await u.install() }; expect("a failed download can be tried again", u.state == .failed(next, UpdateProblem.offline.message) && installed() == "1.1.0" && opened == 0)
    try! fm.moveItem(at: dir.appendingPathComponent("away.zip"), to: next.zip)
    finish { async let a: Void = u.install(); async let b: Void = u.install(); _ = await (a, b) }
    expect("two clicks install once, then it restarts", installed() == "1.2.0" && opened == 1)
    let later = Updater(); later.sources = [api]; later.downloads = dir.absoluteString; later.app = app; later.id = id; later.version = "1.1.0"; later.relaunch = { _ in opens }; opens = false
    finish { _ = await later.check(); await later.install() }
    if case .failed(_, let why) = later.state { expect("says so if it can't restart", why.contains("open it again")) } else { expect("says so if it can't restart", false) }
    let quiet = Updater(); quiet.sources = [api]; quiet.downloads = dir.absoluteString; quiet.version = "1.1.0"
    UserDefaults.standard.set(false, forKey: "checkUpdates"); quiet.checkIfDue(); RunLoop.main.run(until: Date().addingTimeInterval(0.5)); expect("turned off, it doesn't look by itself", quiet.state == .none)
    UserDefaults.standard.set(true, forKey: "checkUpdates"); quiet.checkIfDue(); RunLoop.main.run(until: Date().addingTimeInterval(1)); expect("turned on, it does", quiet.state == .available(next))
}

/// The graph under "CPU": where its line is, reading by reading.
@MainActor func graphTests() {
    func expect(_ name: String, _ ok: Bool) { check(name, ok ? 1 : 0, 1) }
    var h = ActivityHistory(), jumps = 0.0, gaps = 0, w = 242.0
    expect("a new graph has nothing to draw", h.measured == 0 && GraphMotion(measured: 0).points == 0)
    h.push(ActivitySample(code: 50)); expect("one reading is already a line", GraphMotion(measured: h.measured).points == 2)
    for width in [100.0, 242, 500] { w = width
        for n in 1...80 {
            let m = GraphMotion(measured: min(n, 60)), next = GraphMotion(measured: min(n + 1, 60))
            for age in 0..<(m.points - 1) { jumps = max(jumps, abs(m.start(age: age, width: w) * m.scale + m.shift(width: w) - next.start(age: age + 1, width: w))) }
            if abs(m.start(age: 1, width: w) - w) > 1e-9 || abs(m.start(age: 0, width: w) * m.scale + m.shift(width: w) - w) > 1e-9 { gaps += 1 }
        } }
    expect("the line never jumps when a reading arrives", jumps < 1e-9)
    expect("its end is always at the ball", gaps == 0)
    let six = GraphMotion(measured: 8), full = GraphMotion(measured: 60)
    expect("it reaches the left edge within 8 seconds, and stays there", six.start(age: six.points - 1, width: 242) <= 0.001 && full.start(age: full.points - 1, width: 242) <= 0.001 && (8...60).allSatisfy { let m = GraphMotion(measured: $0); return m.start(age: m.points - 1, width: 242) <= 0.001 })
    for _ in 0..<100 { h.push(ActivitySample(code: 1)) }; expect("counts at most a minute", h.measured == 60 && h.code.count == 60)

    // While a menu is open, macOS runs the app in another mode, which AppKit registers in a real app
    CFRunLoopAddCommonMode(CFRunLoopGetMain(), CFRunLoopMode("NSEventTrackingRunLoopMode" as CFString))
    let a = ActivityMonitor(); var readings = 0; let sub = a.updates.sink { readings += 1 }
    a.isViewed = true; a.start(cpu: true); let t0 = Date(); var first = 0.0
    while Date().timeIntervalSince(t0) < 2.6 { RunLoop.main.run(mode: RunLoop.Mode("NSEventTrackingRunLoopMode"), before: Date().addingTimeInterval(0.05)); if readings == 1, first == 0 { first = Date().timeIntervalSince(t0) } }
    expect("the graph starts within half a second", first > 0 && first < 0.6)
    expect("and keeps going while a menu is open", readings >= 3 && a.history.measured == readings)
    a.start(cpu: false); a.start(cpu: true); expect("turned off and on, it starts fresh", a.history.measured == 0)
    a.stop(); let n = readings; RunLoop.main.run(until: Date().addingTimeInterval(1.3)); expect("stopped, it stops", readings == n); sub.cancel()
}
