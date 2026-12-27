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

enum TextSize: Int, CaseIterable {
    case small, medium, large, larger
    var scale: CGFloat { [0.88, 1, 1.18, 1.4][rawValue] }
    var title: String { ["Small", "Medium", "Large", "Larger"][rawValue] }
}

/// What is shown while reciting, how practice goes, and the tajwid rules of the ayah in hand.
struct ReadingOptions: View {
    @ObservedObject var player: RecitationPlayer
    @AppStorage("textSize") private var textSize = TextSize.medium
    @AppStorage("showTajwid") private var showsTajwid = true
    @AppStorage("showHints") private var showsHints = true
    @AppStorage("hideOnMyTurn") private var hidesOnMyTurn = true
    @ScaledMetric(relativeTo: .title2) private var wordSize: CGFloat = 26
    @Environment(\.colorScheme) private var scheme
    private var theme: Theme { Theme(scheme) }

    var body: some View {
        let verse = player.selection, words = verse.words, rules = TajwidRule.allCases.filter { rule in words.contains { $0.marks.contains { $0.rule == rule } } }
        VStack(spacing: 0) {
            Text("Reading").font(.title(19, relativeTo: .headline)).padding(.top, 26).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading("Text")
                    choice("Size", "Of the page and of the open ayah.", $textSize, TextSize.allCases, \.title) { size in
                        Text("A").font(.custom("AyahLoopSerif-Semibold", fixedSize: [13, 16, 19, 22.5][size.rawValue]))
                    }
                    option("Pronunciation under each word", "Latin letters, long vowels marked.", $showsHints)
                    option("Tajwid colors", "On the ayah that is open.", $showsTajwid)
                    heading("Practice")
                    option("Hide the ayah on my turn", "Hold the lines to peek.", $hidesOnMyTurn)
                    choice("Time for your turn", player.turnTime.note, $player.turnTime, TurnTime.allCases, \.title) { Text($0.title) }
                    choice("Rounds for each ayah", "Hear it, recite it, hear it again: that is one round.", $player.rounds, [1, 2, 3, 0], Self.name) { Text(Self.name($0)) }
                    heading("Tajwid in \(verse.title)")
                    if rules.isEmpty { Text("No rules are marked in this ayah.").font(.footnote).foregroundStyle(theme.soft.color) }
                    ForEach(rules, id: \.self) { rule in row(rule, words) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Colors mark selected rules. Word timings are approximate. The pause signs of printed mushafs are not in this edition of the text.")
                        Text("Recitation: Mishary Rashid Alafasy. Arabic: [Tanzil Project](https://tanzil.net). Timings and tajwid: Collin Fair, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).")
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

    private static func name(_ rounds: Int) -> String { ["Loop", "Once", "Twice", "3 times"][rounds] }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title(17, relativeTo: .headline)).padding(.top, 20).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
    }

    /// A row of choices, with a thumb on the one that is on.
    private func choice<Value: Hashable, Label: View>(_ title: String, _ note: String, _ value: Binding<Value>, _ all: [Value], _ name: @escaping (Value) -> String,
                                                      @ViewBuilder _ label: @escaping (Value) -> Label) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.subheadline.weight(.medium)).padding(.top, 12)
            Text(note).font(.footnote).foregroundStyle(theme.soft.color).padding(.top, 3)
            Choices(value: value, all: all, name: name, theme: theme, label: label).padding(.vertical, 11).accessibilityLabel(title)
            Rectangle().fill(theme.ink.color.opacity(0.07)).frame(height: 0.5)
        }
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

/// Two or more choices side by side.
private struct Choices<Value: Hashable, Label: View>: View {
    @Binding var value: Value
    let all: [Value], name: (Value) -> String, theme: Theme
    let label: (Value) -> Label
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(all, id: \.self) { item in
                Button { value = item } label: {
                    label(item).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(item == value ? theme.ink.color : theme.soft.color)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background { if item == value { thumb } }
                        .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name(item))
                .accessibilityAddTraits(item == value ? .isSelected : [])
            }
        }
        .padding(3)
        .background(theme.isDark ? theme.paper.color : Tone(0x8A6D3B).color.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .animation(.spring(duration: 0.3, bounce: 0.12), value: value)
        .accessibilityElement(children: .contain)
    }

    private var thumb: some View {
        RoundedRectangle(cornerRadius: 8.5, style: .continuous).fill(theme.isDark ? Tone(0x33405A).color : .white)
            .shadow(color: Tone(0x281905).color.opacity(theme.isDark ? 0 : 0.16), radius: 2, y: 1)
            .matchedGeometryEffect(id: "thumb", in: space)
    }
}
