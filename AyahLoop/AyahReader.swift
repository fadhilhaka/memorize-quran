import CoreText
import SwiftUI
import UIKit

private enum TajwidFamily: String, CaseIterable {
    case link = "Linking", madd = "Madd", echo = "Qalqalah", nasal = "Ghunnah", soften = "Ikhfa", merge = "Idgham", iqlab = "Iqlab", silent = "Silent"

    func ink(_ dark: Bool) -> UIColor {
        let value: Int
        switch self {
        case .link: value = dark ? 0xB5C4D9 : 0x58677C
        case .madd: value = dark ? 0x8EB8FF : 0x2054BE
        case .echo: value = dark ? 0xFF92A6 : 0xB41F3E
        case .nasal: value = dark ? 0xFFAE70 : 0xA24100
        case .soften: value = dark ? 0xEEA6F6 : 0x843497
        case .merge: value = dark ? 0x71DDB2 : 0x007557
        case .iqlab: value = dark ? 0xE3CF62 : 0x6B5A00
        case .silent: value = dark ? 0x9DA8A4 : 0x6B706E
        }
        return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                       green: CGFloat((value >> 8) & 255) / 255,
                       blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

private extension TajwidRule {
    var family: TajwidFamily {
        switch self {
        case .wasl, .sunLam: return .link
        case .natural, .stopping, .joined, .separate, .necessary: return .madd
        case .qalqalah: return .echo
        case .ghunnah: return .nasal
        case .ikhfa, .lipIkhfa: return .soften
        case .merge, .nasalMerge, .lipMerge, .sameOrigin, .nearOrigin: return .merge
        case .iqlab: return .iqlab
        case .silent: return .silent
        }
    }
}

private extension Selection {
    var markedRules: [TajwidRule] {
        TajwidRule.allCases.filter { rule in words.contains { $0.marks.contains { $0.rule == rule } } }
    }
}

private struct WordGlyph: Identifiable {
    let id: Int
    let word: ReadingWord
    let line: CTLine
    let ink: CGRect
    var width: CGFloat { max(44, ceil(ink.width) + 16) }

    init(id: Int, word: ReadingWord, size: CGFloat, colors: Bool, dark: Bool, rule: TajwidRule? = nil) {
        self.id = id
        self.word = word
        let font = UIFont(name: "AmiriQuran-Regular", size: size) ?? UIFont.systemFont(ofSize: size)
        let label = NSMutableAttributedString(string: word.text, attributes: [
            .font: font,
            .foregroundColor: dark ? UIColor(white: 0.97, alpha: 1) : UIColor(red: 0.045, green: 0.14, blue: 0.13, alpha: 1)
        ])
        if colors {
            // Some rules apply to a vowel mark only. Color its exact range without splitting the shaped word.
            for mark in word.marks where rule == nil || mark.rule == rule {
                guard mark.offset >= 0, mark.length > 0, mark.offset <= label.length - mark.length else { continue }
                let range = NSRange(location: mark.offset, length: mark.length)
                label.addAttribute(.foregroundColor, value: mark.rule.family.ink(dark), range: range)
            }
        }
        line = CTLineCreateWithAttributedString(label)
        ink = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
    }

    func image(above: CGFloat, below: CGFloat) -> some View {
        Canvas { context, size in
            context.withCGContext { cg in
                cg.textMatrix = .identity
                cg.translateBy(x: (size.width - ink.width) / 2 - ink.minX, y: above + 8)
                cg.scaleBy(x: 1, y: -1)
                cg.textPosition = .zero
                CTLineDraw(line, cg)
            }
        }
        .frame(width: width, height: max(44, above + below + 16))
        .contentShape(Rectangle())
    }
}

private struct Cell: Identifiable {
    let glyph: WordGlyph
    let latinWidth: CGFloat
    var id: Int { glyph.id }
    var width: CGFloat { max(glyph.width, ceil(latinWidth) + 8) }
}

struct AyahReader: View, Equatable {
    let selection: Selection
    let current: Int?
    let width: CGFloat
    let compact: Bool
    let player: RecitationPlayer
    let showGuide: (Selection) -> Void
    @ScaledMetric(relativeTo: .title2) private var scale: CGFloat = 1
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @AppStorage("showTajwid") private var colors = true

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.selection == rhs.selection && lhs.current == rhs.current && lhs.width == rhs.width &&
        lhs.compact == rhs.compact && lhs.player === rhs.player
    }

    /// Names a word for scrolling to it.
    static func anchor(_ word: Int) -> String { "word-\(word)" }

    private var words: [ReadingWord] { selection.words }
    private var dark: Bool { scheme == .dark }
    private var latinFont: UIFont { UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .italicSystemFont(ofSize: 12)) }
    private var wordSize: CGFloat {
        let base: CGFloat = words.count > 40 ? 29 : words.count > 20 ? 32 : words.count > 6 ? 35 : words.count > 4 ? 43 : words.count <= 2 ? 56 : 50
        return min(width / 3.6, base * scale * (compact ? 0.91 : 1))
    }
    private var families: [TajwidFamily] {
        TajwidFamily.allCases.filter { family in selection.markedRules.contains { $0.family == family } }
    }

    var body: some View {
        let glyphs = words.enumerated().map { WordGlyph(id: $0.offset, word: $0.element, size: wordSize, colors: colors, dark: dark) }
        let font = latinFont
        let cells = glyphs.map { Cell(glyph: $0, latinWidth: (($0.word.latin ?? "") as NSString).size(withAttributes: [.font: font]).width) }
        let lines = rows(cells)
        VStack(spacing: compact ? 15 : 22) {
            heading
            VStack(spacing: compact ? 5 : 8) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, row in
                    let above = ceil(row.map(\.glyph.ink.maxY).max() ?? 0)
                    let below = ceil(max(0, -(row.map(\.glyph.ink.minY).min() ?? 0)))
                    HStack(spacing: 0) {
                        ForEach(row) { cell in
                            Button {
                                let verse = selection
                                Task { await player.play(fromWord: cell.glyph.id, in: verse) }
                            } label: {
                                VStack(alignment: .center, spacing: 2) {
                                    cell.glyph.image(above: above, below: below)
                                    Text(verbatim: cell.glyph.word.latin ?? " ")
                                        .font(Font(font))
                                        .foregroundStyle(Color.playerSecondary)
                                        .fixedSize()
                                        .environment(\.layoutDirection, .leftToRight)
                                }
                                .padding(.bottom, 4)
                                .frame(width: cell.width)
                                .background {
                                    if current == cell.glyph.id {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(dark ? Color(red: 0.72, green: 0.53, blue: 0.22).opacity(0.25) : Color(red: 0.91, green: 0.78, blue: 0.50).opacity(0.30))
                                    }
                                }
                                .overlay(alignment: .bottom) {
                                    if current == cell.glyph.id {
                                        Capsule().fill(dark ? Color(red: 0.92, green: 0.72, blue: 0.38) : Color(red: 0.64, green: 0.41, blue: 0.13))
                                            .frame(width: 22, height: 3).padding(.bottom, 1)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .id(Self.anchor(cell.glyph.id))
                            .accessibilityLabel(Text(verbatim: [cell.glyph.word.text, cell.glyph.word.latin].compactMap { $0 }.joined(separator: ", ")))
                            .accessibilityHint("Play from this word")
                            .accessibilityValue(Text(TajwidRule.allCases.filter { rule in cell.glyph.word.marks.contains { $0.rule == rule } }.map { $0.guide.title }.joined(separator: ", ")))
                            .accessibilityAddTraits(current == cell.glyph.id ? .isSelected : [])
                            .accessibilityIdentifier("word-\(cell.glyph.id + 1)")
                        }
                    }
                    .environment(\.layoutDirection, .rightToLeft)
                }
            }
            Text(words.contains { $0.timing != nil } ? "Tap a word to play from there." : "This ayah has no word timing, so words aren't highlighted.")
                .font(.footnote)
                .foregroundStyle(Color.playerSecondary)
            Button { showGuide(selection) } label: {
                VStack(spacing: 7) {
                    Label("Tajwid", systemImage: "info.circle").font(.subheadline.weight(.semibold))
                    if colors {
                        familyLegend
                    } else {
                        Text("Tajwid off").font(.caption).foregroundStyle(Color.playerSecondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tajwid guide")
            .accessibilityIdentifier("tajwid-guide")
        }
        .frame(maxWidth: .infinity)
    }

    private var heading: some View {
        HStack(spacing: 9) {
            ornament.offset(y: 7 * scale)
            Text(selection.surah.info.arabic)
                .font(.custom("AmiriQuran-Regular", size: compact ? 27 : 30, relativeTo: .title2))
                .foregroundStyle(dark ? Color(red: 0.58, green: 0.86, blue: 0.75) : Color(red: 0.05, green: 0.34, blue: 0.29))
                .fixedSize()
            ornament.scaleEffect(x: -1, y: 1).offset(y: 7 * scale)
        }
        .accessibilityLabel(selection.surah.info.name)
    }

    private var ornament: some View {
        HStack(spacing: 5) {
            LinearGradient(colors: [.clear, Color(red: 0.68, green: 0.56, blue: 0.35).opacity(0.65)], startPoint: .leading, endPoint: .trailing)
                .frame(maxWidth: 45).frame(height: 1)
            Path { path in
                path.move(to: CGPoint(x: 4, y: 0))
                path.addLine(to: CGPoint(x: 5, y: 3))
                path.addLine(to: CGPoint(x: 8, y: 4))
                path.addLine(to: CGPoint(x: 5, y: 5))
                path.addLine(to: CGPoint(x: 4, y: 8))
                path.addLine(to: CGPoint(x: 3, y: 5))
                path.addLine(to: CGPoint(x: 0, y: 4))
                path.addLine(to: CGPoint(x: 3, y: 3))
                path.closeSubpath()
            }.fill(Color(red: 0.68, green: 0.56, blue: 0.35)).frame(width: 8, height: 8)
        }
        .accessibilityHidden(true)
    }

    private var familyLegend: some View {
        VStack(spacing: 5) {
            ForEach(Array(stride(from: 0, to: families.count, by: dynamicType.isAccessibilitySize ? 1 : 3)), id: \.self) { start in
                HStack(spacing: 12) {
                    ForEach(Array(families[start..<min(start + (dynamicType.isAccessibilitySize ? 1 : 3), families.count)]), id: \.self) { family in
                        HStack(spacing: 4) {
                            Circle().fill(Color(uiColor: family.ink(dark))).frame(width: 6, height: 6)
                            Text(family.rawValue).font(.caption).foregroundStyle(Color.playerSecondary)
                        }
                    }
                }
            }
        }
    }

    private func rows(_ cells: [Cell]) -> [[Cell]] {
        var result: [[Cell]] = [], line: [Cell] = []
        var used: CGFloat = 0
        for cell in cells {
            if !line.isEmpty && used + cell.width > width {
                result.append(line)
                line = []
                used = 0
            }
            used += cell.width
            line.append(cell)
        }
        if line.count == 1, let previous = result.last, previous.count > 2,
           let last = previous.last, last.width + used <= width {
            result[result.count - 1].removeLast()
            line.insert(last, at: 0)
        }
        if !line.isEmpty { result.append(line) }
        return result
    }

}

struct TajwidGuide: View {
    let verse: Selection
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @AppStorage("showTajwid") private var colors = true
    private var dark: Bool { scheme == .dark }

    var body: some View {
        NavigationStack {
            List {
                Toggle("Show tajwid colors", isOn: $colors)
                Section(verse.title) {
                    if verse.markedRules.isEmpty { Text("No rules are marked in this ayah.").foregroundStyle(Color.playerSecondary) }
                    ForEach(verse.markedRules, id: \.self) { rule in
                        VStack(alignment: .leading, spacing: 7) {
                            ViewThatFits(in: .horizontal) {
                                HStack {
                                    ruleTitle(rule).fixedSize(horizontal: true, vertical: false)
                                    Spacer(minLength: 12)
                                    example(for: rule)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    ruleTitle(rule)
                                    example(for: rule)
                                }
                            }
                            Text(rule.guide.explanation).font(.footnote).foregroundStyle(Color.playerSecondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section {
                    Text("Colors mark selected rules. Word timings are approximate.")
                    Text("Arabic: [Tanzil Project](https://tanzil.net). Timings and tajwid: Collin Fair, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).")
                }
                .font(.footnote)
                .foregroundStyle(Color.playerSecondary)
            }
            .navigationTitle("Tajwid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func ruleTitle(_ rule: TajwidRule) -> some View {
        HStack {
            Circle().fill(Color(uiColor: rule.family.ink(dark))).frame(width: 8, height: 8)
            Text(rule.guide.title).font(.headline)
        }
    }

    private func example(for rule: TajwidRule) -> some View {
        let glyphs = verse.words.example(of: rule).enumerated().map { index, word in
            WordGlyph(id: index, word: word, size: 30, colors: true, dark: dark, rule: rule)
        }
        let above = ceil(glyphs.map(\.ink.maxY).max() ?? 0)
        let below = ceil(max(0, -(glyphs.map(\.ink.minY).min() ?? 0)))
        return HStack(spacing: 0) {
            ForEach(glyphs) { $0.image(above: above, below: below) }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: glyphs.map { $0.word.text }.joined(separator: " ")))
    }
}
