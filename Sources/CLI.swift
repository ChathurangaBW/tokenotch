import Foundation

/// Runs the official Claude Code CLI. It handles all sign-in and credentials;
/// this app never sees a password or token.
@MainActor enum ClaudeCLI {
    static var path: String?
    private static var locating = false
    private static var waiting: [@MainActor () -> Void] = []

    /// Finds the `claude` executable in the usual install folders, then through the login shell,
    /// and calls `done` on the main actor with ``path`` set, or still nil if it isn't installed.
    /// Only one search runs at a time; callers that arrive meanwhile share its result.
    static func locate(_ done: @escaping @MainActor () -> Void) {
        waiting.append(done)
        guard !locating else { return }
        locating = true
        search {
            locating = false
            let callbacks = waiting; waiting = []
            for c in callbacks { c() }
        }
    }

    private static func search(_ done: @escaping @MainActor () -> Void) {
        let home = NSHomeDirectory()
        let known = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin",
                     "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/.npm-global/bin"].map { $0 + "/claude" }
        if path == nil { path = known.first(where: FileManager.default.isExecutableFile) }
        if path != nil { return done() }
        // Version managers such as nvm add their folder in the shell profile, so ask the login shell.
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        p.arguments = ["-lic", "echo \"@@$(command -v claude)@@\""]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        let box = LocateBox()
        let finish: @Sendable () -> Void = {
            guard let data = box.take() else { return }
            let parts = String(decoding: data, as: UTF8.self).components(separatedBy: "@@")
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if parts.count >= 3, FileManager.default.isExecutableFile(atPath: parts[1]) { path = parts[1] }
                done()
            } }
        }
        // Read as it arrives: a chatty profile fills the pipe and would otherwise stall the shell.
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; finish() } else { box.append(d) }
        }
        // A background job started by the profile can keep the pipe open after the shell has gone.
        p.terminationHandler = { _ in
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { out.fileHandleForReading.readabilityHandler = nil; finish() }
        }
        do { try p.run() } catch { out.fileHandleForReading.readabilityHandler = nil; return done() }
        // An interactive shell ignores SIGTERM, so a hung profile needs SIGKILL.
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
    }

    /// `configDir` selects the account: Claude Code keeps a separate login per config folder.
    @discardableResult
    static func run(_ args: [String], configDir: URL?, input: Pipe? = nil, timeout: Double = 30,
                    output: (@MainActor (String) -> Void)? = nil,
                    done: @escaping @MainActor (Int32) -> Void) -> Process? {
        // Forget a path that has gone, for example after a Node version change, so it is looked up again.
        if let old = path, !FileManager.default.isExecutableFile(atPath: old) { self.path = nil }
        guard let path else { return nil }
        signal(SIGPIPE, SIG_IGN) // writing to a sign-in that just ended must not kill the app
        let home = NSHomeDirectory(), p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let bin = (path as NSString).deletingLastPathComponent
        var env = ["HOME": home, "USER": NSUserName(), "TMPDIR": NSTemporaryDirectory(),
                   "PATH": "\(bin):\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
        if let configDir { env["CLAUDE_CONFIG_DIR"] = configDir.path }
        p.environment = env
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("Tokenotch")
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        p.currentDirectoryURL = work
        p.standardInput = input ?? FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let pipe = output == nil ? nil : Pipe()
        p.standardOutput = pipe ?? FileHandle.nullDevice
        // `done` runs once the process has exited and its output has all arrived.
        let gate = Gate(waitingForOutput: pipe != nil)
        let finish: @MainActor () -> Void = { if let s = gate.ready() { done(s) } }
        pipe?.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty {
                h.readabilityHandler = nil
                DispatchQueue.main.async { MainActor.assumeIsolated { gate.eof = true; finish() } }
                return
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { output?(String(decoding: d, as: UTF8.self)) } }
        }
        p.terminationHandler = { proc in
            let status = proc.terminationStatus
            DispatchQueue.main.async { MainActor.assumeIsolated { gate.status = status; finish() } }
            // A child that kept the pipe open must not hold things up for ever.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { pipe?.fileHandleForReading.readabilityHandler = nil; gate.eof = true; finish() } }
        }
        do { try p.run() } catch { pipe?.fileHandleForReading.readabilityHandler = nil; return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        return p
    }
}

/// Lets a command report back only after it has both exited and delivered all its output.
@MainActor private final class Gate {
    var status: Int32?
    var eof: Bool
    private var fired = false
    init(waitingForOutput: Bool) { eof = !waitingForOutput }
    func ready() -> Int32? {
        guard !fired, eof, let status else { return nil }
        fired = true
        return status
    }
}

/// Collects the login shell's output from a background queue and hands it over once.
private final class LocateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data(), taken = false
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    func take() -> Data? { lock.lock(); defer { lock.unlock() }; if taken { return nil }; taken = true; return data }
}
