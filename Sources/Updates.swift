import AppKit
import CommonCrypto
import Security

/// A published version of Tokenotch, as GitHub describes it.
struct Release: Equatable, Sendable {
    static let downloads = "https://github.com/ChathurangaBW/tokenotch/releases/download/"
    /// Where to look, in this order. The small file that comes with each release has no limit; GitHub's API answers only
    /// 60 times an hour for everyone on the same internet connection.
    static let latest = [URL(string: "https://github.com/ChathurangaBW/tokenotch/releases/latest/download/latest.json")!,
                         URL(string: "https://api.github.com/repos/ChathurangaBW/tokenotch/releases/latest")!]
    static let page = URL(string: "https://github.com/ChathurangaBW/tokenotch/releases/latest")!

    let version: String, zip: URL, sha256: String, size: Int

    /// Reads either answer. Nil unless it is complete and makes sense.
    static func parse(_ data: Data, from downloads: String = downloads) -> Release? {
        parseFile(data, from: downloads) ?? parseAPI(data, from: downloads)
    }

    /// `latest.json`, made by `build.sh --zip`. The link isn't in it: it always follows from the version.
    private static func parseFile(_ data: Data, from downloads: String) -> Release? {
        struct File: Decodable { var version: String; var sha256: String; var size: Int }
        guard let f = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        return make(version: f.version, zip: downloads + "v\(f.version)/Tokenotch.zip", sha256: f.sha256, size: f.size)
    }

    /// GitHub's API: only a finished release with a checksum, and a zip in this project's own downloads.
    private static func parseAPI(_ data: Data, from downloads: String) -> Release? {
        struct Answer: Decodable {
            struct Asset: Decodable { var name: String; var size: Int; var digest: String?; var browser_download_url: String }
            var tag_name: String; var draft: Bool?; var prerelease: Bool?; var assets: [Asset]
        }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), a.draft != true, a.prerelease != true,
              let file = a.assets.first(where: { $0.name == "Tokenotch.zip" }), file.browser_download_url.hasPrefix(downloads),
              let digest = file.digest, digest.hasPrefix("sha256:") else { return nil }
        return make(version: a.tag_name.hasPrefix("v") ? String(a.tag_name.dropFirst()) : a.tag_name, zip: file.browser_download_url,
                    sha256: String(digest.dropFirst(7)), size: file.size)
    }

    private static func make(version: String, zip: String, sha256: String, size: Int) -> Release? {
        guard version.range(of: #"^\d{1,4}(\.\d{1,4}){1,3}\z"#, options: .regularExpression) != nil, !zip.contains(".."), let zip = URL(string: zip),
              sha256.range(of: #"^[0-9a-fA-F]{64}\z"#, options: .regularExpression) != nil, (1...50_000_000).contains(size) else { return nil }
        return Release(version: version, zip: zip, sha256: sha256.lowercased(), size: size)
    }

    func isNewer(than other: String) -> Bool { Self.compare(version, other) == .orderedDescending }

    /// Number by number, so 1.10 is newer than 1.9, and 1.6 is the same as 1.6.0.
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}

/// Why an update didn't happen. The app that is running is left as it was.
enum UpdateProblem: Error, Equatable {
    case offline, damaged, needsNewerMac, folder
    var message: String {
        switch self {
        case .offline: "The download didn't work. Check your internet connection."
        case .damaged: "The download was damaged. Your version is unchanged."
        case .needsNewerMac: "It needs a newer version of macOS."
        case .folder: "Tokenotch can't replace itself in this folder."
        }
    }
}

/// Downloads a release, checks it, and puts it in place of the app. The old app is only touched when everything is right.
enum UpdateInstaller {
    /// macOS's own `curl`: loading its networking into the app would cost several MB for good.
    static func fetch(_ url: URL, to file: URL, limit: Int, seconds: Int = 20) async -> Bool {
        let web = url.scheme == "https"
        return await run("/usr/bin/curl", ["-fsSL", "--proto", web ? "=https" : "=file", "--proto-redir", "=https", "--max-time", "\(seconds)", "--max-filesize", "\(limit)",
                                           "-A", "Tokenotch", "-o", file.path, url.absoluteString]) == 0
    }

    static func install(_ release: Release, over app: URL, id: String) async throws(UpdateProblem) {
        let fm = FileManager.default, folder = app.deletingLastPathComponent()
        // macOS runs an app that was never moved to Applications from a read-only copy.
        guard !app.path.contains("/AppTranslocation/"), fm.isWritableFile(atPath: folder.path), fm.isWritableFile(atPath: app.path),
              let work = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw .folder }
        defer { try? fm.removeItem(at: work) }
        let zip = work.appendingPathComponent("Tokenotch.zip"), out = work.appendingPathComponent("new")
        guard await fetch(release.zip, to: zip, limit: release.size, seconds: 180) else { throw .offline }
        guard let data = try? Data(contentsOf: zip), data.count == release.size, sha256(data) == release.sha256 else { throw .damaged }
        guard await run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]) == 0 else { throw .damaged }
        let new = out.appendingPathComponent("Tokenotch.app")
        try check(new, version: release.version, id: id)
        do { _ = try fm.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly) } catch { throw .folder }
    }

    /// The new app must be Tokenotch, in the promised version, whole, and able to run on this Mac.
    static func check(_ app: URL, version: String, id: String) throws(UpdateProblem) {
        guard (try? FileManager.default.attributesOfItem(atPath: app.path))?[.type] as? FileAttributeType == .typeDirectory,
              let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == id, info["CFBundleShortVersionString"] as? String == version else { throw .damaged }
        let mac = ProcessInfo.processInfo.operatingSystemVersion
        if let needs = info["LSMinimumSystemVersion"] as? String,
           Release.compare(needs, "\(mac.majorVersion).\(mac.minorVersion).\(mac.patchVersion)") == .orderedDescending { throw .needsNewerMac }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), nil) == errSecSuccess
        else { throw .damaged }
    }

    static func sha256(_ data: Data) -> String {
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { _ = CC_SHA256($0.baseAddress, CC_LONG(data.count), &hash) }
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    private static func run(_ tool: String, _ arguments: [String]) async -> Int32 {
        await withCheckedContinuation { done in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments
            p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            p.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { p.terminationHandler = nil; done.resume(returning: -1) }
        }
    }
}

/// Looks for a new version when the app starts and twice a day, and installs it when asked to.
@MainActor final class Updater: ObservableObject {
    enum State: Equatable {
        case none, available(Release), installing(Release), failed(Release, String)
        var release: Release? {
            switch self { case .none: nil; case .available(let r), .installing(let r), .failed(let r, _): r }
        }
    }
    @Published private(set) var state = State.none
    static var isOn: Bool { UserDefaults.standard.object(forKey: "checkUpdates") == nil || UserDefaults.standard.bool(forKey: "checkUpdates") }

    // Only tests change these.
    var sources = Release.latest, downloads = Release.downloads
    var app = Bundle.main.bundleURL, id = Bundle.main.bundleIdentifier ?? "", version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    var relaunch: @MainActor (URL) async -> Bool = Updater.openNew
    var patience = Duration.seconds(15)
    /// Runs the first time a version is found.
    var onFound: (Release) -> Void = { _ in }

    private var timer: Timer?, last: Date?, checking = false

    func start() {
        guard timer == nil else { return }
        // Every hour it only looks at the clock, so a Mac that slept catches up soon after waking.
        let t = Timer(fire: Date().addingTimeInterval(20), interval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        t.tolerance = 60; RunLoop.main.add(t, forMode: .common); timer = t
    }

    func checkIfDue(now: Date = Date()) {
        guard Self.isOn, last.map({ now.timeIntervalSince($0) >= 12 * 3600 || now < $0 }) ?? true else { return }
        Task { await check() }
    }

    enum Answer: Equatable { case newest, found(String), unknown }
    @discardableResult
    func check() async -> Answer {
        if case .installing(let r) = state { return .found(r.version) }
        guard !checking else { return .unknown }
        checking = true; defer { checking = false }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("tokenotch-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        var answer: Release?
        for source in sources where answer == nil {
            guard await UpdateInstaller.fetch(source, to: file, limit: 1_000_000), let data = try? Data(contentsOf: file) else { continue }
            answer = Release.parse(data, from: downloads)
        }
        guard let release = answer else { return .unknown }
        last = Date()
        if case .installing(let r) = state { return .found(r.version) } // started meanwhile
        guard release.isNewer(than: version) else { state = .none; return .newest }
        if state.release != release { state = .available(release) }
        if UserDefaults.standard.string(forKey: "announcedVersion") != release.version {
            UserDefaults.standard.set(release.version, forKey: "announcedVersion")
            onFound(release)
        }
        return .found(release.version)
    }

    func install() async {
        guard let release = state.release else { return }
        if case .installing = state { return }
        state = .installing(release)
        do {
            try await UpdateInstaller.install(release, over: app, id: id)
            // The new copy asks this one to quit. If it doesn't come, say what to do.
            if await relaunch(app) { try? await Task.sleep(for: patience) }
            state = .failed(release, "It is in place, but didn't start. Quit Tokenotch and open it again.")
        } catch { state = .failed(release, error.message) }
    }

    /// Opens the new copy, which asks this one to quit.
    private static func openNew(_ app: URL) async -> Bool {
        let c = NSWorkspace.OpenConfiguration()
        c.createsNewApplicationInstance = true; c.activates = false; c.addsToRecentItems = false; c.arguments = ["--updated"]
        return (try? await NSWorkspace.shared.openApplication(at: app, configuration: c)) != nil
    }
}
