import SwiftUI

/// Ornament built from geometry, the way it is made on paper: a tiling of octagons and squares, two straps leaving the
/// middle of every side at the same angle, and each strap passing over and under the ones it meets.
struct Strapwork {
    struct Piece { let start: CGPoint, bend: CGPoint, end: CGPoint }
    struct Star { let center: CGPoint, points: [CGPoint] }
    private(set) var straps = Path()
    private(set) var stars: [Star] = []
    private(set) var squares: [Star] = []
    /// Where a strap runs on top of another: the point and the direction it leaves in.
    private(set) var over: [(point: CGPoint, angle: CGFloat)] = []

    init(size: CGSize, side: CGFloat, angle: CGFloat, origin: CGPoint) {
        let step = side * (1 + 2.squareRoot())
        var pieces: [Piece] = []
        func star(_ center: CGPoint, _ n: Int, _ turn: CGFloat) -> Star {
            let radius = side / 2 / tan(.pi / CGFloat(n)), half = CGFloat.pi / CGFloat(n)
            let reach = radius * cos(angle) / cos(half - angle)
            func point(_ a: CGFloat, _ r: CGFloat) -> CGPoint { CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a)) }
            var points: [CGPoint] = []
            for i in 0..<n {
                let a = turn + 2 * half * CGFloat(i)
                let piece = Piece(start: point(a, radius), bend: point(a + half, reach), end: point(a + 2 * half, radius))
                pieces.append(piece)
                points += [piece.start, piece.bend]
            }
            return Star(center: center, points: points)
        }
        let columns = Int(size.width / step) + 2, rows = Int(size.height / step) + 2
        for i in -1...columns {
            for j in -1...rows {
                let center = CGPoint(x: origin.x + CGFloat(i) * step, y: origin.y + CGFloat(j) * step)
                stars.append(star(center, 8, 0))
                squares.append(star(CGPoint(x: center.x + step / 2, y: center.y + step / 2), 4, .pi / 4))
            }
        }
        for piece in pieces { straps.move(to: piece.start); straps.addLine(to: piece.bend); straps.addLine(to: piece.end) }
        over = Self.crossings(pieces)
    }

    /// Alternates over and under along every strap, starting anywhere and carrying the choice across each crossing.
    private static func crossings(_ pieces: [Piece]) -> [(point: CGPoint, angle: CGFloat)] {
        struct Key: Hashable { let x: Int, y: Int }
        func key(_ p: CGPoint) -> Key { Key(x: Int((p.x * 50).rounded()), y: Int((p.y * 50).rounded())) }
        // An end is a piece and which of its two ends: 2 * piece, or 2 * piece + 1.
        func point(_ end: Int) -> CGPoint { end % 2 == 0 ? pieces[end / 2].start : pieces[end / 2].end }
        func angle(_ end: Int) -> CGFloat { let p = point(end), b = pieces[end / 2].bend; return atan2(b.y - p.y, b.x - p.x) }
        var meeting: [Key: [Int]] = [:]
        for end in 0..<(pieces.count * 2) { meeting[key(point(end)), default: []].append(end) }
        var top = [Bool?](repeating: nil, count: pieces.count * 2)
        for first in stride(from: 0, to: top.count, by: 2) where top[first] == nil {
            var waiting = [(first, true)]
            while let (end, isTop) = waiting.popLast() {
                guard top[end] == nil else { continue }
                top[end] = isTop
                waiting.append((end ^ 1, !isTop))
                let own = angle(end)
                for other in meeting[key(point(end))] ?? [] where other != end {
                    let turn = abs((angle(other) - own).truncatingRemainder(dividingBy: 2 * .pi))
                    waiting.append((other, abs(turn - .pi) < 0.05 ? isTop : !isTop)) // straight ahead is the same strap
                }
            }
        }
        return top.indices.filter { top[$0] == true }.map { (point($0), angle($0)) }
    }

    func draw(_ context: GraphicsContext, band: CGFloat, gap: CGFloat, gold: Color, ground: Color) {
        let plain = StrokeStyle(lineWidth: band, miterLimit: 8)
        context.stroke(straps, with: .color(gold), style: plain)
        let reach = band * 1.15 + gap
        var bed = Path(), strap = Path()
        for (p, a) in over {
            let d = CGPoint(x: cos(a), y: sin(a))
            bed.move(to: p); bed.addLine(to: CGPoint(x: p.x + d.x * reach, y: p.y + d.y * reach))
            strap.move(to: CGPoint(x: p.x - d.x * 0.2, y: p.y - d.y * 0.2))
            strap.addLine(to: CGPoint(x: p.x + d.x * (reach + 0.3), y: p.y + d.y * (reach + 0.3)))
        }
        context.stroke(bed, with: .color(ground), lineWidth: band + gap * 2)
        context.stroke(strap, with: .color(gold), style: plain)
    }

    static func outline(_ stars: [Star]) -> Path {
        Path { path in for star in stars { path.addLines(star.points); path.closeSubpath() } }
    }
}

enum Ornament {
    /// The edge of a rosette.
    static func scallop(center: CGPoint, radius: CGFloat, petals: Int, depth: CGFloat, turn: CGFloat = 0) -> Path {
        func point(_ a: CGFloat, _ r: CGFloat) -> CGPoint { CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a)) }
        let step = 2 * CGFloat.pi / CGFloat(petals)
        return Path { path in
            path.move(to: point(turn, radius))
            for i in 0..<petals {
                let a = turn + CGFloat(i) * step
                path.addQuadCurve(to: point(a + step, radius), control: point(a + step / 2, radius + depth * 2))
            }
            path.closeSubpath()
        }
    }

    /// Two squares turned against each other: the star that marks parts of the Quran in many mushafs.
    static func eightPointStar(center: CGPoint, radius: CGFloat) -> Path {
        let inner = radius * cos(.pi / 4) / cos(.pi / 8)
        return Path { path in
            path.addLines((0..<16).map { i in
                let a = CGFloat(i) * .pi / 8, r = i % 2 == 0 ? radius : inner
                return CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
            })
            path.closeSubpath()
        }
    }

    /// A long cartouche whose ends are drawn as three lobes.
    static func cartouche(_ box: CGRect) -> Path {
        let l = box.minX, t = box.minY, w = box.width, h = box.height, m = box.midY, r = h * 0.27, k = h / 2
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        return Path { path in
            path.move(to: p(l + k * 1.25, t))
            path.addLine(to: p(l + w - k * 1.25, t))
            path.addCurve(to: p(l + w - k * 0.8, t + r * 0.95), control1: p(l + w - k * 0.95, t), control2: p(l + w - k * 0.82, t + r * 0.35))
            path.addCurve(to: p(l + w, m), control1: p(l + w - k * 0.45, t + r * 0.8), control2: p(l + w - k * 0.28, m - r * 0.55))
            path.addCurve(to: p(l + w - k * 0.8, t + h - r * 0.95), control1: p(l + w - k * 0.28, m + r * 0.55), control2: p(l + w - k * 0.45, t + h - r * 0.8))
            path.addCurve(to: p(l + w - k * 1.25, t + h), control1: p(l + w - k * 0.82, t + h - r * 0.35), control2: p(l + w - k * 0.95, t + h))
            path.addLine(to: p(l + k * 1.25, t + h))
            path.addCurve(to: p(l + k * 0.8, t + h - r * 0.95), control1: p(l + k * 0.95, t + h), control2: p(l + k * 0.82, t + h - r * 0.35))
            path.addCurve(to: p(l, m), control1: p(l + k * 0.45, t + h - r * 0.8), control2: p(l + k * 0.28, m + r * 0.55))
            path.addCurve(to: p(l + k * 0.8, t + r * 0.95), control1: p(l + k * 0.28, m - r * 0.55), control2: p(l + k * 0.45, t + r * 0.8))
            path.addCurve(to: p(l + k * 1.25, t), control1: p(l + k * 0.82, t + r * 0.35), control2: p(l + k * 0.95, t))
            path.closeSubpath()
        }
    }

    /// Kept by width and height, since a CGSize can't be a key before iOS 18.
    private static var fields: [[CGFloat]: Strapwork] = [:]

    /// The panel that opens a surah: strapwork, gold rules and a cartouche with the surah's name in Kufic letters.
    @MainActor static func panel(_ context: GraphicsContext, box: CGRect, title: InkWord, theme: Theme) {
        context.stroke(Path(box.insetBy(dx: -3.2, dy: -3.2)), with: .color(theme.gold.color), lineWidth: 0.6)
        context.fill(Path(box), with: .color(theme.leaf.color))
        let inner = box.insetBy(dx: 1.8, dy: 1.8), w = inner.width, h = inner.height
        var c = context
        c.translateBy(x: inner.minX, y: inner.minY)
        c.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: h)))
        c.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(theme.lapis.color))
        // The stars repeat a whole number of times, two rows high, so that the frame cuts none of them anywhere but in the middle.
        let step = w / (w / (h / 2)).rounded()
        let field = fields[[w, h]] ?? Strapwork(size: inner.size, side: step / (1 + 2.squareRoot()), angle: .pi * 3 / 8, origin: CGPoint(x: 0, y: h / 2))
        fields[[w, h]] = field
        c.fill(Strapwork.outline(field.stars), with: .color(theme.deepLapis.color))
        c.fill(Strapwork.outline(field.squares), with: .color(theme.red.color))
        field.draw(c, band: 1.05, gap: 0.6, gold: theme.leaf.color, ground: theme.deepLapis.color)
        for star in field.stars { c.fill(scallop(center: star.center, radius: 1.5, petals: 8, depth: 0.7), with: .color(theme.paleLeaf.color)) }
        // The cartouche runs from frame to frame, with its points on the axis of a star.
        let label = CGRect(x: step * 2.5, y: -1.2, width: w - step * 5, height: h + 2.4)
        c.fill(cartouche(label.insetBy(dx: -4, dy: -3)), with: .color(theme.deepLapis.color))
        c.fill(cartouche(label.insetBy(dx: -2, dy: -1.4)), with: .color(theme.leaf.color))
        c.fill(cartouche(label), with: .color(theme.lapis.color))
        c.stroke(cartouche(CGRect(x: label.minX + 4.4, y: 3.4, width: label.width - 8.8, height: h - 6.8)), with: .color(theme.leaf.color.opacity(0.55)), lineWidth: 0.5)
        let size = min(31, 34 / title.box.height, (label.width - h) / title.box.width)
        title.fill(c, left: w / 2 - title.box.midX * size, baseline: h / 2 - title.box.midY * size, size: size, with: .color(theme.paleLeaf.color))
    }

    /// A medallion on a field of strapwork, with a name in Kufic letters.
    @MainActor static func medallion(_ context: GraphicsContext, side: CGFloat, name: InkWord) {
        let theme = Theme.light, base = theme.deepLapis, dim = 0.72, step = side / 6, c = side / 2, center = CGPoint(x: c, y: c), r = side * 0.405
        func circle(_ point: CGPoint, _ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)) }
        context.fill(Path(CGRect(x: 0, y: 0, width: side, height: side)), with: .color(base.mixed(with: theme.lapis, dim).color))
        let origin = c.truncatingRemainder(dividingBy: step)
        let field = Strapwork(size: CGSize(width: side, height: side), side: step / (1 + 2.squareRoot()), angle: .pi * 3 / 8, origin: CGPoint(x: origin, y: origin))
        context.fill(Strapwork.outline(field.stars), with: .color(base.color))
        context.fill(Strapwork.outline(field.squares), with: .color(base.mixed(with: theme.red, dim).color))
        field.draw(context, band: step * 0.042, gap: step * 0.024, gold: base.mixed(with: theme.leaf, dim).color, ground: base.color)
        for star in field.stars {
            context.fill(scallop(center: star.center, radius: step * 0.06, petals: 8, depth: step * 0.028), with: .color(base.mixed(with: theme.paleLeaf, dim).color))
        }
        context.fill(scallop(center: center, radius: r * 0.985, petals: 16, depth: r * 0.055, turn: .pi / 16), with: .color(base.color))
        context.fill(scallop(center: center, radius: r * 0.94, petals: 16, depth: r * 0.05, turn: .pi / 16), with: .color(theme.leaf.color))
        for i in 0..<16 {
            let a = CGFloat(i) * .pi / 8
            context.fill(circle(CGPoint(x: c + r * 0.925 * cos(a), y: c + r * 0.925 * sin(a)), r * 0.03), with: .color(base.color))
        }
        context.fill(circle(center, r * 0.855), with: .color(theme.gold.color))
        context.fill(circle(center, r * 0.84), with: .color(theme.lapis.color))
        context.stroke(circle(center, r * 0.8), with: .color(theme.leaf.color.opacity(0.7)), lineWidth: r * 0.006)
        for y in [c - r * 0.52, c + r * 0.52] {
            context.fill(eightPointStar(center: CGPoint(x: c, y: y), radius: r * 0.085), with: .color(theme.leaf.color))
            context.fill(circle(CGPoint(x: c, y: y), r * 0.029), with: .color(theme.lapis.color))
            for d in [-1, 1] as [CGFloat] {
                let line = Path { $0.move(to: CGPoint(x: c + d * r * 0.14, y: y)); $0.addLine(to: CGPoint(x: c + d * r * 0.42, y: y)) }
                context.stroke(line, with: .color(theme.leaf.color), style: StrokeStyle(lineWidth: r * 0.012, lineCap: .round))
            }
        }
        let size = min(r * 1.2 / name.box.width, r * 0.52 / name.box.height)
        name.fill(context, left: c - name.box.midX * size, baseline: c - name.box.midY * size, size: size, with: .color(theme.paleLeaf.color))
    }

    /// The rosette that closes an ayah. Its colors are mixed with the paper, not made see-through, so that a dimmed one
    /// keeps its drawing. The middle stays open.
    static func rosette(_ context: GraphicsContext, center: CGPoint, radius r: CGFloat, theme: Theme, strength: Double = 1) {
        let edge = scallop(center: center, radius: r * 0.84, petals: 12, depth: r * 0.115, turn: .pi / 12)
        let disc = Path(ellipseIn: CGRect(x: center.x - r * 0.73, y: center.y - r * 0.73, width: r * 1.46, height: r * 1.46))
        var band = edge
        band.addPath(disc)
        context.fill(band, with: .color(theme.ink(theme.leaf, strength)), style: FillStyle(eoFill: true))
        context.stroke(edge, with: .color(theme.ink(theme.gold, strength)), lineWidth: r * 0.05)
        let dots = Path { path in
            for i in 0..<12 {
                let a = CGFloat(i) * .pi / 6 + .pi / 6
                path.addEllipse(in: CGRect(x: center.x + r * 0.845 * cos(a) - r * 0.055, y: center.y + r * 0.845 * sin(a) - r * 0.055, width: r * 0.11, height: r * 0.11))
            }
        }
        context.fill(dots, with: .color(theme.ink(theme.isDark ? theme.red : theme.lapis, strength)))
        context.stroke(disc, with: .color(theme.ink(theme.gold, strength)), lineWidth: r * 0.05)
    }
}
