import AppKit
import SwiftUI

/// How one piece of a character sits at one moment, compared with where it was drawn. Distances are in its own pixels.
struct Motion {
    var x = 0.0, y = 0.0
    var turn = 0.0 // degrees, clockwise
    var width = 1.0, height = 1.0
    var alpha = 1.0
    /// Which of its pictures shows.
    var picture = 0
}

/// One piece of a character: pixel art that moves by itself, on top of the way the whole character moves.
@MainActor struct Part {
    /// Its pictures, all the same size, one letter per pixel.
    let pictures: [[String]]
    /// Where its lower left corner is, in pixels from the character's own.
    let x: Int, y: Int
    /// The point it turns and stretches around, as a share of its size.
    var pivot = CGPoint(x: 0.5, y: 0)
    /// Whether the menu bar, which has less room, shows it too.
    var inMenuBar = false
    /// How it moves, given the seconds since the round began.
    var move: ((Double) -> Motion)?
}

/// Clawd dressed up for a season. Every character is about 26 pixels wide and 20 high, and has his own costume, things and movements.
@MainActor struct Costume {
    /// Drawn from back to front. The body comes at `bodyAt`, his legs and eyes with it.
    var parts: [Part]
    var body: [String]
    /// Lower left corner of the body, which is 16 pixels wide with his arms. His legs are the two pixels below it.
    var bodyX: Int, bodyY: Int
    /// How many of the parts are behind the body.
    var behind: Int
    /// Each leg's place in the body and its picture.
    var legs: [(x: Int, rows: [String])]
    /// The columns the menu bar has room for.
    var menuBar: Range<Int>
    /// How long one round of his movement takes, in seconds.
    var length: Double

    /// The body without his eyes, and the eyes alone, so that they can blink.
    var skin: [String] { body.map { $0.replacingOccurrences(of: "k", with: "o") } }
    var eyes: [String] { body.map { String($0.map { $0 == "k" ? "k" : "." }) } }

    static func of(_ theme: Theme) -> Costume? {
        switch theme {
        case .standard: nil
        case .christmas: santa
        case .newYear: host
        case .valentine: cupid
        case .easter: bunny
        case .halloween: witch
        }
    }

    nonisolated private static func wave(_ t: Double, _ length: Double, _ times: Double, _ shift: Double = 0) -> Double { sin((t / length * times + shift) * 2 * .pi) }
    /// 0 before `start`, 1 after `end`, and evenly in between.
    nonisolated private static func ramp(_ t: Double, _ start: Double, _ end: Double) -> Double { min(1, max(0, (t - start) / (end - start))) }
    private static let thin = [3, 5, 10, 12].map { (x: $0, rows: ["O", "O"]) }

    // MARK: Christmas

    /// Santa with a sack of presents, which lands a moment after he does.
    private static let santa: Costume = {
        let length = Double.pi / 2.2
        func late(_ t: Double, _ by: Double) -> Double { abs(sin((t - by) * 2.2)) - abs(sin(t * 2.2)) } // of his hop, `by` seconds ago
        return Costume(parts: [
            Part(pictures: [["...y....", ".gygpp..", ".gygpP..", ".GyGPP..", ".GyGPP..", ".GyGPP.."]], x: 1, y: 10) { t in Motion(y: 1.6 * late(t, 0.16) + 0.4) },
            Part(pictures: [[
                "..ttttt...",
                "..bbbbb...",
                ".bbbbbbbB.",
                "bbbbbbbbbB",
                "bbbbbbbbbB",
                "bbbbbbbbbB",
                "bbbbbbbbbB",
                "bbbbbbbbbB",
                ".bbbbbbbBB",
                "..BBBBBBB.",
            ]], x: 0, y: 2) { t in let s = late(t, 0.08); return Motion(y: 0.7 * s, width: 1 - 0.05 * s, height: 1 + 0.07 * s) },
            Part(pictures: [["Wwwwwwwwwwwwwww", "WwwwwwwwwwwwwwW"]], x: 9, y: 10, inMenuBar: true),
            Part(pictures: [[
                ".........rrRR..",
                ".......rrrrrR..",
                "......rrrrrrrR.",
                ".....rrrrrrrrR.",
                "....rrrrrrrrrR.",
                "...rrrrrrrrrrrR",
            ]], x: 8, y: 12, pivot: CGPoint(x: 0.6, y: 0), inMenuBar: true) { t in Motion(turn: 3 * late(t, 0.12)) },
            Part(pictures: [[".ww.", "wwwW", "wwwW", ".WW."]], x: 18, y: 16, inMenuBar: true) { t in Motion(x: 1.2 * late(t, 0.14), y: 1.1 * late(t, 0.2)) },
        ], body: [
            "..oooooooooooo..",
            "..oooooooooooo..",
            "..ookooooookoo..",
            "..ookooooookoo..",
            "oooooooooooooooo",
            "oooooooooooooooo",
            "..oooooooooooo..",
            "..OOOOOOOOOOOO..",
        ], bodyX: 9, bodyY: 2, behind: 2, legs: thin, menuBar: 9..<25, length: length)
    }()

    // MARK: New Year

    /// The host of the party: a top hat, a dinner jacket and a glass to raise, under fireworks.
    private static let host: Costume = {
        let length = 4 * Double.pi / 5
        func burst(_ c: String, _ d: String) -> [[String]] {
            [[".......", ".......", ".......", "...w...", ".......", ".......", "......."],
             [".......", ".......", "...c...", "..cwc..", "...c...", ".......", "......."],
             [".......", ".c.c.c.", "..ccc..", ".ccwcc.", "..ccc..", ".c.c.c.", "......."],
             ["c..c..c", ".d.c.d.", "..d.d..", "cc...cc", "..d.d..", ".d.c.d.", "c..c..c"],
             ["c..d..c", ".......", ".......", "d.....d", ".......", ".......", "c..d..c"]]
                .map { $0.map { $0.replacingOccurrences(of: "c", with: c).replacingOccurrences(of: "d", with: d) } }
        }
        /// Rises for nothing: it starts at `start`, opens within half a second and fades.
        func firework(_ t: Double, _ start: Double) -> Motion {
            let s = (t - start + length).truncatingRemainder(dividingBy: length)
            return Motion(y: -1.5 * ramp(s, 0.5, 1.1), alpha: s > 1.15 ? 0 : 1 - ramp(s, 0.6, 1.15), picture: min(4, Int(s / 0.1)))
        }
        func toast(_ t: Double) -> Motion { let up = sin(ramp(t, 0.2, 1.7) * .pi); return Motion(y: 2.5 * up, turn: -9 * up) }
        return Costume(parts: [
            Part(pictures: burst("y", "a"), x: 19, y: 12, pivot: CGPoint(x: 0.5, y: 0.5)) { firework($0, 0) },
            Part(pictures: burst("h", "p"), x: 0, y: 13, pivot: CGPoint(x: 0.5, y: 0.5)) { firework($0, 0.85) },
            Part(pictures: burst("c", "m"), x: 20, y: 6, pivot: CGPoint(x: 0.5, y: 0.5)) { firework($0, 1.6) },
            Part(pictures: [["w...w", "wyyyw", "wyyyw", ".wyw.", "..w..", "..w..", ".www."], ["w.y.w", "wyyyw", "wywyw", ".wyw.", "..w..", "..w..", ".www."], ["wy..w", "wywyw", "wyyyw", ".wyw.", "..w..", "..w..", ".www."]],
                 x: 1, y: 5, pivot: CGPoint(x: 0.5, y: 0)) { t in var m = toast(t); m.picture = Int(t * 6) % 3; return m },
            Part(pictures: [[
                "..vvvvvvvv..",
                "..vlvvvvvV..",
                "..vlvvvvvV..",
                "..vlvvvvvV..",
                "..yywyyyyY..",
                "VvvvvvvvvvvV",
            ]], x: 7, y: 11, pivot: CGPoint(x: 0.5, y: 0), inMenuBar: true) { t in Motion(y: max(0, wave(t, length, 4)) * 0.7, turn: 4 * wave(t, length, 2, -0.12)) },
        ], body: [
            "..oooooooooooo..",
            "..oooooooooooo..",
            "..ookooooookoo..",
            "..ookooooookoo..",
            "oooooooooooooooo",
            "oooooooooooooooo",
            "..DDDYyyyyYDDD..",
            "..DDDDwYYwDDDD..",
            "..dDDDwwwwDDDd..",
        ], bodyX: 5, bodyY: 2, behind: 3, legs: [3, 5, 10, 12].map { ($0, ["D", "D"]) }, menuBar: 5..<21, length: length)
    }()

    // MARK: Valentine

    /// Cupid, who shoots arrows with a heart at the end.
    private static let cupid: Costume = {
        let length = 2.6
        let wing = ["..ww...", ".wwww..", "wwwwww.", "wwwwwww", "WwwWwww", ".WwwWww", "..WWwWw", "....WWw"]
        func flap(_ t: Double) -> Motion { let s = wave(t, length, 7); return Motion(turn: 0, width: 0.8 + 0.25 * s, height: 1 + 0.05 * s) }
        func arrow(_ t: Double) -> Motion {
            if t < 0.9 { return Motion(x: -1.6 * ramp(t, 0.3, 0.9)) } // drawn back
            if t < 1.25 { let s = ramp(t, 0.9, 1.15); return Motion(x: -1.6 + 9 * s, alpha: 1 - ramp(t, 1.05, 1.25)) }
            return Motion(alpha: ramp(t, 1.9, 2.2))
        }
        func rising(_ start: Double) -> (Double) -> Motion {
            { t in let s = (t - start + length).truncatingRemainder(dividingBy: length) / 1.3
                return s > 1 ? Motion(alpha: 0) : Motion(x: 0.8 * sin(s * 7), y: 7 * s, width: 0.6 + 0.5 * s, height: 0.6 + 0.5 * s, alpha: min(1, 3 * (1 - s))) } }
        let heart = ["hh.hh", "hhhhh", ".hhh.", "..h.."]
        return Costume(parts: [
            Part(pictures: [wing], x: 0, y: 6, pivot: CGPoint(x: 1, y: 0.3), inMenuBar: true, move: flap),
            Part(pictures: [wing.map { String($0.reversed()) }], x: 17, y: 6, pivot: CGPoint(x: 0, y: 0.3), inMenuBar: true, move: flap),
            Part(pictures: [[
                "..yy.yyy.yyy..",
                ".yyyYyyyYyyyy.",
                "yyYyyyYyyyYyyy",
                "yY..........Yy",
            ]], x: 5, y: 9, inMenuBar: true),
            Part(pictures: [["..YYYYYY..", "yY......Yy", "..yyyyyy.."]], x: 7, y: 15, inMenuBar: true) { t in Motion(y: 0.5 + 0.6 * wave(t, length, 2)) },
            Part(pictures: [["b...", "Wb..", "W.b.", "W.b.", "W.B.", "W.b.", "W.b.", "Wb..", "b..."], ["b...", "Wb..", "W.b.", "W.b.", "W.B.", "W.b.", "W.b.", "Wb..", "b..."]], x: 20, y: 2) { t in Motion(width: 1 + 0.12 * ramp(t, 0.3, 0.9) * (t < 0.95 ? 1 : 0)) },
            Part(pictures: [["....h.h", "tttthhh", ".....h."]], x: 19, y: 5, move: arrow),
            Part(pictures: [heart], x: 21, y: 11, move: rising(1.1)),
            Part(pictures: [heart.map { $0.replacingOccurrences(of: "h", with: "p") }], x: 0, y: 12, move: rising(0.2)),
        ], body: [
            "..oooooooooooo..",
            "..oooooooooooo..",
            "..ookooooookoo..",
            "..ookooooookoo..",
            "oopoooHHooopoooo",
            "oooooooooooooooo",
            "..wwwwwwwwwwww..",
            "..WwwwwwwwwwwW..",
        ], bodyX: 4, bodyY: 2, behind: 2, legs: thin, menuBar: 2..<22, length: length)
    }()

    // MARK: Easter

    /// The Easter bunny. While he rests between two hops, a chick looks out of his basket.
    private static let bunny: Costume = {
        let length = 2.4
        func speed(_ t: Double) -> Double { // up is positive; it starts from rest and settles again
            t < 1 ? cos((t * 2).truncatingRemainder(dividingBy: 1) * .pi) * ramp(t, 0, 0.08) : -cos((t - 1) * 20) * (1 - ramp(t, 1, 1.3)) }
        func ear(_ side: Double) -> (Double) -> Motion {
            { t in
                let twitch = t > 1.45 && t < 1.85 ? 10 * sin((t - 1.45) / 0.4 * 4 * .pi) * (side < 0 ? 1 : 0.35) : 0
                return Motion(turn: side * (4 + 11 * speed(t)) + twitch, height: 1 + 0.1 * -speed(t)) }
        }
        let long = [".www.", ".wpw.", "wwpww", "wwpww", "wwpww", "wwpww", ".wpw.", ".www."]
        return Costume(parts: [
            Part(pictures: [["..tttt..", ".t....t.", "t......t", "t......t"]], x: 0, y: 5),
            Part(pictures: [[".yyy.", "yykyy", "yyyya", "yyyyy", ".yyy."], [".yyy.", "yyyyy", "yyyya", "yyyyy", ".yyy."]], x: 1, y: 2) { t in
                let up = ramp(t, 1.15, 1.35) - ramp(t, 2.05, 2.25)
                return Motion(y: 5 * up + (t > 1.5 && t < 1.95 ? 0.6 * abs(sin((t - 1.5) * 14)) : 0), picture: t > 1.72 && t < 1.82 ? 1 : 0) },
            Part(pictures: [["..ll.pp.", ".mllppb.", "bBbBbBbB", "BbBbBbBb", "bBbBbBbB", ".BbBbBb."]], x: 0, y: 0),
            Part(pictures: [["ww.", "www", "wwW", "wW."]], x: 22, y: 1, pivot: CGPoint(x: 0, y: 0.5)) { t in Motion(turn: 8 * speed(t), width: 1 + 0.12 * abs(speed(t))) },
            Part(pictures: [["wwwwwwwwwwww"]], x: 11, y: 10, inMenuBar: true), // the band that holds his ears
            Part(pictures: [long], x: 11, y: 10, inMenuBar: true, move: ear(-1)),
            Part(pictures: [long], x: 18, y: 10, inMenuBar: true, move: ear(1)),
        ], body: [
            "..oooooooooooo..",
            "..oooooooooooo..",
            "..ookooooookoo..",
            "..ookooooookoo..",
            "oooopoohhoopoooo",
            "ooooooowwooooooo",
            "..oowwwwwwwwoo..",
            "..OOwwwwwwwwOO..",
        ], bodyX: 9, bodyY: 2, behind: 7, legs: thin, menuBar: 9..<25, length: length)
    }()

    // MARK: Halloween

    /// A witch on a broom, with a pumpkin for a light.
    private static let witch: Costume = {
        let length = 2 * Double.pi / 0.9
        func star(_ start: Double) -> (Double) -> Motion { // left behind by the broom
            { t in let s = (t - start + length).truncatingRemainder(dividingBy: length / 3) / (length / 3)
                return Motion(x: -3 * s, y: -1.5 * s, alpha: s < 0.1 ? s * 10 : max(0, 1 - s * 1.3), picture: Int(t * 6) % 2) } }
        let pumpkin = ["..g..", ".aaa.", "akaka", "aaaaa", "akkka", ".AAA."]
        return Costume(parts: [
            Part(pictures: [["..vv", ".vvv", "vvvv", "vVvv", "VvvV", "vVv.", "V..."], ["...v", "..vv", ".vvv", "vvvv", "vvVv", "vvvV", ".VV."], ["...v", "..vv", "vvvv", "vVvv", "VvvV", ".Vv.", "...."]], x: 4, y: 4, pivot: CGPoint(x: 1, y: 1)) { t in
                Motion(turn: 5 * wave(t, length, 9), width: 1.15 + 0.15 * wave(t, length, 6), picture: [0, 1, 0, 2][Int(t / length * 48) % 4]) },
            Part(pictures: [[
                "tt.tY.....................",
                "ttttYYBbbbbbbbbbbbbbbbbbbb",
                "tttttYBBBBBBBBBBBBBBBBBBBB",
                "tt.tY.....................",
            ]], x: 0, y: 2, pivot: CGPoint(x: 0.5, y: 0.5)),
            Part(pictures: [[".y.", "yyy", ".y."], ["...", ".y.", "..."]], x: 1, y: 8, move: star(0)),
            Part(pictures: [[".l.", "lll", ".l."], ["...", ".l.", "..."]], x: 0, y: 13, move: star(1.1)),
            Part(pictures: [[
                "..........vV....",
                ".........vvV....",
                "........vvV.....",
                "......lvvvV.....",
                "......aaYyaa....",
                "...VvvvvvvvvvV..",
            ]], x: 6, y: 12, pivot: CGPoint(x: 0.5, y: 0), inMenuBar: true) { t in Motion(turn: 3 * wave(t, length, 2, 0.1)) },
            Part(pictures: [pumpkin, pumpkin.map { $0.replacingOccurrences(of: "k", with: "y") }, pumpkin.map { $0.replacingOccurrences(of: "k", with: "Y") }], x: 21, y: -2, pivot: CGPoint(x: 0.5, y: 1)) { t in
                Motion(turn: 12 * wave(t, length, 3), picture: [1, 1, 2, 1, 1, 1, 0, 1, 2, 1, 1][Int(t * 9) % 11]) },
        ], body: [
            "..oooooooooooo..",
            "..oooooooooooo..",
            "..ookooooookoo..",
            "..ookooooookoo..",
            "oooooooooooooooo",
            "oooooooooooooooo",
            "..vvvvvyyvvvvv..",
            "..oooooooooooo..",
        ], bodyX: 6, bodyY: 4, behind: 2, legs: [3, 5, 10, 12].map { ($0, ["o", "o"]) }, menuBar: 6..<22, length: length)
    }()
}

extension Costume {
    /// One pixel of a character is this many points wide in the dropdown.
    static let pixel: CGFloat = 1.5

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
    /// The colours behind the letters: small letters are lit, capitals mostly their shade.
    private static let colors: [Character: CGColor] = [
        "o": rgb(217, 120, 87), "O": rgb(178, 90, 64), "k": rgb(12, 10, 14), "w": rgb(255, 255, 255), "W": rgb(205, 212, 222),
        "r": rgb(214, 41, 51), "R": rgb(160, 24, 36), "b": rgb(166, 112, 66), "B": rgb(122, 78, 42), "t": rgb(232, 196, 120),
        "g": rgb(52, 168, 90), "G": rgb(34, 118, 62), "y": rgb(255, 209, 72), "Y": rgb(222, 164, 32), "a": rgb(240, 140, 40), "A": rgb(196, 98, 24),
        "v": rgb(126, 84, 196), "V": rgb(86, 52, 146), "l": rgb(186, 160, 245), "h": rgb(255, 104, 150), "H": rgb(214, 52, 104), "p": rgb(255, 176, 200), "P": rgb(70, 140, 230),
        "c": rgb(110, 200, 250), "m": rgb(140, 226, 190), "D": rgb(66, 78, 134), "d": rgb(104, 118, 180),
    ]

    /// Pixel art as a picture with exactly one pixel per letter, enlarged only when it is shown.
    static func bitmap(_ rows: [String]) -> CGImage? {
        guard let gc = CGContext(data: nil, width: rows[0].count, height: rows.count, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for (y, row) in rows.enumerated() {
            for (x, letter) in row.enumerated() where colors[letter] != nil {
                gc.setFillColor(colors[letter]!); gc.fill(CGRect(x: x, y: rows.count - 1 - y, width: 1, height: 1))
            }
        }
        return gc.makeImage()
    }

    /// Him standing still, without what the menu bar has no room for. One point per pixel.
    var menuBarPicture: NSImage {
        var pieces: [([String], Int, Int)] = parts.prefix(behind).filter(\.inMenuBar).map { ($0.pictures[0], $0.x, $0.y) }
        pieces += legs.map { ($0.rows, bodyX + $0.x, bodyY - 2) }
        pieces.append((body, bodyX, bodyY))
        pieces += parts.dropFirst(behind).filter(\.inMenuBar).map { ($0.pictures[0], $0.x, $0.y) }
        let floor = pieces.map(\.2).min() ?? 0, top = pieces.map { $0.2 + $0.0.count }.max() ?? 0, left = menuBar.lowerBound
        let images = pieces.compactMap { p in Self.bitmap(p.0).map { ($0, CGRect(x: p.1 - left, y: p.2 - floor, width: p.0[0].count, height: p.0.count)) } }
        return NSImage(size: NSSize(width: menuBar.count, height: top - floor), flipped: false) { _ in
            guard let gc = NSGraphicsContext.current?.cgContext else { return false }
            gc.interpolationQuality = .none
            for (image, place) in images { gc.draw(image, in: place) }
            return true
        }
    }
}
