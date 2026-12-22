import AppKit

/// Version, author and repository details shown in the About box and the settings menu.
enum AppInfo {
    static let repo = URL(string: "https://github.com/ChathurangaBW/tokenotch")!
    static let author = "ChathurangaBW"
    static let authorPage = URL(string: "https://github.com/ChathurangaBW")!

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }
    /// For example "Version 1.3.1 (build 6)".
    static var versionLine: String { "Version \(version) (build \(build))" }

    /// Opens the standard macOS About window with the author and repository as links.
    @MainActor static func showAbout() {
        let body = NSMutableParagraphStyle(); body.alignment = .center
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .paragraphStyle: body,
                                                     .foregroundColor: NSColor.labelColor]
        let credits = NSMutableAttributedString(string: "Your Claude usage in the Mac menu bar.\nCreated by ", attributes: base)
        credits.append(NSAttributedString(string: author, attributes: base.merging([.link: authorPage]) { $1 }))
        credits.append(NSAttributedString(string: "\n", attributes: base))
        credits.append(NSAttributedString(string: "github.com/ChathurangaBW/tokenotch", attributes: base.merging([.link: repo]) { $1 }))
        credits.append(NSAttributedString(string: "\nUnofficial. Not affiliated with or endorsed by Anthropic.", attributes: base))
        NSApp.activate(ignoringOtherApps: true)
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .applicationName: "Tokenotch"])
        // The dropdown floats above ordinary windows, so lift About over it.
        for w in NSApp.windows where !before.contains(ObjectIdentifier(w)) { w.level = .init(NSWindow.Level.mainMenu.rawValue + 4) }
    }
}
