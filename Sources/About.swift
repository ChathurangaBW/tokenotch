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
    /// Callers close the dropdown first, because it floats above ordinary windows.
    @MainActor static func showAbout() {
        let body = NSMutableParagraphStyle(); body.alignment = .center
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .paragraphStyle: body,
                                                     .foregroundColor: NSColor.labelColor]
        let credits = NSMutableAttributedString(string: "Your Claude usage in the Mac menu bar.\nCreated by ", attributes: base)
        credits.append(NSAttributedString(string: author, attributes: base.merging([.link: authorPage]) { $1 }))
        credits.append(NSAttributedString(string: "\n", attributes: base))
        credits.append(NSAttributedString(string: "github.com/ChathurangaBW/tokenotch", attributes: base.merging([.link: repo]) { $1 }))
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .applicationName: "Tokenotch"])
        // The standard window only takes a still picture, so the moving icon is laid over it. Without a place for it, the still one stays.
        guard let panel = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }), let place = panel.contentView.flatMap(picture) else { return }
        // Choosing About again while it is open puts the still picture back.
        place.image = NSImage(size: place.image?.size ?? place.bounds.size)
        place.subviews.filter { $0 is MovingIcon }.forEach { $0.removeFromSuperview() }
        let icon = MovingIcon(frame: place.bounds)
        icon.autoresizingMask = [.width, .height]
        place.addSubview(icon)
    }

    @MainActor private static func picture(in view: NSView) -> NSImageView? {
        (view as? NSImageView) ?? view.subviews.lazy.compactMap(picture).first
    }
}

/// The app icon with its two bars emptying and filling up again, like the logo in the README (`Resources/make-logo.swift`).
/// The bars are layers that Core Animation moves, outside the app.
final class MovingIcon: NSView {
    private let tile = CAGradientLayer(), bars = [CALayer(), CALayer()], tracks = [CALayer(), CALayer()]
    /// Height above the bottom, and how much longer than its round start each bar is when full. The icon is drawn 1024 wide.
    private let shape: [(y: CGFloat, grow: CGFloat)] = [(560, 288), (352, 124)]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        tile.colors = [NSColor(white: 0.20, alpha: 1).cgColor, NSColor(white: 0.05, alpha: 1).cgColor]
        tile.startPoint = CGPoint(x: 0.5, y: 1); tile.endPoint = CGPoint(x: 0.5, y: 0)
        layer?.addSublayer(tile)
        for (l, color) in zip(tracks + bars, [NSColor(white: 1, alpha: 0.16), NSColor(white: 1, alpha: 0.16), NSColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1), .white]) {
            l.backgroundColor = color.cgColor; l.anchorPoint = .zero; layer?.addSublayer(l)
        }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); needsLayout = true }

    /// How full the bars are, 25 times a second: full for a while, emptying, then filling with a small bounce, the lower bar a little later.
    static func fill(_ bar: Int) -> [Double] {
        let empty = (1...12).map { i in let p = Double(i) / 12; return 1 - p * p * (3 - 2 * p) }
        let again = (1...32).map { i in let t = Double(i) / 25 - 0.15 * Double(bar); return t <= 0 ? 0 : 1 - exp(-6 * t) * cos(8 * t) }
        return Array(repeating: 1, count: 40) + empty + again
    }

    override func layout() {
        super.layout()
        let side = min(bounds.width, bounds.height), k = side / 1024, x = bounds.midX - side / 2, y = bounds.midY - side / 2
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        tile.frame = CGRect(x: x + 100 * k, y: y + 100 * k, width: 824 * k, height: 824 * k); tile.cornerRadius = 186 * k
        for i in 0..<2 {
            func width(_ full: Double) -> CGFloat { (112 + shape[i].grow * full) * k }
            for (l, w) in [(tracks[i], 564 * k), (bars[i], width(1))] {
                l.position = CGPoint(x: x + 230 * k, y: y + shape[i].y * k); l.bounds.size = CGSize(width: w, height: 112 * k); l.cornerRadius = 56 * k
            }
            bars[i].removeAllAnimations()
            guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { continue }
            let a = CAKeyframeAnimation(keyPath: "bounds.size.width"), values = Self.fill(i)
            a.values = values.map(width); a.duration = Double(values.count) / 25; a.repeatCount = .infinity
            bars[i].add(a, forKey: "fill")
        }
    }
}
