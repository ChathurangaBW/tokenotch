import AppKit
import SwiftUI

/// How Clawd stands at one moment. Distances are in points.
struct Pose {
    var x = 0.0, lift = 0.0
    /// Which way his eyes look: -1 is left, 1 is right.
    var look = 0.0
    /// How far each leg is off the ground, from left to right.
    var legs = [0.0, 0, 0, 0]
    var tilt = 0.0 // degrees
    var width = 1.0, height = 1.0

    /// How long one round of a theme's movement takes, in seconds. It ends where it starts.
    @MainActor static func length(_ theme: Theme) -> TimeInterval { Costume.of(theme)?.length ?? 9 }

    /// Every theme has its own way of moving.
    static func at(_ now: TimeInterval, _ theme: Theme) -> Pose {
        var p = Pose()
        func step(_ speed: Double, _ height: Double) { // the outer legs and the inner legs take turns
            let s = sin(now * speed)
            p.legs = [max(0, s), max(0, -s), max(0, s), max(0, -s)].map { $0 * height }
        }
        switch theme {
        case .christmas: p.lift = 2.5 * abs(sin(now * 2.2)) // hops, sack and all
        case .standard: // scuttles to one side and the other like a crab, and looks around when he stops
            let t = now.truncatingRemainder(dividingBy: 9)
            func walk(_ from: Double, _ to: Double, _ start: Double, _ end: Double) {
                p.x = from + (to - from) * (t - start) / (end - start)
                p.look = to > from ? 1 : -1
                step(22, 2.5); p.lift = 0.5 * abs(sin(now * 22))
            }
            func turn(_ start: Double) { let s = t - start; p.look = s < 0.5 ? 0 : s < 1.1 ? -1 : s < 1.7 ? 1 : 0 }
            switch t {
            case ..<0.9: walk(0, 5, 0, 0.9)
            case ..<3.4: p.x = 5; turn(0.9)
            case ..<5.2: walk(5, -5, 3.4, 5.2)
            case ..<7.7: p.x = -5; turn(5.2)
            case ..<8.6: walk(-5, 0, 7.7, 8.6)
            default: break
            }
        case .newYear: // dances
            let s = sin(now * 5)
            p.tilt = 7 * s; p.x = 1.5 * s; p.lift = 1.5 * abs(cos(now * 5)); step(5, 3); p.look = s > 0 ? 1 : -1
        case .valentine: // hovers, and is pushed back a little by each shot
            p.lift = 2 + 1.4 * sin(now / 2.6 * 4 * .pi); p.look = 1
            if now > 0.9, now < 1.3 { p.x = -1.5 * sin((now - 0.9) / 0.4 * .pi) }
            p.legs = (0..<4).map { 0.8 + 0.8 * sin(now / 2.6 * 4 * .pi + Double($0)) }
        case .easter: // two bunny hops, landing softly, then a rest
            let t = now.truncatingRemainder(dividingBy: 2.4)
            if t < 1 {
                let s = (t * 2).truncatingRemainder(dividingBy: 1), side = t < 0.5 ? 1.0 : -1.0
                p.lift = 5 * sin(s * .pi); p.x = side > 0 ? 2 * s : 2 * (1 - s)
                p.legs = Array(repeating: 1.2 * sin(s * .pi), count: 4)
                if s < 0.15 || s > 0.85 { p.height = 0.9; p.width = 1.05 }
            }
        case .halloween: // floats, with his legs trailing
            p.lift = 2 + 1.8 * sin(now * 1.8); p.x = 3 * sin(now * 0.9); p.tilt = 3 * sin(now * 0.9 + 1)
            p.legs = (0..<4).map { 0.8 + 0.8 * sin(now * 2.7 + Double($0) * 1.2) }
            p.look = 1 // where the broom goes
        }
        return p
    }
}

/// Clawd at the top of the dropdown: pops in when it opens, moves in his theme's way while it's open, and jumps twice when it syncs.
struct Clawd: View {
    let open: Bool, refreshing: Bool, theme: Theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ClawdLayers(theme: theme, moving: open && !reduceMotion, refreshing: refreshing)
            .frame(width: 40, height: 30)
            .scaleEffect(open || reduceMotion ? 1 : 0.3)
            .animation(.spring(response: 0.6, dampingFraction: 0.55), value: open)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// His parts are layers that Core Animation moves, outside the app: redrawing him 30 times a second would cost CPU,
/// and a SwiftUI Canvas about 45 MB of memory.
private struct ClawdLayers: NSViewRepresentable {
    let theme: Theme, moving: Bool, refreshing: Bool
    func makeNSView(context: Context) -> ClawdView { ClawdView(theme) }
    func updateNSView(_ v: ClawdView, context: Context) { v.moving = moving; v.refreshing = refreshing }
}

private final class ClawdView: NSView {
    private let theme: Theme
    private let jumper = CALayer(), mover = CALayer(), eyes = CALayer()
    private var legs: [CALayer] = [], pieces: [(CALayer, Part, [CGImage])] = []
    private let costume: Costume?
    var moving = false { didSet { if moving != oldValue { restart() } } }
    var refreshing = false { didSet { if refreshing && !oldValue && moving { jump() } } }

    init(_ theme: Theme) {
        self.theme = theme; costume = .of(theme)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(jumper); jumper.addSublayer(mover)
        if let costume { dress(costume) } else { build() }
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The origin is the ground under his middle. He is 27 points wide and 21 high, the menu bar's picture at one and a half times its size.
    private func build() {
        func part(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: NSColor, in parent: CALayer) -> CALayer {
            let l = CALayer()
            l.anchorPoint = CGPoint(x: 0.5, y: 1) // legs shorten from the top, eyes close upwards
            l.frame = CGRect(x: x - 13.5, y: y, width: w, height: h)
            l.backgroundColor = color.cgColor; l.allowsEdgeAntialiasing = theme != .standard
            parent.addSublayer(l)
            return l
        }
        let orange = NSColor(coral)
        legs = [(2.0, 3.0), (7.5, 2.0), (17.5, 2.0), (22.0, 3.0)].map { part($0.0, 0, $0.1, 6, orange, in: mover) }
        _ = part(2, 5.5, 23, 15.5, orange, in: mover); _ = part(0, 10.5, 27, 5.5, orange, in: mover)
        for x in [5.0, 19.5] { _ = part(x, 13, 2.5, 3, .black, in: eyes) }
        mover.addSublayer(eyes)
    }

    /// Puts on a costume: a layer for each of its parts, and for his legs, body and eyes.
    private func dress(_ c: Costume) {
        let px = Costume.pixel
        func place(_ image: CGImage?, _ x: Int, _ y: Int, _ w: Int, _ h: Int, pivot: CGPoint = CGPoint(x: 0.5, y: 0), in parent: CALayer) -> CALayer {
            let l = CALayer()
            l.anchorPoint = pivot
            l.frame = CGRect(x: (CGFloat(x) - 13) * px, y: CGFloat(y) * px, width: CGFloat(w) * px, height: CGFloat(h) * px)
            l.contents = image; l.magnificationFilter = .nearest; l.allowsEdgeAntialiasing = true
            parent.addSublayer(l)
            return l
        }
        for (i, p) in c.parts.enumerated() {
            if i == c.behind { body() }
            let images = p.pictures.compactMap(Costume.bitmap)
            pieces.append((place(images.first, p.x, p.y, p.pictures[0][0].count, p.pictures[0].count, pivot: p.pivot, in: mover), p, images))
        }
        if c.behind >= c.parts.count { body() }
        func body() {
            legs = c.legs.map { place(Costume.bitmap($0.rows), c.bodyX + $0.x, c.bodyY - 2, $0.rows[0].count, 2, in: mover) }
            _ = place(Costume.bitmap(c.skin), c.bodyX, c.bodyY, 16, c.body.count, in: mover)
            let lowest = c.body.count - 1 - (c.body.lastIndex { $0.contains("k") } ?? 0)
            _ = place(Costume.bitmap(c.eyes), c.bodyX, c.bodyY, 16, c.body.count, pivot: CGPoint(x: 0.5, y: CGFloat(lowest) / CGFloat(c.body.count)), in: eyes)
            mover.addSublayer(eyes)
        }
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); restart() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); restart() }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        jumper.position = CGPoint(x: bounds.midX, y: costume == nil ? 4.5 : 0) // a costume needs the room above him
        CATransaction.commit()
    }

    /// Plays one round of the theme's movement over and over, as 30 still poses a second on the display's own pixels.
    private func restart() {
        let all = [mover, eyes] + legs + (eyes.sublayers ?? []) + pieces.map(\.0)
        all.forEach { $0.removeAllAnimations() }
        for piece in pieces { set(piece, 0.3) } // how he stands with Reduce Motion on
        guard moving, window != nil else { return }
        let length = Pose.length(theme), count = Int((length * 30).rounded())
        let poses = (0..<count).map { Pose.at(Double($0) / 30, theme) }
        func play(_ l: CALayer, _ key: String, _ values: [Any], _ duration: Double) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values; a.calculationMode = .discrete; a.duration = duration; a.repeatCount = .infinity
            l.add(a, forKey: key)
        }
        play(mover, "transform", poses.map { p in
            var m = CATransform3DMakeTranslation(whole(p.x), whole(p.lift), 0)
            if p.tilt != 0 { m = CATransform3DRotate(m, -p.tilt * .pi / 180, 0, 0, 1) }
            return NSValue(caTransform3D: CATransform3DScale(m, p.width, p.height, 1))
        }, length)
        play(eyes, "position.x", poses.map { whole(1.5 * $0.look) }, length)
        for (i, leg) in legs.enumerated() {
            if let costume { play(leg, "transform.translation.y", poses.map { whole(min(2, $0.legs[i * 4 / costume.legs.count])) }, length) } // up behind the body
            else { play(leg, "bounds.size.height", poses.map { whole(6 - $0.legs[i]) }, length) }
        }
        for (l, part, images) in pieces {
            guard let move = part.move else { continue }
            let m = (0..<count).map { move(Double($0) / 30) }
            play(l, "transform", m.map { NSValue(caTransform3D: transform($0)) }, length)
            if m.contains(where: { $0.alpha != 1 }) { play(l, "opacity", m.map(\.alpha), length) }
            if images.count > 1 { play(l, "contents", m.map { images[$0.picture] }, length) }
        }
        let blink = 3.7, frames = Int(blink * 30)
        for eye in eyes.sublayers ?? [] {
            let open = eye.bounds.height
            play(eye, "bounds.size.height", (0..<frames).map { $0 < frames - 4 ? open : open / 3 }, blink)
        }
    }

    /// Rounded to the display's own pixels.
    private func whole(_ v: Double) -> Double { let scale = window?.backingScaleFactor ?? 2; return (v * scale).rounded() / scale }
    private func transform(_ m: Motion) -> CATransform3D {
        var t = CATransform3DMakeTranslation(whole(m.x * Costume.pixel), whole(m.y * Costume.pixel), 0)
        if m.turn != 0 { t = CATransform3DRotate(t, -m.turn * .pi / 180, 0, 0, 1) }
        return CATransform3DScale(t, m.width, m.height, 1)
    }
    /// Puts one piece of a costume where it is `time` seconds into the round.
    private func set(_ piece: (CALayer, Part, [CGImage]), _ time: Double) {
        guard let m = piece.1.move?(time) else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        piece.0.transform = transform(m); piece.0.opacity = Float(m.alpha)
        if piece.2.indices.contains(m.picture) { piece.0.contents = piece.2[m.picture] }
        CATransaction.commit()
    }

    private func jump() {
        let a = CAKeyframeAnimation(keyPath: "transform.translation.y")
        a.values = (0...27).map { 6 * abs(sin(Double($0) / 27 * 2 * .pi)) }
        a.duration = 0.9
        jumper.add(a, forKey: "jump")
    }
}
