import CoreText
import SwiftUI

/// Letters as shapes. A word is shaped once by Core Text, with all its joins and signs, and can then be filled at any
/// size, in any color and part by part. Shapes are kept for type of one point, with the baseline at zero and down positive.
struct InkWord {
    let all: Path
    /// The letters of each tajwid family, and the plain ones. Empty when nothing is marked.
    let parts: [(family: TajwidFamily?, path: Path)]
    let width: CGFloat
    let box: CGRect

    func fill(_ context: GraphicsContext, left: CGFloat, baseline: CGFloat, size: CGFloat, with shading: GraphicsContext.Shading) {
        var c = context
        c.translateBy(x: left, y: baseline)
        c.scaleBy(x: size, y: size)
        c.fill(all, with: shading)
    }
}

final class InkFont {
    static let quran = InkFont("AmiriQuran-Regular"), kufi = InkFont("AyahLoopKufi-Medium"), hint = InkFont("AyahLoopSerif-Italic")
    private static let unit: CGFloat = 1000
    let name: String
    private let font: CTFont
    private var words: [String: InkWord] = [:]
    private var widths: [String: CGFloat] = [:]
    private let lock = NSLock()

    init(_ name: String) {
        self.name = name
        font = CTFontCreateWithName(name as CFString, Self.unit, nil)
    }

    private func line(_ text: String) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
    }

    /// The width of a word for type of one point.
    func width(_ text: String) -> CGFloat {
        lock.lock(); defer { lock.unlock() }
        if let width = widths[text] { return width }
        let width = CTLineGetTypographicBounds(line(text), nil, nil, nil) / Self.unit
        widths[text] = width
        return width
    }

    func word(_ text: String, marks: [ReadingWord.Mark] = []) -> InkWord {
        let key = marks.isEmpty ? text : text + marks.map { "|\($0.offset),\($0.length),\($0.rule.rawValue)" }.joined()
        lock.lock(); defer { lock.unlock() }
        if let word = words[key] { return word }
        if words.count > 4000 { words.removeAll() }
        let word = shape(text, marks)
        words[key] = word
        return word
    }

    private func shape(_ text: String, _ marks: [ReadingWord.Mark]) -> InkWord {
        var families: [Int: TajwidFamily] = [:]
        for mark in marks { for i in mark.offset..<(mark.offset + mark.length) { families[i] = mark.rule.family } }
        let all = CGMutablePath()
        var groups: [(family: TajwidFamily?, path: CGMutablePath)] = []
        let line = line(text), scale = 1 / Self.unit
        glyphs(in: line) { glyph, font, position, index in
            var place = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: position.x * scale, ty: -position.y * scale)
            guard let outline = CTFontCreatePathForGlyph(font, glyph, &place) else { return }
            all.addPath(outline)
            guard !families.isEmpty else { return }
            // Some rules apply to a vowel sign only, so colors go by the letter each shape belongs to.
            let family = families[index]
            if let i = groups.firstIndex(where: { $0.family == family }) { groups[i].path.addPath(outline) }
            else {
                let path = CGMutablePath()
                path.addPath(outline)
                groups.append((family, path))
            }
        }
        return InkWord(all: Path(all), parts: groups.map { ($0.family, Path($0.path)) },
                       width: CTLineGetTypographicBounds(line, nil, nil, nil) * scale, box: all.boundingBoxOfPath)
    }

    private func glyphs(in line: CTLine, _ body: (CGGlyph, CTFont, CGPoint, Int) -> Void) {
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run), attributes = CTRunGetAttributes(run) as NSDictionary
            let font = attributes[kCTFontAttributeName as String] as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: count), positions = [CGPoint](repeating: .zero, count: count), indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &positions)
            CTRunGetStringIndices(run, CFRange(), &indices)
            for i in 0..<count { body(glyphs[i], font, positions[i], indices[i]) }
        }
    }

    /// Whether this font has a shape for every letter and sign, so that nothing is borrowed from another font or missing.
    func covers(_ text: String) -> Bool {
        var complete = true
        glyphs(in: line(text)) { glyph, used, _, _ in
            if glyph == 0 || CTFontCopyPostScriptName(used) as String != name { complete = false }
        }
        return complete
    }
}
