import Foundation

/// Where every word goes. Distances are in points; across a column they are measured from its right edge or its
/// middle, towards the left, because that is the way the text runs. Nothing here draws or knows about the screen.
enum LineBreaker {
    /// How far the letters of a line may be drawn narrower or wider. Too little to be seen, and enough to even out the spaces.
    static let give: CGFloat = 0.035

    /// What a line does with its slack: the letters take up to half of it, the rest goes to the spaces, in units of a space.
    static func settle(_ slack: CGFloat, letters: CGFloat, units: CGFloat, space: CGFloat) -> (stretch: CGFloat, looseness: CGFloat) {
        let taken = max(-give * letters, min(give * letters, slack * 0.5))
        return (1 + taken / letters, (slack - taken) / max(1, units) / space)
    }

    /// Full lines for a mushaf page, chosen together so that no line is much looser or tighter than the one above it.
    /// `stretch` says how much of a line's slack goes to the room inside a box, where an ayah mark stands. Spaces may shrink
    /// by a quarter.
    static func justified(_ widths: [CGFloat], letters: [CGFloat], stretch: [CGFloat], space: CGFloat, width: CGFloat) -> (lines: [Range<Int>], cost: Double) {
        struct Line { let cost: Double, looseness: Double?; let start: Int, before: Int }
        let n = widths.count
        guard n > 0 else { return ([], 0) }
        // For every place in the text, the lines that can end there.
        var endings = [[Line]](repeating: [], count: n + 1)
        endings[0] = [Line(cost: 0, looseness: nil, start: 0, before: 0)]
        for i in 0..<n where !endings[i].isEmpty {
            var w = -space, ink: CGFloat = 0, units: CGFloat = -1
            for j in i..<n {
                w += widths[j] + space
                ink += letters[j]
                units += 1 + stretch[j]
                let ratio = Double(settle(width - w, letters: ink, units: units, space: space).looseness), isLast = j == n - 1
                if ratio < (isLast ? -0.001 : -0.25), j > i { break }
                let own: Double
                if isLast { own = j == i && n > 1 ? 12 : 0.035 * clamp(ratio) }
                else { own = 1 + (ratio > 0 ? pow(ratio / 1.1, 3) * 8 : ratio * ratio * 8) }
                var before = 0, low = Double.infinity
                for (k, line) in endings[i].enumerated() {
                    let step = isLast ? 0 : line.looseness.map { ratio - $0 } ?? 0, cost = line.cost + 6 * min(1.5, step * step)
                    if cost < low { low = cost; before = k }
                }
                endings[j + 1].append(Line(cost: low + own, looseness: ratio, start: i, before: before))
            }
        }
        var at = 0
        for (k, line) in endings[n].enumerated() where line.cost < endings[n][at].cost { at = k }
        let cost = endings[n][at].cost
        var lines: [Range<Int>] = [], end = n
        while end > 0 { let line = endings[end][at]; lines.append(line.start..<end); at = line.before; end = line.start }
        return (lines.reversed(), cost)
    }

    /// As few lines as fit, all of about the same length.
    static func balanced(_ widths: [CGFloat], space: CGFloat, width: CGFloat) -> [Range<Int>] {
        guard var low = widths.max() else { return [] }
        func lines(_ limit: CGFloat) -> [Range<Int>] {
            var result = [0..<1], w = widths[0]
            for i in widths.indices.dropFirst() {
                if w + space + widths[i] > limit + 0.01 { result.append(i..<(i + 1)); w = widths[i] }
                else { w += space + widths[i]; result[result.count - 1] = result[result.count - 1].lowerBound..<(i + 1) }
            }
            return result
        }
        var high = max(width, low)
        let need = lines(high).count
        for _ in 0..<24 where high - low > 0.25 {
            let middle = (low + high) / 2
            if lines(middle).count <= need { high = middle } else { low = middle }
        }
        return lines(high)
    }
}

/// A surah set like a page of a mushaf: the ayahs run on, each closed by its number, lines are full and the last one is centred.
struct PageLayout {
    /// `stretch` is how much wider than usual the letters are drawn.
    struct Word { let ayah: Int, index: Int, line: Int; let right: CGFloat, width: CGFloat, baseline: CGFloat, stretch: CGFloat }
    struct Mark { let ayah: Int, line: Int; let center: CGFloat, y: CGFloat, diameter: CGFloat }
    let size: CGFloat
    let words: [Word]
    let marks: [Mark]
    let lineCount: Int
    let height: CGFloat
    static let pitch: CGFloat = 2.04
    /// The size of an ayah mark and the room on either side of it, in parts of the type size.
    private static let markSize: CGFloat = 0.98, markRoom: CGFloat = 0.27

    /// `verses` holds the width of each word for type of one point. Of the sizes, the one that gives the most even lines is used.
    init(verses: [[CGFloat]], width: CGFloat, sizes: [CGFloat]) {
        struct Item { let ayah: Int, index: Int, isLast: Bool, width: CGFloat }
        let items = verses.enumerated().flatMap { a, words in
            words.enumerated().map { Item(ayah: a, index: $0.offset, isLast: $0.offset == words.count - 1, width: $0.element) }
        }
        // Around an ayah mark a line gives and takes a little more than between two words.
        let stretch = items.map { $0.isLast ? 0.8 : 0 as CGFloat }
        var choice: (size: CGFloat, letters: [CGFloat], boxes: [CGFloat], lines: [Range<Int>], score: Double)?
        for size in sizes {
            let letters = items.map { $0.width * size }
            let boxes = items.indices.map { letters[$0] + (items[$0].isLast ? size * (2 * Self.markRoom + Self.markSize - 0.2) : 0) }
            let (lines, cost) = LineBreaker.justified(boxes, letters: letters, stretch: stretch, space: size * 0.2, width: width)
            let score = cost / Double(max(1, lines.count)) - Double(size) * 0.012
            if choice.map({ score < $0.score }) ?? true { choice = (size, letters, boxes, lines, score) }
        }
        let (size, letters, boxes, lines, _) = choice ?? (sizes[0], [], [], [], 0)
        let mark = size * Self.markSize, space = size * 0.2, step = Self.pitch * size
        var words: [Word] = [], marks: [Mark] = []
        words.reserveCapacity(items.count)
        for (number, line) in lines.enumerated() {
            let gaps = CGFloat(line.count - 1), units = gaps + stretch[line].reduce(0, +)
            let slack = width - boxes[line].reduce(0, +) - gaps * space, y = CGFloat(number + 1) * step
            let (wide, loose) = LineBreaker.settle(slack, letters: letters[line].reduce(0, +), units: units, space: space)
            let isFull = number < lines.count - 1 && units > 0 && loose * space < size * 0.9
            let unit = isFull ? loose * space : 0, stretched = isFull ? wide : 1
            var right = isFull ? 0 : slack / 2
            for i in line {
                let item = items[i], w = letters[i] * stretched
                words.append(Word(ayah: item.ayah, index: item.index, line: number, right: right, width: w, baseline: y, stretch: stretched))
                if item.isLast { marks.append(Mark(ayah: item.ayah, line: number, center: right + w + Self.markRoom * size + unit * 0.9 + mark / 2, y: y - size * 0.3, diameter: mark)) }
                right += boxes[i] + w - letters[i] + space + unit * (1 + stretch[i])
            }
        }
        self.size = size
        self.words = words
        self.marks = marks
        lineCount = lines.count
        height = CGFloat(lines.count) * step
    }
}

/// One ayah in its two states: at rest between its neighbours, and open, with a hint under each word. Both keep the
/// same line breaks, so the words only glide apart and never jump to another line.
struct AyahBlock {
    struct Word { let line: Int; let center: CGFloat, width: CGFloat, baseline: CGFloat, restCenter: CGFloat, restBaseline: CGFloat }
    struct Mark { let center: CGFloat, y: CGFloat, diameter: CGFloat, restCenter: CGFloat, restY: CGFloat, restDiameter: CGFloat }
    /// Width and ink of a word for type of one point; `top` and `bottom` are measured down from the baseline.
    struct Metric { let width: CGFloat, top: CGFloat, bottom: CGFloat }
    let size: CGFloat, restSize: CGFloat
    let words: [Word]
    let mark: Mark
    let lineCount: Int
    let above: CGFloat, below: CGFloat, step: CGFloat
    let height: CGFloat, restHeight: CGFloat
    var hintBaseline: CGFloat { below + 20 }

    static func size(count: Int, width: CGFloat) -> CGFloat {
        let base: CGFloat = count > 40 ? 30 : count > 20 ? 33 : count > 12 ? 37 : count > 6 ? 42 : count > 4 ? 46 : count > 2 ? 52 : 58
        return min(base * min(1.12, width / 354), width / 4.6)
    }

    /// `hints` holds the widths of the hints, or nothing when they are switched off.
    init(words: [Metric], hints: [CGFloat]?, width: CGFloat, scale: CGFloat = 1) {
        // A little smaller is better than one line more.
        let base = Self.size(count: words.count, width: width) * scale
        var best: AyahBlock?
        for factor in [1, 0.95, 0.9, 0.86] as [CGFloat] {
            let block = AyahBlock(words: words, hints: hints, width: width, size: base * factor)
            if best.map({ block.lineCount < $0.lineCount }) ?? true { best = block }
        }
        self = best!
    }

    private init(words metrics: [Metric], hints: [CGFloat]?, width: CGFloat, size wanted: CGFloat) {
        let widest = metrics.map(\.width).max() ?? 1
        size = min(wanted, width / widest)
        let size = size, diameter = min(36, size * 0.8), tail = diameter + size * 0.3, last = metrics.count - 1
        let cells = metrics.indices.map { max(metrics[$0].width * size, (hints?[$0] ?? 0) + 2) + ($0 == last ? tail : 0) }
        let space = max(size * 0.2, hints == nil ? 0 : 9)
        let lines = LineBreaker.balanced(cells, space: space, width: width)
        above = -(metrics.map(\.top).min() ?? 0) * size
        below = max(metrics.map(\.bottom).max() ?? 0, 0.42) * size
        step = above + below + (hints == nil ? 10 : 33) + size * 0.08
        restSize = max(23, min(29, size * 0.6))
        let rest = restSize, restDiameter = rest * 0.92, restSpace = rest * 0.21, restStep = rest * 2.02
        var words: [Word] = [], mark: Mark?
        for (number, line) in lines.enumerated() {
            let gaps = CGFloat(line.count - 1), hasMark = line.upperBound == metrics.count
            let open = cells[line].reduce(0, +) + gaps * space
            let shut = line.reduce(0) { $0 + metrics[$1].width * rest } + gaps * restSpace + (hasMark ? restDiameter + restSpace * 1.3 : 0)
            var x = -open / 2, restX = -shut / 2
            let y = above + CGFloat(number) * step, restY = rest * 1.25 + CGFloat(number) * restStep
            for i in line {
                let cell = cells[i] - (i == last ? tail : 0), w = metrics[i].width
                words.append(Word(line: number, center: x + cell / 2, width: w * size, baseline: y, restCenter: restX + w * rest / 2, restBaseline: restY))
                if i == last {
                    mark = Mark(center: x + cell + size * 0.3 + diameter / 2, y: y - size * 0.29, diameter: diameter,
                                restCenter: restX + w * rest + restSpace * 1.3 + restDiameter / 2, restY: restY - rest * 0.3, restDiameter: restDiameter)
                }
                x += cells[i] + space
                restX += w * rest + restSpace
            }
        }
        self.words = words
        self.mark = mark ?? Mark(center: 0, y: 0, diameter: 0, restCenter: 0, restY: 0, restDiameter: 0)
        lineCount = lines.count
        height = above + CGFloat(lines.count - 1) * step + below + (hints == nil ? 4 : 27)
        restHeight = rest * 1.25 + CGFloat(lines.count - 1) * restStep + rest * 0.6
    }
}

/// A spring that never overshoots, moved on exactly for any length of time.
struct Glide {
    private(set) var value: Double
    private var speed = 0.0
    var target: Double
    let stiffness: Double

    init(_ value: Double, _ stiffness: Double) { self.value = value; target = value; self.stiffness = stiffness }

    var isStill: Bool { value == target && speed == 0 }

    mutating func advance(_ time: Double) {
        guard !isStill else { return }
        let distance = value - target, fade = exp(-stiffness * time), push = speed + stiffness * distance
        value = target + (distance + push * time) * fade
        speed = (speed - stiffness * push * time) * fade
        if abs(value - target) < 1e-4, abs(speed) < 1e-3 { value = target; speed = 0 }
    }

    mutating func jump(_ value: Double) { self.value = value; target = value; speed = 0 }
}

func clamp(_ value: Double, _ low: Double = 0, _ high: Double = 1) -> Double { min(high, max(low, value)) }
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func eased(_ t: Double) -> Double { let t = clamp(t); return t * t * (3 - 2 * t) }
