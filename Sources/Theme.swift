import AppKit
import SwiftUI

/// Clawd in a Santa hat, with a sack of presents behind him. One character per pixel.
private let santa = [
    "...................ww.....",
    ".................RwwwW....",
    "...............rrRRwW.....",
    "...y..........rrrrrR......",
    "..gygpp......rrrrrrrR.....",
    "..gygpP.....rrrrrrrrrR....",
    "..GyGPP....rrrrrrrrrrrR...",
    "..ttttt..Wwwwwwwwwwwwwww..",
    "..bbbbb..WwwwwwwwwwwwwwW..",
    ".bbbbbbbB..oooooooooooo...",
    "bbbbbbbbbB.oooooooooooo...",
    "bbbbbbbbbB.ookooooookoo...",
    "bbbbbbbbbB.ookooooookoo...",
    "bbbbbbbbboooooooooooooooo.",
    "bbbbbbbbboooooooooooooooo.",
    ".bbbbbbbBB.oooooooooooo...",
    "..BBBBBBB..OOOOOOOOOOOO...",
    "............O.O....O.O....",
    "............O.O....O.O....",
]
private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1) }

/// The colours behind the letters in the pixel art.
@MainActor private let santaColors: [Character: CGColor] = [
    "o": rgb(217, 120, 87), "O": rgb(178, 90, 64), "k": rgb(0, 0, 0), // Clawd, his shadow and eyes
    "r": rgb(214, 41, 51), "R": rgb(160, 24, 36), "w": rgb(255, 255, 255), "W": rgb(205, 212, 222), // hat
    "b": rgb(166, 112, 66), "B": rgb(122, 78, 42), "t": rgb(232, 196, 120), // sack and its tie
    "g": rgb(52, 168, 90), "G": rgb(34, 118, 62), "y": rgb(255, 205, 64), "p": rgb(70, 140, 230), "P": rgb(45, 95, 170), // presents
]
@MainActor private let seasonColors: [Character: CGColor] = [
    "v": rgb(126, 84, 196), "V": rgb(86, 52, 146), "l": rgb(186, 160, 245), // violets
    "h": rgb(255, 104, 150), "H": rgb(214, 52, 104), "p": rgb(255, 176, 200), // pinks
    "n": rgb(158, 108, 240), "N": rgb(72, 78, 150), "M": rgb(96, 88, 172), "G": rgb(44, 122, 66), "S": rgb(96, 96, 108), "Y": rgb(222, 164, 32),
    "a": rgb(240, 140, 40), "y": rgb(255, 209, 72), "g": rgb(70, 170, 90), "m": rgb(140, 226, 190), "b": rgb(110, 180, 250),
    "w": rgb(255, 255, 255), "s": rgb(170, 170, 180), "k": rgb(20, 16, 24),
]

/// Draws pixel art with its bottom left corner at `p`.
@MainActor private func drawPixels(_ rows: [String], _ colors: [Character: CGColor], at p: CGPoint, pixel px: CGFloat, alpha: CGFloat = 1, in gc: CGContext) {
    for (y, row) in rows.enumerated() {
        for (x, letter) in row.enumerated() {
            guard let color = colors[letter] else { continue }
            gc.setFillColor(alpha < 1 ? color.copy(alpha: alpha) ?? color : color)
            gc.fill(CGRect(x: p.x + CGFloat(x) * px, y: p.y + CGFloat(rows.count - 1 - y) * px, width: px, height: px))
        }
    }
}

@MainActor private func picture(_ rows: [String], _ colors: [Character: CGColor], pixel px: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: CGFloat(rows[0].count) * px, height: CGFloat(rows.count) * px), flipped: false) { _ in
        MainActor.assumeIsolated {
            if let gc = NSGraphicsContext.current?.cgContext { drawPixels(rows, colors, at: .zero, pixel: px, in: gc) }
        }
        return true
    }
}

/// Clawd for the menu bar: orange with black eyes, in his hat if the season has one. Whole points per pixel keep the hat sharp.
@MainActor private func menuBarClawd(_ hat: [String]) -> NSImage {
    let body = NSRect(x: 0, y: 0, width: 18, height: 14)
    return NSImage(size: NSSize(width: 18, height: hat.isEmpty ? 14 : 13 + CGFloat(hat.count)), flipped: false) { _ in
        MainActor.assumeIsolated {
            guard let gc = NSGraphicsContext.current?.cgContext, let clawdImage else { return }
            gc.beginTransparencyLayer(auxiliaryInfo: nil) // so only Clawd is coloured, not what is behind him
            clawdImage.draw(in: body)
            NSColor(coral).set(); body.fill(using: .sourceAtop)
            gc.setBlendMode(.destinationOver); gc.setFillColor(.black)
            gc.fill(CGRect(x: 1.5, y: 8.5, width: 15, height: 2)) // his eyes are holes in the picture
            gc.endTransparencyLayer()
            gc.setBlendMode(.normal)
            drawPixels(hat, seasonColors, at: CGPoint(x: 0, y: 13), pixel: 1, in: gc)
        }
        return true
    }
}

/// Pixel art along the whole bottom of the dropdown, 12 pixels high. It is put together from small pieces, the same way every time.
@MainActor struct Scene {
    private static let width = Int((PanelLayout.panelWidth / 1.5).rounded(.up)), height = 12
    private var grid = Array(repeating: Array(repeating: Character("."), count: width), count: height)
    var image: NSImage { picture(grid.map { String($0) }, seasonColors, pixel: 1.5) }

    /// A fixed number for a place, so that things look scattered but never change.
    private static func scatter(_ n: Int, _ range: Int) -> Int { (n * 7919 + n * n * 104_729 + 31) % 65_537 % range }
    private mutating func dot(_ x: Int, _ up: Int, _ c: Character) {
        if (0..<Self.width).contains(x), (0..<Self.height).contains(up) { grid[Self.height - 1 - up][x] = c }
    }
    /// Puts a piece down with its left edge at `x`, `up` pixels above the bottom.
    private mutating func put(_ rows: [String], _ x: Int, up: Int = 0) {
        for (y, row) in rows.reversed().enumerated() { for (dx, c) in row.enumerated() where c != "." { dot(x + dx, up + y, c) } }
    }

    /// New Year: a city at night with some of its windows lit.
    static var skyline: Scene {
        var s = Scene(), x = -2, n = 0
        while x < width {
            let w = 7 + scatter(n, 4) * 2, h = 3 + scatter(n + 43, 7), color: Character = n % 2 == 0 ? "N" : "M"
            for dx in 0..<w { for y in 0..<h {
                let window = dx % 2 == 1 && y % 2 == 1 && y < h - 1 && dx < w - 1
                s.dot(x + dx, y, window && scatter(x + dx * 13 + y * 57, 5) < 3 ? "y" : color)
            } }
            if h > 8 { s.dot(x + w / 2, h, color); s.dot(x + w / 2, h + 1, "h") } // a red light on the tall ones
            x += w; n += 1
        }
        return s
    }

    /// Valentine: two rows of hearts.
    static var hearts: Scene {
        var s = Scene()
        func heart(_ c: String) -> [String] { [".cc.cc.", "ccccccc", "ccccccc", ".ccccc.", "..ccc..", "...c..."].map { $0.replacingOccurrences(of: "c", with: c) } }
        for i in 0...width / 8 { s.put(heart("H"), i * 8 - 3, up: 3 + scatter(i, 2)) } // the ones behind are darker and higher
        for i in 0...width / 8 { s.put(heart(["h", "p", "h", "w"][i % 4]), i * 8 + 1, up: scatter(i + 60, 2) - 1) }
        return s
    }

    /// Easter: tall grass with flowers, and eggs hidden in it.
    static var meadow: Scene {
        var s = Scene()
        let eggs = [
            ["..ll..", ".llll.", "yyyyyy", "llllll", "yyyyyy", "llllll", ".llll."],
            ["..pp..", ".pppp.", "wwwwww", "pppppp", "wwwwww", "pppppp", ".pppp."],
            ["..bb..", ".bbbb.", "mmmmmm", "bbbbbb", "mmmmmm", "bbbbbb", ".bbbb."],
        ]
        for x in 0..<width { for y in 0..<(3 + scatter(x, 4)) { s.dot(x, y, "G") } }
        for (i, x) in [20, 58, 96, 131, 166].enumerated() { s.put(eggs[i % 3], x, up: 2) }
        for (i, x) in [9, 38, 47, 79, 112, 121, 150, 178].enumerated() {
            for y in 0..<6 { s.dot(x + 1, y, "g") }
            s.put([".c.", "cyc", ".c."].map { $0.replacingOccurrences(of: "c", with: ["w", "p", "l"][i % 3]) }, x, up: 6 + i % 2)
        }
        for x in 0..<width { for y in 0..<(1 + scatter(x + 300, 4)) { s.dot(x, y, "g") } } // blades in front of the eggs
        return s
    }

    /// Halloween: a graveyard behind an iron fence, with pumpkins.
    static var graveyard: Scene {
        var s = Scene()
        let stone = ["..sssss..", ".sssssss.", ".sssSsss.", ".ssSSSss.", ".sssSsss.", ".sssSsss.", ".sssssss.", ".sssssss."]
        let cross = ["..ss..", "..ss..", "ssssss", "ssssss", "..ss..", "..ss..", "..ss..", "..ss.."]
        let pumpkin = ["....g....", ".aaaaaaa.", "aakaaakaa", "aaaaaaaaa", "aakakakaa", ".aaaaaaa."]
        let tree = ["v...v....v.", ".v..v.v.v..", "..v.vv.v..v", "...vvvv..v.", "....vv.vv..", "....vvv....", "....vv.....", "...vvvv...."]
        for x in stride(from: 1, to: width, by: 4) { for y in 0..<7 { s.dot(x, y, "V") } } // the fence
        for x in 0..<width { s.dot(x, 5, "V"); s.dot(x, 3, "V") }
        for x in [14, 104, 146] { s.put(stone, x, up: 1) }
        for x in [54, 124] { s.put(cross, x, up: 1) }
        for x in [68, 173] { s.put(tree, x, up: 1) }
        for x in [31, 86, 134, 160] { s.put(pumpkin, x, up: 1) }
        for x in 0..<width { for y in 0..<(1 + scatter(x / 3, 2)) { s.dot(x, y, "v") } } // the ground
        return s
    }
}

/// How a season draws the filled part of a usage bar: a picture repeated along it, which may stick out above and below the 4 point bar.
@MainActor struct Bar {
    let tile: NSImage, top: CGFloat
    /// Sits on the end of the bar.
    let tip: NSImage?
    init(_ rows: [String], top: CGFloat = 0, tip: [String]? = nil) {
        tile = picture(rows, seasonColors, pixel: 1); self.top = top
        self.tip = tip.map { picture($0, seasonColors, pixel: 1) }
    }
}

/// What a theme changes. Each picture is made once, when it is first needed.
@MainActor struct Look {
    /// Clawd in the menu bar, 14 points high, or up to 20 with a hat.
    var menuBar: NSImage
    /// Clawd's hat in the dropdown. Christmas has `santaClawd` instead.
    var hat: NSImage?
    /// The usage bars below Claude's warning level. Christmas has stripes instead, at every level.
    var bar: Bar?
    /// What lies along the bottom of the dropdown. Snow if there is none.
    var ground: NSImage?
    /// Pixel art falling behind the text, and how many points each pixel takes. Snow if empty.
    var falling: [([String], CGFloat)] = []

    private static var made: [Theme: Look] = [:]
    static func of(_ theme: Theme) -> Look {
        if let look = made[theme] { return look }
        let look = make(theme)
        made[theme] = look
        return look
    }

    private init(menuBar: NSImage) { self.menuBar = menuBar }
    private init(hat: [String], bar: Bar, ground: Scene, falling: [([String], CGFloat)]) {
        menuBar = menuBarClawd(hat); self.hat = picture(hat, seasonColors, pixel: 1.5); self.bar = bar
        self.ground = ground.image; self.falling = falling
    }

    private static func make(_ theme: Theme) -> Look {
        switch theme {
        case .standard: return Look(menuBar: menuBarClawd([]))
        case .christmas:
            // The same Santa without the sack.
            let rows = santa.map { String($0.dropFirst(9).prefix(16)).replacingOccurrences(of: "[bB]", with: ".", options: .regularExpression) }
            return Look(menuBar: picture(rows, santaColors, pixel: 1))
        case .newYear:
            return Look(hat: [
                "........vv........",
                "........yy........",
                ".......yyvv.......",
                ".......vvyy.......",
                "......yyvvyy......",
                "......vvyyvv......",
                ".....yyvvyyvv.....",
            ], bar: Bar([ // a sparkler: glittering gold, burning at its end
                "YyYYYYwYYYyYYYYY",
                "YYYYwYYYYYYYYyYY",
                "YYyYYYYYywYYYYYw",
                "YYYYYYyYYYYYwYYY",
            ], tip: ["...w...", ".y.w.y.", "..www..", "wwwwwww", "..www..", ".y.w.y.", "...w..."]), ground: .skyline, falling: [(["yy", "yy"], 1), (["vv", "v."], 1), (["bb"], 1.2), (["h", "h"], 1.2), (["mm", "mm"], 0.9)])
        case .valentine:
            let heart = [".hh.hh.", "hhhhhhh", "hhhhhhh", ".hhhhh.", "..hhh..", "...h..."]
            return Look(hat: [
                "..hh.hh....hh.hh..",
                "..hhhhh....hhhhh..",
                "..HhhhH....HhhhH..",
                "...HhH......HhH...",
                "....H........H....",
                "....s........s....",
                "....s........s....",
            ], bar: Bar(heart.map { $0 + "." }, top: -1), ground: .hearts, falling: [(heart, 0.9), (heart, 0.6), (heart, 1.1)])
        case .easter:
            return Look(hat: [
                "....www....www....",
                "....wpw....wpw....",
                "....wpw....wpw....",
                "....wpw....wpw....",
                "....wpw....wpw....",
                "....wpw....wpw....",
                "....www....www....",
            ], bar: Bar([ // painted eggs in a row
                "..llll....pppp....mmmm....bbbb..",
                ".yylyyl..pwpwpw..mmmmmm..bbwwbb.",
                "llllllll.wpwpwpw.wwwwwww.bwwwwbb",
                "lyylyyll.pwpwpwp.mmmmmmm.bbwwbbb",
                ".llllll..wpwpwp..wwwwww..bbbbbb.",
                "..llll....pppp....mmmm....bbbb..",
            ], top: -1), ground: .meadow, falling: [([".pp", "ppp", "pp."], 0.9), (["pp", "pp"], 0.9), ([".ww", "ww."], 0.9)])
        case .halloween:
            let bat = ["v...v...v", "vv.vvv.vv", ".vvvvvvv.", "..v.v.v.."]
            return Look(hat: [
                "...........vv.....",
                "..........vvV.....",
                ".........vvV......",
                "........vvvV......",
                ".......vvvvvV.....",
                "......aaayyaaa....",
                "...vvvvvvvvvvvv...",
            ], bar: Bar([ // slime that drips
                "nnnnlllnnnnnnnnnnnnnnnllnnnnnnnn",
                "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn",
                "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn",
                "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn",
                "...nnnn......nnn...nnnnn.....nn.",
                "....nn........n.....nnn......nn.",
                "....nn..............nn..........",
                "....................nn..........",
            ]), ground: .graveyard, falling: [(bat, 1), (["a"], 1.6), (bat, 0.7)])
        }
    }
}
/// The Christmas Clawd for the dropdown.
@MainActor let santaClawd = picture(santa, santaColors, pixel: 1.5)

/// Diagonal stripes tiled along the usage bars in the Christmas theme: red and white, then orange and white at Claude's
/// warning level, and two reds without white at its critical level, so a warning never looks like an ordinary candy cane.
@MainActor let candyStripes: [NSImage] = [
    striped(rgb(214, 41, 51), .white),
    striped(rgb(255, 140, 26), .white),
    striped(rgb(255, 69, 59), rgb(158, 13, 20)),
]

private func striped(_ base: CGColor, _ stripe: CGColor) -> NSImage {
    NSImage(size: NSSize(width: 6, height: 6), flipped: true) { _ in
        let base = NSColor(cgColor: base) ?? .white, stripe = NSColor(cgColor: stripe) ?? .white
        base.setFill(); NSRect(x: 0, y: 0, width: 6, height: 6).fill()
        stripe.setFill()
        let band = NSBezierPath() // the points where x + y is 0 to 3, and 6 to 9, so the tiles join up
        band.move(to: .zero); band.line(to: NSPoint(x: 3, y: 0)); band.line(to: NSPoint(x: 0, y: 3)); band.close()
        band.move(to: NSPoint(x: 6, y: 0)); band.line(to: NSPoint(x: 6, y: 3)); band.line(to: NSPoint(x: 3, y: 6)); band.line(to: NSPoint(x: 0, y: 6)); band.close()
        band.fill()
        return true
    }
}

/// The bottom of the panel in a theme.
struct Ground: View {
    let look: Look
    var body: some View {
        ZStack(alignment: .bottom) {
            if let scene = look.ground { Image(nsImage: scene).interpolation(.none) }
            else { SnowDrift().fill(.white.opacity(0.85)).frame(height: 9) }
        }
        .accessibilityHidden(true)
    }
}

/// A thin, uneven layer of snow along the bottom of the panel.
struct SnowDrift: Shape {
    func path(in r: CGRect) -> Path {
        let heights: [CGFloat] = [0.8, 0.55, 1, 0.65, 0.9, 0.5, 0.85, 0.6] // how high each mound reaches, as a share of the frame
        let base = r.maxY - r.height * 0.4, step = r.width / CGFloat(heights.count)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: base))
        for (i, f) in heights.enumerated() {
            let peak = r.maxY - r.height * f
            // A quadratic curve reaches halfway between its ends and its control point, so the control sits twice as far out.
            p.addQuadCurve(to: CGPoint(x: r.minX + CGFloat(i + 1) * step, y: base),
                           control: CGPoint(x: r.minX + (CGFloat(i) + 0.5) * step, y: 2 * peak - base))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Snow, or what falls in another season, behind the panel's content, in two layers that fall at different speeds. It stays still with Reduce Motion on.
/// The flakes are drawn once and Core Animation moves them, outside the app, so falling costs the app nothing.
struct Snow: View {
    let open: Bool, look: Look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        // A fixed size, so the panel growing as it opens doesn't redraw the flakes.
        // An overlay on a clear view takes the panel's size without changing it.
        Color.clear.overlay(alignment: .top) {
            SnowField(running: open && !reduceMotion, falling: look.falling).frame(width: PanelLayout.panelWidth, height: PanelLayout.window.height)
        }
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct SnowField: NSViewRepresentable {
    let running: Bool, falling: [([String], CGFloat)]
    func makeNSView(context: Context) -> SnowView { SnowView(falling: falling) }
    func updateNSView(_ v: SnowView, context: Context) { v.running = running }
}

private final class SnowView: NSView {
    private let fields = [CALayer(), CALayer()]
    var running = false { didSet { if running != oldValue { restart() } } }
    private let falling: [([String], CGFloat)]
    init(falling: [([String], CGFloat)]) {
        self.falling = falling
        super.init(frame: .zero)
        wantsLayer = true
        fields.forEach { layer?.addSublayer($0) }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func setFrameSize(_ size: NSSize) {
        let changed = size != frame.size
        super.setFrameSize(size)
        if changed { restart() }
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); restart() }

    /// Each layer is twice the view's height, its top half the same as its bottom half, and slides down by one view height
    /// over and over, so it loops without a seam.
    private func restart() {
        let w = bounds.width, h = bounds.height, scale = window?.backingScaleFactor ?? 2
        guard w > 0, h > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, f) in fields.enumerated() {
            f.removeAllAnimations()
            f.frame = CGRect(x: 0, y: 0, width: w, height: h * 2)
            f.contentsScale = scale
            f.contents = flakes(seed: i, w, h, scale)
            guard running else { continue }
            let fall = CABasicAnimation(keyPath: "transform.translation.y")
            fall.fromValue = 0; fall.toValue = -h
            fall.duration = h / (i == 0 ? 11 : 19); fall.repeatCount = .infinity
            let sway = CABasicAnimation(keyPath: "transform.translation.x")
            sway.fromValue = -4; sway.toValue = 4
            sway.duration = 3 + Double(i); sway.autoreverses = true; sway.repeatCount = .infinity
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            f.add(fall, forKey: "fall"); f.add(sway, forKey: "sway")
        }
        CATransaction.commit()
    }

    private func flakes(seed: Int, _ w: CGFloat, _ h: CGFloat, _ scale: CGFloat) -> CGImage? {
        guard let gc = CGContext(data: nil, width: Int(w * scale), height: Int(h * 2 * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        gc.scaleBy(x: scale, y: scale)
        for i in 0..<18 {
            // A fixed random number per flake and property.
            func r(_ k: Double) -> Double { let s = sin(Double(i + seed * 100) * 12.9898 + k * 78.233) * 43758.5453; return s - s.rounded(.down) }
            let size = (seed == 0 ? 1.5 : 2.5) + r(1) * 1.5 // the faster layer has the bigger flakes, as if nearer
            let x = r(2) * w, y = r(3) * h
            if !falling.isEmpty {
                let (rows, pixel) = falling[i % falling.count]
                for bottom in [y, y + h] { drawPixels(rows, seasonColors, at: CGPoint(x: x, y: bottom), pixel: pixel * (seed == 0 ? 0.9 : 1.25), alpha: 0.24 + r(4) * 0.14, in: gc) }
                continue
            }
            gc.setFillColor(CGColor(gray: 1, alpha: 0.15 + r(4) * 0.2)) // faint, so a flake behind a number never changes how it reads
            for bottom in [y, y + h] { gc.fillEllipse(in: CGRect(x: x, y: bottom, width: size, height: size)) }
        }
        return gc.makeImage()
    }
}
