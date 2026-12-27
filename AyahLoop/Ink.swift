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

    func fill(_ context: GraphicsContext, left: CGFloat, baseline: CGFloat, size: CGFloat, with shading: GraphicsContext.Shading, stretch: CGFloat = 1) {
        var c = context
        c.translateBy(x: left, y: baseline)
        c.scaleBy(x: size * stretch, y: size)
        c.fill(all, with: shading)
    }
}

final class InkFont {
    static let quran = InkFont("AmiriQuran-Regular"), kufi = InkFont("AyahLoopKufi-Medium", isKufi: true), hint = InkFont("AyahLoopSerif-Italic")
    private static let unit: CGFloat = 1000
    let name: String
    /// The font, and for Kufic its plainer forms with an open ha.
    private let font: CTFont, plain: CTFont
    private var words: [String: InkWord] = [:]
    private var widths: [String: CGFloat] = [:]
    private let lock = NSLock()

    init(_ name: String, isKufi: Bool = false) {
        self.name = name
        font = CTFontCreateWithName(name as CFString, Self.unit, nil)
        guard isKufi else { plain = font; return }
        let feature = [kCTFontOpenTypeFeatureTag: "cv01", kCTFontOpenTypeFeatureValue: 1] as [CFString: Any]
        let style = CTFontDescriptorCreateWithAttributes([kCTFontFeatureSettingsAttribute: [feature]] as CFDictionary)
        plain = CTFontCreateCopyWithAttributes(font, Self.unit, nil, style)
    }

    private func line(_ text: String) -> CTLine {
        let key = NSAttributedString.Key(kCTFontAttributeName as String), string = NSMutableAttributedString(string: text, attributes: [key: plain])
        // In a joined lam-alif the plainer forms have a cut through a tall letter themselves, so a name with one keeps the others.
        if plain !== font, text.range(of: Self.joinedLamAlif, options: .regularExpression) != nil, let name = text.lastIndex(of: " ").map({ text.index(after: $0) }) ?? text.indices.first {
            string.addAttribute(key, value: font, range: NSRange(name..., in: text))
        }
        return CTLineCreateWithAttributedString(string)
    }
    private static let joinedLamAlif = "[^\u{621}-\u{625}\u{627}\u{629}\u{62F}-\u{632}\u{648} ]\u{644}[\u{627}\u{622}\u{623}\u{625}]"

    /// The text as it is drawn, and for each of its signs the place in the text, or -1.
    ///
    /// A small alif between two joined letters stands on a stroke of its own, as in printed mushafs. Tanzil leaves the stroke
    /// out, so it is added here for drawing only. It is part of the line that joins the letters, and no letter itself.
    static func seated(_ text: String) -> (drawn: String, places: [Int]) {
        guard text.unicodeScalars.contains("\u{670}") else { return (text, Array(0..<text.utf16.count)) }
        let signs = Array(text.unicodeScalars), isMark = { (sign: Unicode.Scalar) in sign.properties.generalCategory == .nonspacingMark }
        var drawn = String.UnicodeScalarView(), places: [Int] = []
        for (i, sign) in signs.enumerated() {
            if sign == "\u{670}", let letter = signs[..<i].last(where: { !isMark($0) }), let after = signs[(i + 1)...].first(where: { !isMark($0) }),
               after != "\u{621}", letter.properties.name?.hasPrefix("ARABIC LETTER") == true, !ends.contains(letter) {
                drawn.append("\u{640}")
                places.append(-1)
            }
            drawn.append(sign)
            places.append(i)
        }
        return (String(drawn), places)
    }
    /// Letters that don't join the one after them.
    private static let ends = Set("\u{621}\u{622}\u{623}\u{624}\u{625}\u{627}\u{629}\u{62F}\u{630}\u{631}\u{632}\u{648}\u{649}\u{671}".unicodeScalars)

    /// The width of a word for type of one point.
    func width(_ text: String) -> CGFloat {
        lock.lock(); defer { lock.unlock() }
        if let width = widths[text] { return width }
        let width = CTLineGetTypographicBounds(line(Self.seated(text).drawn), nil, nil, nil) / Self.unit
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
        let (drawn, places) = Self.seated(text), line = line(drawn), scale = 1 / Self.unit
        glyphs(in: line) { glyph, font, position, index in
            var place = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: position.x * scale, ty: -position.y * scale)
            guard let outline = CTFontCreatePathForGlyph(font, glyph, &place) else { return }
            all.addPath(outline)
            guard !families.isEmpty else { return }
            // Some rules apply to a vowel sign only, so colors go by the letter each shape belongs to.
            func add(_ outline: CGPath, _ family: TajwidFamily?) {
                if let i = groups.firstIndex(where: { $0.family == family }) { groups[i].path.addPath(outline) }
                else {
                    let path = CGMutablePath()
                    path.addPath(outline)
                    groups.append((family, path))
                }
            }
            guard places[index] < 0, index + 1 < places.count else { return add(outline, families[places[index]]) }
            // The font draws a small alif and the stroke under it as one glyph. Only the alif takes a color.
            for piece in outline.componentsSeparated() {
                add(piece, piece.boundingBoxOfPath.maxY < -position.y * scale - 0.15 ? families[places[index + 1]] : nil)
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
        glyphs(in: line(Self.seated(text).drawn)) { glyph, used, _, _ in
            if glyph == 0 || CTFontCopyPostScriptName(used) as String != name { complete = false }
        }
        return complete
    }
}
