import SwiftUI

/// A word or a few words drawn as shapes, with no more room around them than they take.
struct InkText: View {
    let words: [InkWord], size: CGFloat, theme: Theme, tone: Tone

    var body: some View {
        let space = size * 0.24, width = words.reduce(0) { $0 + $1.width } * size + CGFloat(words.count - 1) * space
        let top = words.map(\.box.minY).min() ?? 0, bottom = words.map(\.box.maxY).max() ?? 0
        Canvas { context, _ in
            var right = width + 4
            for word in words {
                right -= word.width * size
                if word.parts.isEmpty { word.fill(context, left: right, baseline: 2 - top * size, size: size, with: .color(tone.color)) }
                var c = context
                c.translateBy(x: right, y: 2 - top * size)
                c.scaleBy(x: size, y: size)
                for (family, path) in word.parts { c.fill(path, with: .color((family?.tone(theme) ?? tone).color)) }
                right -= space
            }
        }
        .frame(width: width + 8, height: (bottom - top) * size + 4)
    }
}

/// What is shown while reciting, and the tajwid rules of the ayah in hand.
struct ReadingOptions: View {
    let verse: Selection
    @AppStorage("showTajwid") private var showsTajwid = true
    @AppStorage("showHints") private var showsHints = true
    @AppStorage("hideOnMyTurn") private var hidesOnMyTurn = true
    @ScaledMetric(relativeTo: .title2) private var wordSize: CGFloat = 26
    @Environment(\.colorScheme) private var scheme
    private var theme: Theme { Theme(scheme) }

    var body: some View {
        let words = verse.words, rules = TajwidRule.allCases.filter { rule in words.contains { $0.marks.contains { $0.rule == rule } } }
        VStack(spacing: 0) {
            Text("Reading").font(.title(19, relativeTo: .headline)).padding(.top, 26).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    option("Hide the ayah on my turn", "Hold the lines to peek.", $hidesOnMyTurn)
                    option("Pronunciation under each word", "Latin letters, long vowels marked.", $showsHints)
                    option("Tajwid colors", "On the ayah that is open.", $showsTajwid)
                    Text(verse.title).font(.title(17, relativeTo: .headline)).padding(.top, 26).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                    if rules.isEmpty { Text("No rules are marked in this ayah.").font(.footnote).foregroundStyle(theme.soft.color) }
                    ForEach(rules, id: \.self) { rule in row(rule, words) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Colors mark selected rules. Word timings are approximate.")
                        Text("Arabic: [Tanzil Project](https://tanzil.net). Timings and tajwid: Collin Fair, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).")
                    }
                    .font(.caption).foregroundStyle(theme.soft.color).padding(.vertical, 26)
                }
                .padding(.horizontal, 22)
            }
        }
        .foregroundStyle(theme.ink.color)
        .presentationDetents([.fraction(0.68), .large])
        .presentationDragIndicator(.visible)
    }

    private func option(_ title: String, _ note: String, _ isOn: Binding<Bool>) -> some View {
        VStack(spacing: 0) {
            Toggle(isOn: isOn) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.medium))
                    Text(note).font(.footnote).foregroundStyle(theme.soft.color)
                }
            }
            .padding(.vertical, 12)
            Rectangle().fill(theme.ink.color.opacity(0.07)).frame(height: 0.5)
        }
    }

    private func row(_ rule: TajwidRule, _ words: [ReadingWord]) -> some View {
        let example = words.example(of: rule).map { InkFont.quran.word($0.text, marks: $0.marks.filter { $0.rule == rule }) }
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 9) {
                    Circle().fill(rule.family.tone(theme).color).frame(width: 9, height: 9)
                    Text(rule.guide.title).font(.subheadline.weight(.medium))
                }
                Text(rule.guide.explanation).font(.footnote).foregroundStyle(theme.soft.color).padding(.leading, 18)
            }
            Spacer(minLength: 0)
            InkText(words: example, size: wordSize, theme: theme, tone: theme.ink).accessibilityHidden(true)
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}
