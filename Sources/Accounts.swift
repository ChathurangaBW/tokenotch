import AppKit
import Combine
import Darwin

/// The accounts shown in the app. The first is Claude Code's own login; each added one
/// has its own Claude Code config folder, so signing in never disturbs the others.
@MainActor final class AccountManager: ObservableObject {
    /// A sign-in in progress: the link Claude Code printed, the account it is for, and whether that account is new.
    struct SignIn { var url: URL?; var target: UsageStore; var isNew: Bool }

    @Published private(set) var stores: [UsageStore] = []
    @Published private(set) var selected: UsageStore
    @Published private(set) var signIn: SignIn?
    @Published private(set) var notice: String?
    @Published private(set) var cliMissing = false

    /// Called when an account gets close to a limit.
    var onAlert: (LimitAlert) -> Void = { _ in }
    private var alerted: AlertLog

    private let defaults: UserDefaults
    private let root: URL
    private var links: [String: AnyCancellable] = [:]
    private var timers: [Timer] = []
    private var watcher: DispatchSourceFileSystemObject?
    private var liveChanged: Date?
    private var samples: [LiveSample] = []
    private let liveSetup = LiveSetup()
    @Published private(set) var liveOn = false
    private var process: Process?
    private var lastLocate = Date.distantPast
    private var input: Pipe?

    nonisolated static let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Tokenotch/accounts")

    init(defaults: UserDefaults = .standard, root: URL = AccountManager.supportDir, primaryConfig: URL? = nil) {
        self.defaults = defaults
        self.root = root
        alerted = defaults.data(forKey: "alerted").flatMap { try? JSONDecoder().decode(AlertLog.self, from: $0) } ?? AlertLog()
        let primary = UsageStore(id: "default", dir: nil, defaults: defaults, config: primaryConfig)
        selected = primary
        add(primary)
        for id in defaults.stringArray(forKey: "accounts") ?? [] where UUID(uuidString: id) != nil {
            let dir = root.appendingPathComponent(id)
            if FileManager.default.fileExists(atPath: dir.path) { add(UsageStore(id: id, dir: dir, defaults: defaults)) }
        }
        if let id = defaults.string(forKey: "selected"), let s = stores.first(where: { $0.id == id }) { selected = s }
    }

    /// Starts the timers, the live-sample watcher and the first sync. Called once at launch.
    func start() {
        liveSetup.repair(); checkLive()
        stores.forEach { $0.tick() }
        ClaudeCLI.locate { self.cliMissing = ClaudeCLI.path == nil; self.removeLeftovers(); self.stores.forEach { $0.refresh(.opened) } }
        // Cheap modification check: shows Claude Code's own updates within 2 seconds.
        timers.append(.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stores.forEach { $0.tick() }; self?.readLive(); self?.checkAlerts() } })
        watchLive()
        // The account on show is checked every 5 minutes, also while Live sync feeds it, and the others every 15.
        timers.append(.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if ClaudeCLI.path == nil { self.locateAgain() }
                for s in self.stores { s.refresh(.scheduled(every: s === self.selected ? 300 : 900)) }
            } })
        timers.forEach { $0.tolerance = $0.timeInterval / 5 } // lets macOS group wake-ups to save battery
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stores.forEach { $0.refresh(.opened) } } }
    }

    /// Reacts the moment Claude Code's status line leaves a new sample.
    private func watchLive() {
        try? FileManager.default.createDirectory(at: LiveFeed.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(LiveFeed.folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let w = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        w.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.readLive() } }
        w.setCancelHandler { Darwin.close(fd) }
        w.resume()
        watcher = w
    }

    private func readLive() {
        // The folder's date changes with every new sample, so this is cheap when nothing happened.
        let changed = (try? FileManager.default.attributesOfItem(atPath: LiveFeed.folder.path))?[.modificationDate] as? Date
        if changed != liveChanged { liveChanged = changed; samples = LiveFeed.read() }
        // Offered every time, so an account that was just added or switched to gets them too.
        stores.forEach { $0.apply(samples) }
    }

    /// Announces every account's session and weekly limit once at each of Claude's own warning levels.
    func checkAlerts(now: Date = Date()) {
        let before = alerted
        for s in stores where !s.signedOut && !s.expired {
            let who = s.identity.isEmpty ? s.id : s.identity
            for (name, limit) in [("Session", s.session), ("Weekly", s.weekly)] {
                guard let level = alerted.due("\(who) \(name)", limit, warning: s.warning, critical: s.critical, now: now), let limit, let reset = limit.resetsAt else { continue }
                let pace = name == "Session" ? s.pace.text(now: now) : nil
                onAlert(LimitAlert(id: "\(who) \(name)", title: "\(name) limit: \(Int(limit.percent.rounded()))% used",
                                   body: "Resets in \(span(reset.timeIntervalSince(now)))." + (pace.map { " \($0)." } ?? ""),
                                   account: stores.count > 1 ? s.account.email : nil, critical: level == 2, until: reset))
            }
        }
        if alerted != before { defaults.set(try? JSONEncoder().encode(alerted), forKey: "alerted") }
    }

    /// Turns Live sync on or off from the gear menu, and explains in the panel if Claude Code's settings can't be changed.
    func setLive(_ on: Bool) {
        do { if on { try liveSetup.turnOn() } else { try liveSetup.turnOff() } }
        catch { show((error as? LiveSetup.Problem)?.message ?? "Couldn't change Claude Code's settings file") }
        liveOn = liveSetup.isOn
        if on && liveOn { show("On. Updates after Claude Code's next reply.") }
    }
    func checkLive() { liveOn = liveSetup.isOn }

    private func locateAgain() {
        guard Date().timeIntervalSince(lastLocate) > 300 else { return }
        lastLocate = Date()
        ClaudeCLI.locate { self.cliMissing = ClaudeCLI.path == nil }
    }

    /// For the sync button and opening the panel: also notices a Claude Code installed since launch.
    func refresh(_ reason: UsageStore.Reason) {
        guard ClaudeCLI.path != nil else {
            // Looking runs the user's login shell, so opening the panel repeatedly must not start a search each time.
            if case .manual = reason {} else if !ClaudeCLI.usualPlaces.contains(where: FileManager.default.isExecutableFile) { guard Date().timeIntervalSince(lastLocate) > 300 else { return } }
            lastLocate = Date()
            return ClaudeCLI.locate { self.cliMissing = ClaudeCLI.path == nil; self.selected.refresh(reason) }
        }
        if case .manual = reason, !selected.signedOut, !selected.refreshing, !selected.mayRefresh(.manual) {
            let fresh = selected.fetchedAt.map { Date().timeIntervalSince($0) < 60 } ?? false
            return show(fresh ? "Already up to date" : "Just checked. Try again in a minute.")
        }
        selected.refresh(reason)
    }

    func select(_ s: UsageStore) {
        selected = s
        defaults.set(s.id, forKey: "selected")
        s.refresh(.opened)
    }

    // MARK: Signing in

    /// Opens Claude's sign-in page. Pass a store to sign that account in again, or nil to add one.
    func beginSignIn(_ existing: UsageStore? = nil, sso: Bool = false) {
        guard signIn == nil, ClaudeCLI.path != nil else { return }
        notice = nil
        let id = UUID().uuidString
        let store = existing ?? UsageStore(id: id, dir: root.appendingPathComponent(id), defaults: defaults)
        if existing == nil {
            do { try FileManager.default.createDirectory(at: store.dir!, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
            catch { return show("Couldn't create a folder for the account") }
        }
        let pipe = Pipe()
        var text = ""
        input = pipe
        signIn = SignIn(url: nil, target: store, isNew: existing == nil)
        process = ClaudeCLI.run(["auth", "login", "--claudeai"] + (sso ? ["--sso"] : []), configDir: store.dir, input: pipe, timeout: 600,
            output: { [weak self] chunk in
                text += chunk
                guard let self, self.signIn?.target === store, self.signIn?.url == nil,
                      let r = text.range(of: #"https://\S+(?=\s)"#, options: .regularExpression) else { return }
                self.signIn?.url = URL(string: String(text[r]))
            },
            done: { [weak self] status in self?.finish(store, status) })
        if process == nil { finish(store, -1) }
    }

    /// Hands Claude Code the code its web page shows when the browser can't connect back.
    func submit(code: String) {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard signIn != nil, let input else { return }
        guard (6...1000).contains(code.count), !code.contains(where: \.isWhitespace), !code.hasPrefix("http") else {
            return show("The clipboard doesn't contain a sign-in code") }
        try? input.fileHandleForWriting.write(contentsOf: Data((code + "\n").utf8))
    }

    func cancelSignIn() {
        guard let s = signIn else { return }
        signIn = nil
        process?.terminate(); process = nil; input = nil
        if s.isNew { discard(s.target) }
    }

    private func finish(_ store: UsageStore, _ status: Int32) {
        guard let s = signIn, s.target === store else { return } // cancelled
        signIn = nil; process = nil; input = nil
        store.load()
        guard status == 0, !store.signedOut else {
            if s.isNew { discard(store) }
            return show("Sign-in didn't finish. Please try again.")
        }
        // Claude Code's own login may legitimately match an added account, so only added ones are checked.
        if store.dir != nil, let same = stores.first(where: { $0 !== store && !$0.signedOut && $0.identity == store.identity }) {
            if s.isNew { discard(store); select(same) } else { store.signedInAgain(); select(store) }
            return show(s.isNew ? "That account is already added" : "This is the same account as \(same.account.email). Remove one of them.")
        }
        if s.isNew {
            add(store)
            save()
        }
        store.signedInAgain()
        select(store)
        // The browser may have been signed in to a different account than the one being renewed.
        if stores.contains(where: { $0 !== store && !$0.signedOut && $0.identity == store.identity }) { show("Same account as another one in your list") }
    }

    // MARK: Removing

    /// Signs an added account out and deletes its folder. Claude Code's own login is never removed.
    func remove(_ store: UsageStore) {
        guard store.dir != nil, signIn?.target !== store else { return }
        stores.removeAll { $0 === store }
        links[store.id] = nil
        defaults.removeObject(forKey: store.monthKey)
        save()
        if selected === store { select(stores[0]) }
        discard(store)
    }

    private func discard(_ store: UsageStore) {
        store.retired = true
        // Compared as paths: the URL of a folder that didn't exist yet at launch has no slash at the end, so equal folders could differ.
        guard let dir = store.dir, dir.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path else { return }
        let delete: @MainActor (Int32) -> Void = { _ in try? FileManager.default.removeItem(at: dir) }
        // Sign out first, so no login is left behind in the keychain.
        if ClaudeCLI.run(["auth", "logout"], configDir: dir, done: delete) == nil { delete(0) }
    }

    /// Clears folders from sign-ins that were interrupted by quitting.
    func removeLeftovers() {
        guard ClaudeCLI.path != nil else { return }
        let known = Set(stores.map(\.id) + [signIn?.target.id].compactMap { $0 })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] where UUID(uuidString: name) != nil && !known.contains(name) {
            discard(UsageStore(id: name, dir: root.appendingPathComponent(name), defaults: defaults))
        }
    }

    private func add(_ s: UsageStore) {
        stores.append(s)
        links[s.id] = s.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }
    private func save() { defaults.set(stores.filter { $0.dir != nil }.map(\.id), forKey: "accounts") }

    /// Shows a short notice in the panel; it clears itself after six seconds unless replaced.
    func show(_ text: String) {
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in if self?.notice == text { self?.notice = nil } }
    }
}
