import Foundation

/// Runs the official Claude Code CLI. It handles all sign-in and credentials;
/// this app never sees a password or token.
@MainActor enum ClaudeCLI {
    static var path: String?
    private(set) static var searched = false

    private static var waiting: [@MainActor () -> Void] = []

    nonisolated static var usualPlaces: [String] {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin",
                "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/.npm-global/bin"].map { $0 + "/claude" }
    }

    static func locate(in known: [String] = usualPlaces, timeout: Double = 10, _ done: @escaping @MainActor () -> Void) {
        if path == nil { path = known.first(where: FileManager.default.isExecutableFile) }
        if path != nil { searched = true; return done() }
        waiting.append(done)
        guard waiting.count == 1 else { return } // a search is already running
        // Version managers such as nvm add their folder in the shell profile, so ask the login shell.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        p.arguments = ["-lic", "echo \"@@$(command -v claude)@@\""]
        p.standardInput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        var text = ""
        let finish: @MainActor (Int32) -> Void = { _ in
            let parts = text.components(separatedBy: "@@")
            if parts.count >= 3, FileManager.default.isExecutableFile(atPath: parts[1]) { path = parts[1] }
            searched = true
            let all = waiting; waiting = []; all.forEach { $0() }
        }
        if !launch(p, timeout: timeout, output: { text += $0 }, done: finish) { finish(-1) }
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
        return launch(p, timeout: timeout, output: output, done: done) ? p : nil
    }

    /// Calls `done` once the process has ended and all its output has arrived.
    private static func launch(_ p: Process, timeout: Double, output: (@MainActor (String) -> Void)?, done: @escaping @MainActor (Int32) -> Void) -> Bool {
        let pipe = output == nil ? nil : Pipe(), ending = Ending(outputEnded: pipe == nil, done: done)
        p.standardOutput = pipe ?? FileHandle.nullDevice
        pipe?.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if d.isEmpty { ending.outputEnded = true; ending.check() } else { output?(String(decoding: d, as: UTF8.self)) }
            } }
        }
        p.terminationHandler = { proc in
            let status = proc.terminationStatus
            DispatchQueue.main.async { MainActor.assumeIsolated { ending.status = status; ending.check() } }
            // Something it started, such as a browser, can keep the output open; don't wait for that.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { ending.outputEnded = true; ending.check() } }
        }
        do { try p.run() } catch { pipe?.fileHandleForReading.readabilityHandler = nil; return false }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        // Interactive shells ignore the polite request.
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout + 2) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        return true
    }

    @MainActor private final class Ending {
        var outputEnded: Bool, status: Int32?
        private var done: (@MainActor (Int32) -> Void)?
        init(outputEnded: Bool, done: @escaping @MainActor (Int32) -> Void) { self.outputEnded = outputEnded; self.done = done }
        func check() {
            guard outputEnded, let status, let done else { return }
            self.done = nil
            done(status)
        }
    }
}
