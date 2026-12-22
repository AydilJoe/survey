//  KiraBoatScene.swift
//  The app's picture of Kira in the paper boat (lib/debts/water_scene.dart),
//  drawn again with Core Graphics, because a widget can't run the app's code.
//  Same units (a 236-high frame that starts at 22), same names, same colours:
//  change the two together. Core Graphics only, so it can be drawn anywhere.

import CoreGraphics
import Foundation

private func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
private func unit(_ x: CGFloat) -> CGFloat { min(max(x, 0), 1) }

private func ink(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// A colour as the app sends it: alpha first.
private func tone(_ argb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    ink(argb & 0xFFFFFF, CGFloat(argb >> 24) / 255 * alpha)
}

/// Fixed on purpose: the same in dark mode and every theme.
private enum Ink {
    static let skyTop: UInt32 = 0xFDC3B1, skyLow: UInt32 = 0xFFE6C4
    static let sun: UInt32 = 0xFF9A66, cloud: UInt32 = 0xFFF7EE
    static let far: UInt32 = 0x8FD0CF, back: UInt32 = 0x55B5BC, front: UInt32 = 0x1C8A9F
    static let foam: UInt32 = 0xFFFFFF, sand: UInt32 = 0xF7DDA4, sandDeep: UInt32 = 0xDDB06A
    static let leaf: UInt32 = 0x3E9B6B, wood: UInt32 = 0x9C6B4A
    static let line: UInt32 = 0xE0567A, mark: UInt32 = 0xFFFFFF
    static let hull: UInt32 = 0xFFFDF6, fold: UInt32 = 0xF6D58C
    static let track: UInt32 = 0xCDE3D2, cleared: UInt32 = 0x1B7F54
    // Kira's own (DuitfulColors.light).
    static let paper: UInt32 = 0xFFF4D6, brand: UInt32 = 0xE0567A, face: UInt32 = 0x2B1D24
    static let gold: UInt32 = 0xB07A0C, sage: UInt32 = 0x2F8A5F, drop: UInt32 = 0x8CA5BB
    static let muted: UInt32 = 0x6E5560
}

enum KiraBoatScene {
    /// A picture for a widget of [size] points.
    static func image(_ p: KiraBoatPicture, size: CGSize, scale: CGFloat) -> CGImage? {
        let w = Int((size.width * scale).rounded()), h = Int((size.height * scale).rounded())
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Top left is the origin, as in the app.
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)
        let unit = CGFloat(h) / 236
        c.scaleBy(x: unit, y: unit)
        c.translateBy(x: 0, y: -22)
        Scene(p, width: CGFloat(w) / unit, c).draw()
        return c.makeImage()
    }
}

private struct Scene {
    let p: KiraBoatPicture
    let width: CGFloat
    let c: CGContext

    let level, drift, cleared, goals, free: CGFloat
    /// Kira's scale.
    let k: CGFloat
    let wide, mid, water, amp, shore, beach, kx, ky, tilt: CGFloat

    init(_ p: KiraBoatPicture, width: CGFloat, _ c: CGContext) {
        self.p = p
        self.width = width
        self.c = c
        level = Swift.min(Swift.max(CGFloat(p.level), 0), 1)
        drift = Swift.min(Swift.max(CGFloat(p.drift), -1), 1)
        cleared = CGFloat(Swift.min(Swift.max(p.cleared, 0), 100)) / 100
        goals = Swift.min(Swift.max(CGFloat(p.goals), 0), 1)
        free = p.owes ? 0 : 1
        k = p.dress.map { CGFloat($0.scale) } ?? 1.22 + CGFloat(p.step) * 0.02
        wide = Swift.max(0, width - 360)
        // A widget's: Kira near the middle.
        mid = mix(width * 0.46 - 112, width * 0.5 - 158, free)
        water = 240 - level * 128
        amp = 1.8 + level * 2.4
        shore = mix(245 - cleared * 95 + wide * 0.88, 20, free)
        beach = 240 - level * 128 - 24
        kx = mix(112, 158, free) + mid
        let ground = Scene.bed(kx, shore, beach) + 2 - 15.4 * k
        let float = water + k * (3 - mix(12, 3, unit((level - 0.55) / 0.3)))
        ky = Swift.min(ground, float)
        let sway: CGFloat = sin(0.8) * (1 + level * 2)
        let back: CGFloat = -9 * unit(-drift / 0.35)
        tilt = unit((ground - float) / 6) * (back + sway) * .pi / 180
    }

    static func bed(_ x: CGFloat, _ shore: CGFloat, _ beach: CGFloat) -> CGFloat {
        let t = unit((x - shore) / 90)
        return mix(246, beach, t * t * (3 - 2 * t))
    }

    func bed(_ x: CGFloat) -> CGFloat { Scene.bed(x, shore, beach) }

    // MARK: Small tools

    func fill(_ path: CGPath, _ color: CGColor) {
        c.addPath(path)
        c.setFillColor(color)
        c.fillPath()
    }

    func stroke(_ path: CGPath, _ color: CGColor, _ w: CGFloat, cap: CGLineCap = .round) {
        c.addPath(path)
        c.setStrokeColor(color)
        c.setLineWidth(w)
        c.setLineCap(cap)
        c.setLineJoin(.round)
        c.strokePath()
    }

    func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: CGColor) {
        c.setFillColor(color)
        c.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }

    func box(_ r: CGRect, _ color: CGColor) {
        c.setFillColor(color)
        c.fill(r)
    }

    func shape(_ points: [(CGFloat, CGFloat)], closed: Bool = true) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        if closed { path.closeSubpath() }
        return path
    }

    func at(_ x: CGFloat, _ y: CGFloat, _ draw: () -> Void) {
        c.saveGState()
        c.translateBy(x: x, y: y)
        draw()
        c.restoreGState()
    }

    func fade(_ from: CGColor, _ to: CGColor, _ y0: CGFloat, _ y1: CGFloat) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let g = CGGradient(colorsSpace: space, colors: [from, to] as CFArray, locations: [0, 1])
        else { return }
        c.drawLinearGradient(
            g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Kira's own frame: (32, 66) sits on the anchor.
    func inKira(_ draw: () -> Void) {
        c.saveGState()
        c.translateBy(x: kx, y: ky)
        c.rotate(by: tilt)
        c.scaleBy(x: k, y: k)
        c.translateBy(x: -32, y: -66)
        draw()
        c.restoreGState()
    }

    // MARK: The picture, back to front

    func draw() {
        sky()
        land()
        inKira {
            glow()
            let boat = p.dress?.hull
            let edge = boat.map { tone($0[2]) } ?? ink(Ink.line)
            shapes(p.dress?.back)
            fill(Boat.inside, boat.map { tone($0[1]) } ?? ink(Ink.fold))
            stroke(Boat.inside, edge, 2.4)
            shapes(p.dress?.bow)
            if let d = p.dress { shapes(d.kira) } else { Kira(self).draw(p.mood) }
            mate()
            hull()
            shapes(p.dress?.over)
        }
        sea()
        current()
        marks(p.dress?.front)
    }

    // MARK: What Kira wears (KiraBoatDress)

    func shapes(_ list: [KiraBoatDress.Shape]?, _ alpha: CGFloat = 1) {
        for s in list ?? [] {
            let path = SVG.path(s.path)
            if s.fill != 0 { fill(path, tone(s.fill, alpha)) }
            if s.line != 0 { stroke(path, tone(s.line, alpha), CGFloat(s.width)) }
        }
    }

    func marks(_ list: [KiraBoatDress.Mark]?) {
        // These lie on the water, so they stop where the sand starts.
        let afloat: Set<String> = ["ripple", "neonA", "neonB", "goldA", "goldB"]
        for m in list ?? [] where m.alpha > 0 {
            let low = Swift.min(bed(CGFloat(m.x) * width + 24), 242)
            if afloat.contains(m.bit), low <= water + CGFloat(m.y) + 4 { continue }
            at(CGFloat(m.x) * width, m.sky ? CGFloat(m.y) : water + CGFloat(m.y)) {
                c.rotate(by: CGFloat(m.turn))
                c.scaleBy(x: CGFloat(m.scale), y: CGFloat(m.scale))
                shapes(p.dress?.bits[m.bit], CGFloat(m.alpha))
            }
        }
    }

    /// Whoever came along, on the right rim, or the left.
    func mate() {
        guard let d = p.dress, !d.mate.isEmpty else { return }
        c.saveGState()
        if d.mateLeft {
            c.translateBy(x: 62, y: 0)
            c.scaleBy(x: -1, y: 1)
        }
        shapes(d.mate)
        c.restoreGState()
    }

    func sky() {
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: 0, width: width, height: 270))
        fade(ink(Ink.skyTop), ink(Ink.skyLow), 0, 270)
        c.restoreGState()
        let night = p.dress?.night ?? false
        if !night { oval(44, 58, 17, 17, ink(Ink.sun)) }
        if let tint = p.dress?.tint, tint != 0 {
            box(CGRect(x: 0, y: 0, width: width, height: 270), tone(tint))
        }
        if !night {
            let x = width * 0.42
            oval(x, 54, 26, 8, ink(Ink.cloud))
            oval(x - 10, 48, 13, 10, ink(Ink.cloud))
            oval(x + 8, 47, 11, 8, ink(Ink.cloud))
        }
        marks(p.dress?.behind)
    }

    func land() {
        box(CGRect(x: 0, y: water - 30, width: width, height: 300 - water), ink(Ink.far))
        var far: [(CGFloat, CGFloat)] = [(0, 270)]
        for x in stride(from: CGFloat(0), to: width + 12, by: 12) {
            far.append((x, water - 6 + amp * 0.8 * sin(x / 34)))
        }
        far.append((width + 12, 270))
        fill(shape(far), ink(Ink.back))

        var edge: [(CGFloat, CGFloat)] = [(0, bed(0))]
        for x in stride(from: CGFloat(9), to: width + 9, by: 9) { edge.append((x, bed(x))) }
        fill(shape(edge + [(width + 9, 270), (0, 270)]), ink(Ink.sand))
        stroke(shape(edge, closed: false), ink(Ink.sandDeep), 3)

        at(shore + 100 + free * (180 + mid), beach + 1, palm)
        let flagX = shore + 80 + free * (mid - 35)
        if p.debts { at(flagX, bed(flagX), flag) }
        if goals > 0.04 { at(shore + 122 + free * (120 + mid), beach + 1, castle) }
        if let found = p.dress?.shore, !found.isEmpty {
            let x = shore + 50 + free * (mid - 14)
            at(x, bed(x) + 2) { shapes(found) }
        }
        post()
        buoys()
        if p.dress?.night ?? false {
            box(CGRect(x: 0, y: water - 30, width: width, height: 300 - water), ink(0x1B1F4B, 0.35))
        }
        if p.mist { mist() }
    }

    func palm() {
        stroke(SVG.path("M0 2C-2 -18 2 -34 10 -46"), ink(Ink.wood), 5)
        stroke(
            SVG.path("M10 -47c-10 -8 -20 -6 -25 3M10 -47c-5 -11 -14 -14 -22 -11M10 -47c4 -11 13 -14 21 -10M10 -47c10 -7 20 -4 24 5"),
            ink(Ink.leaf), 6)
    }

    func flag() {
        stroke(shape([(0, 2), (0, -36)], closed: false), ink(Ink.wood), 3)
        fill(SVG.path("M1 -36C8 -39 14 -33 22 -36L22 -23C14 -20 8 -26 1 -23Z"), ink(Ink.line))
    }

    /// Taller with the savings goals.
    func castle() {
        c.scaleBy(x: 0.7 + goals * 0.4, y: 0.7 + goals * 0.4)
        fill(
            shape([
                (-13, 2), (-13, -14), (-8, -14), (-8, -10), (-4, -10), (-4, -14), (4, -14),
                (4, -10), (8, -10), (8, -14), (13, -14), (13, 2),
            ]), ink(Ink.sandDeep))
        if goals >= 0.5 {
            fill(
                shape([(-5, -13), (-5, -24), (-2, -24), (-2, -21), (2, -21), (2, -24), (5, -24), (5, -13)]),
                ink(Ink.sandDeep))
        }
        if goals >= 0.99 {
            stroke(shape([(0, -24), (0, -34)], closed: false), ink(Ink.cleared), 1)
            fill(shape([(0, -34), (8, -31), (0, -28)]), ink(Ink.cleared))
        }
    }

    /// The depth post.
    func post() {
        fill(
            CGPath(roundedRect: CGRect(x: 16, y: 98, width: 8, height: 150), cornerWidth: 3, cornerHeight: 3, transform: nil),
            ink(Ink.wood))
        for y in [CGFloat(140), 170, 195, 214] {
            stroke(shape([(16, y), (24, y)], closed: false), ink(Ink.mark), 2)
        }
    }

    func buoys() {
        let first = kx + 76, last = shore + (p.dress?.shore.isEmpty ?? true ? 58 : 22)
        let fit = last < first ? 0 : Int((last - first) / 26) + 1
        for i in 0..<Swift.max(0, Swift.min(p.buoys, fit)) {
            let x = first + CGFloat(i) * 26
            at(x, water + amp * sin(x / 34)) {
                c.rotate(by: sin(CGFloat(i)) * 7 * .pi / 180)
                fill(shape([(-7, 3), (-4, -9), (4, -9), (7, 3)]), ink(Ink.line))
                stroke(shape([(-5.2, -3), (5.2, -3)], closed: false), ink(Ink.mark), 3, cap: .butt)
                oval(0, -12, 3, 3, ink(Ink.sun))
            }
        }
    }

    func mist() {
        let s = width / 360, color = ink(Ink.cloud, 0.92 * 0.8)
        let clouds: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (60, 150, 120, 20), (250, 126, 130, 18), (170, 184, 170, 20), (320, 170, 110, 24),
        ]
        for (x, y, rx, ry) in clouds { oval(x * s, y, rx * s, ry, color) }
    }

    /// The soft light outline round Kira and the boat: a blur in the app, a
    /// few thin rings here.
    func glow() {
        let paper = CGPath(
            roundedRect: CGRect(x: 7, y: 5, width: 50, height: 55), cornerWidth: 5, cornerHeight: 5, transform: nil)
        let rings: [(CGFloat, CGFloat)] = [(10.5, 0.16), (8.6, 0.3), (6.8, 0.45), (5, 0.6)]
        for (w, a) in rings {
            for path in [paper, Boat.hull, Boat.inside] { stroke(path, ink(Ink.foam, a), w) }
        }
    }

    /// The boat's near side, its stripe filled by the debt cleared.
    func hull() {
        let boat = p.dress?.hull
        fill(Boat.hull, boat.map { tone($0[0]) } ?? ink(Ink.hull))
        shapes(p.dress?.print)
        if p.debts {
            c.saveGState()
            c.addPath(Boat.hull)
            c.clip()
            box(Boat.band, ink(Ink.track))
            var done = Boat.band
            done.size.width *= cleared
            box(done, ink(Ink.cleared))
            c.restoreGState()
        }
        stroke(Boat.creases, boat.map { tone($0[2], 0.35) } ?? ink(Ink.line, 0.35), 1.8)
        stroke(Boat.hull, boat.map { tone($0[2]) } ?? ink(Ink.line), 2.4)
    }

    /// The water in front; it stops where the sand rises out of it.
    func sea() {
        var crest: [(CGFloat, CGFloat)] = []
        for x in stride(from: CGFloat(0), through: width + 6, by: 6) {
            let y = water + amp * sin(x / 28)
            if bed(x) < y { break }
            crest.append((x, y))
        }
        guard let end = crest.last?.0 else { return }
        var under: [(CGFloat, CGFloat)] = []
        for x in stride(from: end + 6, through: 0, by: -6) {
            under.append((x, Swift.max(bed(x), water - 3)))
        }
        c.saveGState()
        c.addPath(shape(crest + under))
        c.clip()
        fade(ink(Ink.front, 0.42), ink(Ink.front, 0.78), water - 6, 250)
        c.restoreGState()
        stroke(shape(crest, closed: false), ink(Ink.foam, 0.75), 2)
    }

    /// Arrows under the surface, the way the debt is going.
    func current() {
        guard abs(drift) > 0.05 else { return }
        let d: CGFloat = drift > 0 ? 1 : -1
        let span = Swift.max(60, shore + 40)
        for i in 0..<8 {
            let x = CGFloat(i) * span / 8
            let y = water + 18 + CGFloat(i * 29 % 4) * 15
            if x < 12 || y >= bed(x) - 8 || y >= 252 { continue }
            let head = shape([(x - 4 * d, y - 4), (x, y), (x - 4 * d, y + 4)], closed: false)
            stroke(head, ink(Ink.foam, 0.7), 2.4)
            stroke(shape([(x - 10 * d, y), (x - 2 * d, y)], closed: false), ink(Ink.foam, 0.7), 2.4)
        }
    }
}

/// The folded paper boat, in Kira's frame.
private enum Boat {
    static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 32 + x * 0.92, y: 63 + y * 0.92) }

    static let hull: CGPath = {
        let p = CGMutablePath()
        p.move(to: pt(-62, -17))
        p.addLine(to: pt(-24, -8))
        p.addQuadCurve(to: pt(24, -8), control: pt(0, -4))
        p.addLine(to: pt(62, -17))
        p.addLine(to: pt(38, 17))
        p.addQuadCurve(to: pt(32, 20), control: pt(36, 20))
        p.addLine(to: pt(-32, 20))
        p.addQuadCurve(to: pt(-38, 17), control: pt(-36, 20))
        p.closeSubpath()
        return p
    }()

    static let inside: CGPath = {
        let p = CGMutablePath()
        p.move(to: pt(-62, -17))
        p.addQuadCurve(to: pt(62, -17), control: pt(0, -32))
        p.addQuadCurve(to: pt(-62, -17), control: pt(0, -2))
        p.closeSubpath()
        return p
    }()

    static let creases: CGPath = {
        let p = CGMutablePath()
        p.move(to: pt(-62, -17))
        p.addLine(to: pt(-30, 20))
        p.move(to: pt(62, -17))
        p.addLine(to: pt(30, 20))
        return p
    }()

    static let band = CGRect(
        x: pt(-52, 0).x, y: pt(0, -4).y, width: 104 * 0.92, height: 9 * 0.92)
}

/// Kira's moods, from lib/kira/kira_art.g.dart (the paths are copied as they
/// are there).
private struct Kira {
    let s: Scene
    init(_ s: Scene) { self.s = s }

    func line(_ d: String, _ color: UInt32 = Ink.face, _ w: CGFloat = 2.2) {
        s.stroke(SVG.path(d), ink(color), w)
    }

    func draw(_ mood: String) {
        let paper = SVG.path(
            "M12 5h40a5 5 0 0 1 5 5v55l-5.6-3.6-5.6 3.6-5.6-3.6-5.6 3.6-5.6-3.6-5.6 3.6-5.6-3.6L7 65V10a5 5 0 0 1 5-5z")
        s.fill(paper, ink(Ink.paper))
        s.stroke(paper, ink(Ink.brand), 2.2)
        s.stroke(SVG.path("M17 16h22M17 23h14"), ink(Ink.brand, 0.45), 2.2)
        s.oval(19, 45, 3, 3, ink(Ink.brand, 0.28))
        s.oval(45, 45, 3, 3, ink(Ink.brand, 0.28))
        switch mood {
        case "proud":
            line("M20.5 39q3.5-4 7 0M36.5 39q3.5-4 7 0")
            s.fill(SVG.path("M26 44q6 7 12 0z"), ink(Ink.face))
            line("M26 44q6 7 12 0z")
            line("M57 30l6-8", Ink.brand, 2.4)
            s.fill(SVG.path("M58 6l2 5 5 1-5 2-2 5-2-5-5-2 5-1z"), ink(Ink.gold))
        case "sleepy":
            line("M20.5 38h7M36.5 38h7")
            line("M29 46h6")
            line("M52.6 5.2h3.8l-3.8 4.6h3.8", Ink.muted, 1.3)
            line("M58.5 -1.8h2.9l-2.9 3.6h2.9", Ink.muted, 1.1)
        case "worried":
            line("M20 33.5l7-3M44 33.5l-7-3")
            eyes()
            line("M26 47q3-3 6 0t6 0")
            s.fill(SVG.path("M50 22q3 4 0 6q-3-2 0-6z"), ink(Ink.drop))
        case "party":
            s.fill(SVG.path("M24 6l8-18 8 18z"), ink(Ink.brand, 0.9))
            s.oval(32, -12, 2.6, 2.6, ink(Ink.gold))
            line("M20.5 39q3.5-4 7 0M36.5 39q3.5-4 7 0")
            s.fill(SVG.path("M26 44q6 9 12 0z"), ink(Ink.face))
            line("M7 32l-6-9M57 32l6-9", Ink.brand, 2.4)
            s.box(CGRect(x: 2, y: 0, width: 4, height: 6), ink(Ink.brand))
            s.oval(60, 4, 2.4, 2.4, ink(Ink.sage))
            s.box(CGRect(x: 54, y: -6, width: 4, height: 6), ink(Ink.gold))
            s.oval(8, -8, 2.4, 2.4, ink(Ink.gold))
        default:
            eyes()
            line("M27 45q5 5 10 0")
        }
    }

    func eyes() {
        s.oval(24, 38, 2.8, 2.8, ink(Ink.face))
        s.oval(40, 38, 2.8, 2.8, ink(Ink.face))
    }
}

/// Just enough SVG path for Kira: M L H V C Q T A Z, and A only as the
/// quarter circles of the paper's corners.
private enum SVG {
    static func path(_ d: String) -> CGPath {
        let out = CGMutablePath()
        var numbers: [CGFloat] = [], command: Character = " ", token = ""
        var at = CGPoint.zero, start = CGPoint.zero, control = CGPoint.zero

        func flushNumber() {
            if let v = Double(token) { numbers.append(CGFloat(v)) }
            token = ""
        }

        func run() {
            let relative = command.isLowercase
            func take(_ n: Int) -> [CGFloat]? {
                guard numbers.count >= n else { return nil }
                defer { numbers.removeFirst(n) }
                return Array(numbers.prefix(n))
            }
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                relative ? CGPoint(x: at.x + x, y: at.y + y) : CGPoint(x: x, y: y)
            }
            var first = true
            loop: while true {
                switch Character(command.lowercased()) {
                case "m":
                    guard let v = take(2) else { break loop }
                    at = point(v[0], v[1])
                    if first { out.move(to: at); start = at } else { out.addLine(to: at) }
                case "l":
                    guard let v = take(2) else { break loop }
                    at = point(v[0], v[1])
                    out.addLine(to: at)
                case "h":
                    guard let v = take(1) else { break loop }
                    at.x = relative ? at.x + v[0] : v[0]
                    out.addLine(to: at)
                case "v":
                    guard let v = take(1) else { break loop }
                    at.y = relative ? at.y + v[0] : v[0]
                    out.addLine(to: at)
                case "c":
                    guard let v = take(6) else { break loop }
                    let a = point(v[0], v[1]), b = point(v[2], v[3])
                    at = point(v[4], v[5])
                    out.addCurve(to: at, control1: a, control2: b)
                case "q":
                    guard let v = take(4) else { break loop }
                    control = point(v[0], v[1])
                    at = point(v[2], v[3])
                    out.addQuadCurve(to: at, control: control)
                case "t":
                    guard let v = take(2) else { break loop }
                    control = CGPoint(x: 2 * at.x - control.x, y: 2 * at.y - control.y)
                    at = point(v[0], v[1])
                    out.addQuadCurve(to: at, control: control)
                case "a":
                    guard let v = take(7) else { break loop }
                    let to = point(v[5], v[6])
                    let corner = (to.x - at.x) * (to.y - at.y) > 0
                        ? CGPoint(x: to.x, y: at.y) : CGPoint(x: at.x, y: to.y)
                    let r: CGFloat = 0.5523
                    out.addCurve(
                        to: to,
                        control1: CGPoint(x: at.x + (corner.x - at.x) * r, y: at.y + (corner.y - at.y) * r),
                        control2: CGPoint(x: to.x + (corner.x - to.x) * r, y: to.y + (corner.y - to.y) * r))
                    at = to
                case "z":
                    if first { out.closeSubpath(); at = start }
                    break loop
                default:
                    break loop
                }
                first = false
            }
            numbers = []
        }

        for ch in d {
            if ch.isLetter {
                flushNumber()
                run()
                command = ch
            } else if ch == "-" {
                flushNumber()
                token = "-"
            } else if ch == " " || ch == "," {
                flushNumber()
            } else {
                token.append(ch)
            }
        }
        flushNumber()
        run()
        return out
    }
}
