import SwiftUI

/// The text of one surah, ready to be set: every word with its width. Letter shapes are made when a word is first shown.
final class SurahText: @unchecked Sendable {
    struct Word { let reading: ReadingWord; let width: CGFloat }
    let surah: Surah
    let basmalah: [String]
    let verses: [[Word]]

    init?(_ surah: Surah, book: ReadingBook = .shared) {
        guard let page = book.page(surah) else { return nil }
        self.surah = surah
        basmalah = page.basmalah?.components(separatedBy: " ") ?? []
        verses = page.verses.map { $0.map { Word(reading: $0, width: InkFont.quran.width($0.text)) } }
    }
}

/// What the player is doing at this moment.
struct Moment: Equatable {
    var surah: Surah
    var ayah: Int
    var phase: ReadingPosition.Phase = .listen
    /// Time within the recording, and its length.
    var milliseconds = 0.0, length = 0.0
    /// How far the moment before your turn has gone.
    var ready = 0.0
    /// How much is done of the first recitation, your turn and the second recitation.
    var parts = [0.0, 0, 0]
    var isPlaying = false
    var hasStarted = false
    /// The whole surah has just been recited.
    var isComplete = false
}

/// The reading surface: a mushaf page that opens into one ayah and follows the recitation.
/// It is told the moment, moves on by the time that has passed, and draws itself.
@MainActor
final class Stage {
    struct Options: Equatable { var hints = true, tajwid = true, hidesOnMyTurn = true, scale: CGFloat = 1, calm = false }
    struct Section { let text: SurahText, layout: PageLayout; let top: CGFloat, start: CGFloat }
    private struct Place { var y: CGFloat; let height: CGFloat, open: Double, anchor: CGFloat }
    private struct Thread { var isOn = true; let ayah: Int, line: Int; var center: CGFloat, width: CGFloat, strength = 0.0 }

    static let panelHeight: CGFloat = 54
    /// The strength of the ayahs around the open one.
    private static let rest = 0.42
    /// How long a line takes to come or go, in seconds.
    private static let fade = 0.16
    private static let hintSize: CGFloat = 14.5

    var theme = Theme.light { didSet { if theme != oldValue { panels = [:] } } }
    var options = Options() { didSet { if options.hints != oldValue.hints || options.scale != oldValue.scale { blocks = [:]; pages = [:] } } }
    var size = CGSize(width: 402, height: 874) { didSet { if size.width != oldValue.width { blocks = [:]; pages = [:]; panels = [:] } } }
    /// Room taken by the bars above and below the text.
    var top: CGFloat = 116, bottom: CGFloat = 212
    var scroll: CGFloat = 0
    /// How far a finger has dragged towards the next ayah, from -1 to 1.
    var drag: Double?
    var isPeeking = false { didSet { peek.target = isPeeking ? 1 : 0 } }
    /// Called when a surah that is needed is not here yet.
    var fetch: (Surah) -> Void = { _ in }
    private(set) var texts: [Surah: SurahText] = [:]
    private(set) var moment = Moment(surah: .ikhlas, ayah: 1)
    private(set) var pageHeight: CGFloat = 0
    /// The surah at the top of the page. Choosing an ayah further down the page leaves it where it is.
    private(set) var origin = Surah.ikhlas

    private var open = Glide(0, 7.6), index = Glide(0, 8.5), follow = Glide(0, 7), level = Glide(1, 9)
    private var veil = Glide(0, 7), peek = Glide(0, 14), wash = Glide(1, 10), finish = Glide(0, 9)
    /// The lines that come and go, by name. A class, because drawing notes which of them are seen.
    private let lines = Lines()
    /// The words at which you had to look.
    private var stuck = Set<Int>()
    private var lift: (key: String, isWhole: Bool)?
    private var threads: [Thread] = []
    private var lastWord = 0
    /// How far the ink of each word has come.
    private var inked: [Double] = []
    /// How far each line that stands in for a word has filled.
    private var paced: [Double] = []
    private var isReturning = false
    private var blocks: [Int: AyahBlock] = [:], pages: [Surah: PageLayout] = [:], panels: [Surah: Image] = [:]
    private var shownSurah: Surah?
    /// How far a finger has moved a long ayah away from the reciter's line.
    private var look: CGFloat = 0, lastLine = 0

    var isOpen: Bool { open.target == 1 }
    /// The surah that is being looked at.
    private(set) var visible = Surah.ikhlas
    var isStill: Bool {
        [open, index, follow, level, veil, peek, wash, finish].allSatisfy(\.isStill) && lines.areStill && threads.allSatisfy(\.isOn) && drag == nil && inked.allSatisfy { $0 == 0 || $0 == 1 || moment.hasStarted }
    }
    private var column: CGFloat { min(460, size.width - 48) }
    private var room: CGFloat { size.height - top - bottom }
    private var text: SurahText? { texts[moment.surah] }

    func add(_ text: SurahText) { texts[text.surah] = text }

    // MARK: Layout

    private func block(_ i: Int) -> AyahBlock {
        if let block = blocks[i] { return block }
        let words = text!.verses[i]
        let metrics = words.map { word in
            let ink = InkFont.quran.word(word.reading.text, marks: word.reading.marks)
            return AyahBlock.Metric(width: ink.width, top: ink.box.minY, bottom: ink.box.maxY)
        }
        let hints = options.hints ? words.map { InkFont.hint.width($0.reading.latin ?? "") * hintSize } : nil
        let block = AyahBlock(words: metrics, hints: hints, width: column, scale: options.scale)
        if blocks.count > 80 { blocks = [:] }
        blocks[i] = block
        return block
    }
    private var hintSize: CGFloat { Self.hintSize * min(1.35, options.scale) }

    /// The surahs on the page, one below the other, as far as the screen shows them.
    func sections() -> [Section] {
        var list: [Section] = [], y: CGFloat = 8, next: Surah? = origin
        while let surah = next, y < scroll + size.height * 2.2 {
            guard let text = texts[surah] else { fetch(surah); break }
            let scale = min(1.15, column / 354) * options.scale
            let layout = pages[surah] ?? PageLayout(verses: text.verses.map { $0.map(\.width) }, width: column, sizes: [25, 25.5, 26, 26.5, 27, 27.5].map { $0 * scale })
            pages[surah] = layout
            let start = y + Self.panelHeight + (text.basmalah.isEmpty ? 6 : 54 * options.scale)
            list.append(Section(text: text, layout: layout, top: y, start: start))
            y = start + layout.height + 40
            next = Surah(rawValue: surah.rawValue + 1)
        }
        pageHeight = y
        return list
    }

    /// Where the page has to stand for an ayah to be in view.
    func scrollTarget(for ayah: Int) -> CGFloat? {
        guard let section = sections().first(where: { $0.text.surah == moment.surah }), let word = section.layout.words.first(where: { $0.ayah == ayah - 1 }) else { return nil }
        let y = section.start + word.baseline
        return y < room * 0.8 ? 0 : y - room * 0.35
    }

    /// Whether the chosen ayah can be seen on the page.
    var isInView: Bool {
        guard let section = sections().first(where: { $0.text.surah == moment.surah }) else { return false }
        return section.layout.words.contains { $0.ayah == moment.ayah - 1 && (0...(room - 20)).contains(section.start + $0.baseline - scroll) }
    }

    /// An ayah too long for the screen moves under the finger. Returns what is left once its end is reached.
    func shift(by distance: CGFloat) -> CGFloat {
        guard let range = reach, let text, text.verses.indices.contains(moment.ayah - 1) else { return distance }
        let wanted = follow.value + distance, value = clamp(wanted, range.lowerBound, range.upperBound)
        look += value - follow.value
        follow.jump(value)
        return wanted - value
    }

    /// The points of an open ayah that can stand in the middle, when it doesn't fit as a whole.
    private var reach: ClosedRange<CGFloat>? {
        let height = block(moment.ayah - 1).height
        return height > room - 40 ? (room / 2 - 26)...max(room / 2 - 26, height - room / 2 + 26) : nil
    }

    /// The ayah and word under a finger.
    func hit(_ point: CGPoint) -> (surah: Surah, ayah: Int, word: Int)? {
        let middle = size.width / 2, right = middle + column / 2
        guard point.y > top - 8, point.y < size.height - bottom + 10 else { return nil }
        var best: (distance: CGFloat, surah: Surah, ayah: Int, word: Int)?
        if !isOpen {
            for section in sections() {
                let base = top - 10 - scroll + section.start - section.layout.size * 0.3
                for word in section.layout.words {
                    let dy = abs(point.y - base - word.baseline)
                    guard dy < 30 * options.scale else { continue }
                    let d = max(0, abs(point.x - (right - word.right - word.width / 2)) - word.width / 2) + dy * 1.5
                    if d < 40, d < best?.distance ?? .infinity { best = (d, section.text.surah, word.ayah + 1, word.index) }
                }
            }
        } else {
            for (ayah, place) in places() {
                let block = block(ayah)
                for (i, word) in block.words.enumerated() {
                    let p = position(word, block, place), y = place.y + p.y - p.size * 0.25
                    let d = max(0, abs(point.x - middle + p.x) - word.width / 2) + abs(point.y - y) * 1.2
                    if d < 60, d < best?.distance ?? .infinity { best = (d, moment.surah, ayah + 1, i) }
                }
            }
        }
        return best.map { ($0.surah, $0.ayah, $0.word) }
    }

    // MARK: Time

    func advance(_ time: Double, to now: Moment) {
        var now = now
        // When a surah ends, its last ayah goes back to its place on the page before the first one is chosen again.
        if !now.hasStarted, now.surah == moment.surah, open.value > 0.004, !options.calm { now.ayah = moment.ayah }
        if now.surah != shownSurah {
            guard texts[now.surah] != nil else { fetch(now.surah); return }
            let isOnPage = open.value < 0.5 && shownSurah != nil && sections().contains { $0.text.surah == now.surah && $0.top - scroll < size.height }
            if !isOnPage { origin = now.surah; scroll = 0; texts = texts.filter { (origin.rawValue...(origin.rawValue + 3)).contains($0.key.rawValue) } }
            shownSurah = now.surah
            blocks = [:]
            index.jump(Double(now.ayah - 1)); follow.jump(0); open.jump(0)
            threads = []
        }
        if now.ayah != moment.ayah || now.surah != moment.surah { wash.jump(0.2); wash.target = 1; lastWord = 0; look = 0; inked = []; paced = []; stuck = [] }
        moment = now
        guard let text, text.verses.indices.contains(now.ayah - 1) else { return }
        let i = now.ayah - 1, words = text.verses[i], isTimed = words.contains { $0.reading.timing != nil }
        open.target = now.hasStarted ? 1 : 0
        if let drag { index.jump(Double(i) + drag); index.target = Double(i) + drag }
        else {
            if abs(index.target - Double(i)) > 3 { index.jump(Double(i)) }
            index.target = Double(i)
        }
        // Upcoming words wait in a lighter ink while the reciter is on his way to them.
        let isUnderWay = now.hasStarted && (now.isPlaying || now.milliseconds > 0 || now.phase != .listen)
        // Behind the lines of your turn they are got ready, so that they come back in that lighter ink.
        veil.target = options.hidesOnMyTurn && isUnderWay && now.phase == .recall ? 1 : 0
        level.target = isUnderWay && isTimed && (now.phase != .recall || veil.target == 1 && veil.value > 0.98) ? 0 : 1
        // Ink comes with the voice at once. When the reciter goes back, it draws back quickly instead of vanishing.
        if inked.count != words.count { inked = words.map { _ in 0 } }
        let fade = 1 - exp(-time * 11)
        for j in words.indices {
            let wanted = level.target == 1 ? 1 : now.phase == .recall ? 0 : said(j), next = inked[j] + (wanted - inked[j]) * fade
            inked[j] = wanted >= inked[j] || options.calm ? wanted : next < 0.004 ? 0 : next
        }
        if now.phase == .recall {
            paced = words.indices.map(said)
            // Where you had to look, a gold dot stays under the word when you hear it again.
            if peek.target == 1, veil.value > 0.9, let at = paced.firstIndex(where: { $0 < 1 }) { stuck.insert(at) }
        }
        finish.target = now.isComplete ? 1 : 0
        // The words leave from the right, and come back from the right as well.
        if veil.value > 0.98 || veil.value < 0.02 { isReturning = veil.target == 0 && veil.value > 0.5 }
        let current = currentWord(words)
        if let current { lastWord = current } else if now.milliseconds < 50, now.phase == .listen { lastWord = 0 }
        if open.value > 0 || open.target > 0 {
            let block = block(i), line = block.words[min(lastWord, words.count - 1)].line
            if line != lastLine, now.isPlaying { look = 0 } // the page goes along with the reciter again
            lastLine = line
            follow.target = reach.map { clamp(block.above + CGFloat(line) * block.step + look, $0.lowerBound, $0.upperBound) } ?? block.height / 2
            weave(time, block, current)
        }
        if options.calm { for path in [\Stage.open, \.index, \.follow, \.level, \.veil, \.peek, \.wash, \.finish] { self[keyPath: path].jump(self[keyPath: path].target) } }
        else { for path in [\Stage.open, \.index, \.follow, \.level, \.veil, \.peek, \.wash, \.finish] { self[keyPath: path].advance(time) } }
        lines.advance(time / Self.fade)
        visible = isOpen ? now.surah : sections().last { $0.top - scroll < room * 0.4 }?.text.surah ?? now.surah
    }

    private func currentWord(_ words: [SurahText.Word]) -> Int? {
        guard moment.hasStarted, moment.phase != .recall else { return nil }
        return ReadingPosition.wordIndex(at: Int(moment.milliseconds.rounded()), in: words.map(\.reading))
    }

    /// How much of a word has been recited. A word without a timing takes its share of the gap it stands in.
    private func said(_ i: Int) -> Double {
        guard let words = text?.verses[moment.ayah - 1] else { return 0 }
        let now = moment.milliseconds
        if let t = words[i].reading.timing { return clamp((now - Double(t.lowerBound)) / Double(t.count)) }
        var a = i, b = i
        while a > 0, words[a - 1].reading.timing == nil { a -= 1 }
        while b < words.count - 1, words[b + 1].reading.timing == nil { b += 1 }
        let from = a > 0 ? Double(words[a - 1].reading.timing!.upperBound) : 0
        let to = b < words.count - 1 ? Double(words[b + 1].reading.timing!.lowerBound) : max(from, moment.length)
        let share = (to - from) / Double(b - a + 1)
        return clamp((now - from - share * Double(i - a)) / max(1, share))
    }

    /// The gold line under the word that is being recited. It glides along a line of text and starts afresh on the next.
    private func weave(_ time: Double, _ block: AyahBlock, _ current: Int?) {
        let ayah = moment.ayah - 1
        if let current {
            let word = block.words[current], width = word.width * 0.5 + 5, k = 1 - exp(-time * 24)
            if threads.last(where: { $0.isOn }).map({ $0.ayah != ayah || $0.line != word.line }) ?? true {
                for i in threads.indices { threads[i].isOn = false }
                threads.append(Thread(ayah: ayah, line: word.line, center: word.center - width * 0.4, width: width * 0.6))
            }
            let i = threads.count - 1
            threads[i].center += (word.center - threads[i].center) * k
            threads[i].width += (width - threads[i].width) * k
            threads[i].strength += (1 - threads[i].strength) * k
        } else {
            for i in threads.indices { threads[i].isOn = false }
        }
        for i in threads.indices where !threads[i].isOn { threads[i].strength *= exp(-time * 12) }
        threads.removeAll { !$0.isOn && $0.strength < 0.01 }
    }

    // MARK: Places

    /// The open ayah stands on the focal line with its neighbours around it. Between two ayahs everything glides.
    private func places() -> [Int: Place] {
        guard let text else { return [:] }
        let count = text.verses.count, at = min(Double(count - 1), max(0, index.value)), base = Int(at), next = min(count - 1, base + 1)
        let gap: CGFloat = 30, focal = top + room * 0.5
        func measure(_ i: Int) -> Place {
            let block = block(i), open = eased(1 - abs(Double(i) - at))
            let own = i == moment.ayah - 1 && drag == nil ? follow.value : block.height / 2
            return Place(y: 0, height: mix(block.restHeight, block.height, open), open: open, anchor: mix(block.restHeight / 2, own, open))
        }
        var first = measure(base), second = measure(next), result: [Int: Place] = [:]
        first.y = focal - mix(first.anchor, (next == base ? 0 : first.height + gap) + second.anchor, at - Double(base))
        result[base] = first
        var y = first.y + first.height + gap
        for i in (base + 1)..<max(base + 1, count) {
            guard y < size.height else { break }
            var place = i == next ? second : measure(i)
            place.y = y
            if i == next { second = place }
            result[i] = place
            y += place.height + gap
        }
        y = first.y
        for i in stride(from: base - 1, through: 0, by: -1) {
            guard y > 0 else { break }
            var place = measure(i)
            y -= place.height + gap
            place.y = y
            result[i] = place
        }
        return result
    }

    private func position(_ word: AyahBlock.Word, _ block: AyahBlock, _ place: Place) -> (x: CGFloat, y: CGFloat, size: CGFloat) {
        (mix(word.restCenter, word.center, place.open), mix(word.restBaseline, word.baseline, place.open), mix(block.restSize, block.size, place.open))
    }

    /// How far something between two heights reaches into the header or the controls. Not at all when it is 0 or less.
    private func over(_ from: CGFloat, _ to: CGFloat) -> CGFloat { max(top - 8 - from, to - (size.height - bottom + 4)) }

    /// How much of a line of the page is there.
    private func row(_ line: Int, _ section: Section, _ base: CGFloat) -> Double {
        let s = section.layout.size, y = base + CGFloat(line + 1) * PageLayout.pitch * s
        return lines.seen(.page(section.text.surah, line), over(y - 1.2 * s, y + 0.72 * s))
    }

    /// A neighbour is shown whole or not at all. So is every line of an ayah too long for the screen.
    private func part(_ ayah: Int, _ block: AyahBlock, _ place: Place, _ line: Int) -> Double {
        let isOwn = ayah == moment.ayah - 1 && drag == nil, isLong = block.height > room - 40, line = isLong ? line : 0
        let y = place.y + block.above + CGFloat(line) * block.step, over: CGFloat
        if !isOwn { over = self.over(place.y + 4, place.y + place.height - 4) }
        else { over = !isLong || line == lastLine && moment.isPlaying ? 0 : self.over(y - block.above * 0.96, y + block.hintBaseline + 10) }
        let shown = lines.seen(.open(ayah, line), over)
        return ayah > moment.ayah - 1 ? shown * (1 - veil.value) : shown // what comes next would help you on your turn
    }

    /// Whether the open ayah stands in one line on the page and when it is open. Then it is lifted off the page as it is. A
    /// longer one would fly through itself and its neighbours, so its lines come in one after the other instead.
    private func lifts(_ section: Section) -> Bool {
        let key = "\(moment.surah.rawValue):\(moment.ayah) \(options.hints) \(options.scale) \(column)"
        if let lift, lift.key == key { return lift.isWhole }
        let own = section.layout.words.filter { $0.ayah == moment.ayah - 1 }
        let isWhole = block(moment.ayah - 1).lineCount == 1 && own.allSatisfy { $0.line == own[0].line }
        lift = (key, isWhole)
        return isWhole
    }

    // MARK: Drawing

    func draw(_ context: GraphicsContext) {
        let z = open.value, middle = size.width / 2, right = middle + column / 2, pageTop = top - 10 - scroll, scale = options.scale
        let sections = sections(), rises = z > 0.001 && sections.contains { $0.text.surah == moment.surah && !lifts($0) }
        let leaving = clamp(1 - z * (rises ? 2.5 : 3.6)), arriving = clamp(z * 3 - 1.9), active = moment.ayah - 1
        lines.begin()
        for section in sections where leaving > 0 { // the heading, never alone at the foot of the page
            let y = pageTop + section.top, s = section.layout.size, foot = pageTop + section.start + (PageLayout.pitch + 0.72) * s
            guard y < size.height + 60, y > -160 else { continue }
            panel(context, section.text.surah, y, leaving * lines.seen(.heading(section.text.surah), over(y + 6, foot)))
            guard !section.text.basmalah.isEmpty else { continue }
            let line = y + Self.panelHeight + 42 * scale
            basmalah(context, section.text, line, leaving * lines.seen(.basmalah(section.text.surah), over(line - 29 * scale, foot)))
        }
        let places = z > 0.001 ? places() : [:]
        for section in sections {
            let base = pageTop + section.start, isOwn = section.text.surah == moment.surah, layout = section.layout
            guard isOwn || base < size.height + 60 && base + layout.height > top - 100 else { continue }
            var rows = [Double?](repeating: nil, count: layout.lineCount)
            for i in rows.indices {
                let y = base + CGFloat(i + 1) * PageLayout.pitch * layout.size
                if y > top - 60, y < size.height + 60 { rows[i] = row(i, section, base) }
            }
            if isOwn, leaving > 0 { washes(context, layout, base, right, leaving, rows) }
            let isLifted = isOwn && places[active] != nil && lifts(section), lift = eased((z - 0.14) / 0.86)
            var lifted = false
            for word in layout.words {
                guard let row = rows[word.line] else { continue }
                let y = base + word.baseline
                if isLifted, word.ayah == active, let place = places[active] {
                    lifted = true
                    let block = block(active), to = block.words[word.index], open = position(to, block, place)
                    draw(context, active, word.index, x: mix(right - word.right - word.width / 2, middle - open.x, lift), y: mix(y, place.y + open.y, lift),
                         size: mix(layout.size, open.size, lift), place: place, lift: lift, edge: mix(row, part(active, block, place, to.line), lift), stretch: mix(word.stretch, 1, lift))
                } else if leaving * row > 0.003 {
                    let reading = section.text.verses[word.ayah][word.index].reading
                    InkFont.quran.word(reading.text, marks: reading.marks)
                        .fill(context, left: right - word.right - word.width, baseline: y, size: layout.size, with: .color(theme.ink(theme.ink, leaving * row)), stretch: word.stretch)
                }
            }
            for mark in layout.marks {
                guard let row = rows[mark.line] else { continue }
                let from = CGPoint(x: right - mark.center, y: base + mark.y)
                guard isLifted, mark.ayah == active, let place = places[active] else { self.mark(context, mark.ayah, from, mark.diameter, leaving * row); continue }
                let block = block(active), m = block.mark
                let to = CGPoint(x: middle - mix(m.restCenter, m.center, place.open), y: place.y + mix(m.restY, m.y, place.open))
                self.mark(context, active, CGPoint(x: mix(from.x, to.x, lift), y: mix(from.y, to.y, lift)), mix(mark.diameter, mix(m.restDiameter, m.diameter, place.open), lift),
                          mix(row, part(active, block, place, block.lineCount - 1) * mix(0.55, 1, place.open), lift))
            }
            guard isOwn else { continue }
            for (ayah, place) in places where ayah != active || !lifted {
                let block = block(ayah), isRising = ayah == active && !isLifted
                // Lines that are not lifted off the page rise into their places one after the other.
                func come(_ line: Int) -> Double { isRising ? eased((z - 0.3 - 0.05 * clamp(Double(line - lastLine + 1), 0, 4)) / 0.34) : arriving }
                func low(_ line: Int) -> CGFloat { isRising ? 12 * (1 - come(line)) : 0 }
                for (i, word) in block.words.enumerated() {
                    let come = come(word.line)
                    guard come > 0.003 else { continue }
                    let p = position(word, block, place)
                    draw(context, ayah, i, x: middle - p.x, y: place.y + p.y + low(word.line), size: p.size, place: place, lift: 1, edge: part(ayah, block, place, word.line) * come)
                }
                let m = block.mark, last = block.lineCount - 1
                mark(context, ayah, CGPoint(x: middle - mix(m.restCenter, m.center, place.open), y: place.y + mix(m.restY, m.y, place.open) + low(last)),
                     mix(m.restDiameter, m.diameter, place.open), part(ayah, block, place, last) * mix(0.55, 1, place.open) * come(last))
            }
        }
        guard arriving > 0 else { return }
        for thread in threads {
            guard let place = places[thread.ayah] else { continue }
            let block = block(thread.ayah), y = place.y + block.above + CGFloat(thread.line) * block.step + block.below + 3.4
            let strength = thread.strength * arriving * clamp(place.open * 5 - 4) * part(thread.ayah, block, place, thread.line)
            let line = Path(roundedRect: CGRect(x: middle - thread.center - thread.width / 2, y: y, width: thread.width, height: 2.6), cornerRadius: 1.3)
            context.fill(line, with: .color((theme.isDark ? theme.leaf : Tone(0xC08A2A)).color.opacity(strength)))
        }
        if let place = places[active] { // a sign that an ayah too long for the screen goes on below
            let block = block(active), end = place.y + block.above + CGFloat(block.lineCount - 1) * block.step + block.hintBaseline + 10
            let goesOn = block.height > room - 40 && !moment.isPlaying && end > size.height - bottom + 4
            let strength = lines.seen(.more, goesOn ? 0 : 1) * arriving, y = size.height - bottom + 3
            if strength > 0.003 {
                let sign = Path { $0.addLines([CGPoint(x: middle - 6.5, y: y - 2.4), CGPoint(x: middle, y: y + 2.4), CGPoint(x: middle + 6.5, y: y - 2.4)]) }
                context.stroke(sign, with: .color((theme.isDark ? theme.leaf : Tone(0xC08A2A)).color.opacity(strength)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
        }
        if let first = places[0], let text, !text.basmalah.isEmpty {
            let y = first.y - 30 - 34 * scale
            basmalah(context, text, y, lines.seen(.opening, over(y - 29 * scale, y + 14 * scale)) * arriving * Self.rest)
        }
    }

    /// One word of the open surah, with its ink, colors, hint and, on your turn, the line that stands in for it.
    private func draw(_ context: GraphicsContext, _ ayah: Int, _ i: Int, x: CGFloat, y: CGFloat, size: CGFloat, place: Place, lift: Double, edge: Double, stretch: CGFloat = 1) {
        guard edge > 0.003, let word = text?.verses[ayah][i] else { return }
        let block = block(ayah), isOwn = ayah == moment.ayah - 1, on = place.open * lift
        let order = block.words.count > 1 ? Double(i) / Double(block.words.count - 1) : 0
        let hidden = isOwn ? eased(veil.value * 1.6 - (isReturning ? 1 - order : order) * 0.6) : 0, covered = hidden * (1 - peek.value)
        // Neighbours are dimmed. Words that are still to come wait in the color of sand, until the voice brings the ink.
        let ground = mix(1, mix(Self.rest, 1, place.open), lift), waiting = isOwn ? (1 - level.value) * (1 - peek.value) * on : 0
        let said = isOwn && i < inked.count ? inked[i] : 0
        let strength = edge * (1 - covered), ink = InkFont.quran.word(word.reading.text, marks: word.reading.marks), w = ink.width
        if strength > 0.003 {
            var c = context
            c.translateBy(x: x - w * size * stretch / 2, y: y + covered * size * 0.06)
            c.scaleBy(x: size * stretch, y: size)
            func shading(_ tone: Tone) -> GraphicsContext.Shading {
                let low = theme.ink(waiting > 0 ? tone.mixed(with: theme.waiting, waiting) : tone, strength * ground)
                if said <= 0 || waiting <= 0 { return .color(low) }
                let high = theme.ink(tone, strength * ground)
                if said >= 1 { return .color(high) }
                // The ink runs into the word from the right, as the reciter reads it.
                let soft = min(w * 0.5, 0.26), at = w + soft / 2 - said * (w + soft)
                return .linearGradient(Gradient(colors: [low, high]), startPoint: CGPoint(x: at - soft / 2, y: 0), endPoint: CGPoint(x: at + soft / 2, y: 0))
            }
            let tint = options.tajwid ? clamp(on * 1.4 - 0.4) : 0
            if tint <= 0 || ink.parts.isEmpty { c.fill(ink.all, with: shading(theme.ink)) }
            else { for (family, path) in ink.parts { c.fill(path, with: shading(family.map { theme.ink.mixed(with: $0.tone(theme), tint) } ?? theme.ink)) } }
        }
        if hidden > 0.003 { ruled(context, i, x, y + size * 0.1, w * size - 4, edge * hidden) }
        let near = eased(on * 4 - 3) * (1 - covered) * edge // the hint comes once the word has arrived
        if options.hints, let latin = word.reading.latin, near > 0.003 {
            let hint = InkFont.hint.word(latin)
            hint.fill(context, left: x - hint.width * hintSize / 2, baseline: y + block.hintBaseline * mix(0.8, 1, place.open), size: hintSize,
                      with: .color(theme.ink(theme.soft, near * mix(1, mix(0.78, 1, said), waiting))))
        }
        if isOwn, stuck.contains(i), hidden < 1 {
            let dot = CGRect(x: x - 2.3, y: y + block.below + 2.4, width: 4.6, height: 4.6)
            context.fill(Path(ellipseIn: dot), with: .color(theme.gold.color.opacity(edge * on * (1 - hidden))))
        }
    }

    /// A ruled line that fills at the reciter's pace, so that you keep his tempo without seeing the words.
    private func ruled(_ context: GraphicsContext, _ i: Int, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ strength: Double) {
        let box = CGRect(x: x - width / 2, y: y, width: width, height: 2.4), line = Path(roundedRect: box, cornerRadius: 1.2)
        context.fill(line, with: .color(theme.ink(theme.ink, 0.3 * strength)))
        let part = i < paced.count ? paced[i] : 0, you = theme.ink(theme.you, 0.95 * strength), start = CGPoint(x: box.maxX - 2.4, y: box.midY)
        func point(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: start.x - r, y: start.y - r, width: 2 * r, height: 2 * r)) }
        // A blue point shows where you begin.
        if i == 0, part == 0 {
            let ready = eased(moment.ready * 2 - 1)
            if ready > 0 { context.fill(point(mix(1.2, 3.2, ready)), with: .color(theme.ink(theme.you, 0.95 * strength * ready))) }
        }
        guard part > 0 else { return }
        let filled = min(width, 2.4 + (width - 2.4) * part)
        context.fill(Path(roundedRect: CGRect(x: box.maxX - filled, y: y, width: filled, height: 2.4), cornerRadius: 1.2), with: .color(you))
        if i == 0, part < 0.12 { context.fill(point(mix(3.2, 1.2, part / 0.12)), with: .color(you)) }
    }

    private func mark(_ context: GraphicsContext, _ ayah: Int, _ center: CGPoint, _ diameter: CGFloat, _ strength: Double) {
        guard strength > 0.003 else { return }
        Ornament.rosette(context, center: center, radius: diameter / 2, theme: theme, strength: strength)
        let digits = String(ayah + 1).map { String(UnicodeScalar(0x660 + UInt32($0.wholeNumberValue!))!) }.map { InkFont.quran.word($0) }
        // Set close by the ink of the digits, so that three of them fit inside the ring as well.
        let gap = 0.095, width = digits.reduce(0) { $0 + $1.box.width } + CGFloat(digits.count - 1) * gap
        let size = min(diameter * (ayah > 8 ? 0.6 : 0.66), diameter * 0.73 * (digits.count > 2 ? 0.8 : 0.78) / width)
        let baseline = center.y - (digits.map(\.box.minY).min()! + digits.map(\.box.maxY).max()!) / 2 * size
        var left = center.x - width * size / 2
        for digit in digits {
            digit.fill(context, left: left - digit.box.minX * size, baseline: baseline, size: size, with: .color(theme.ink(theme.ink, strength)))
            left += (digit.box.width + gap) * size
        }
    }

    /// The chosen ayah, or at the end the whole surah, on a wash of color.
    private func washes(_ context: GraphicsContext, _ layout: PageLayout, _ base: CGFloat, _ right: CGFloat, _ strength: Double, _ seen: [Double?]) {
        washOf(moment.ayah - 1, context, layout, base, right, strength * wash.value * (1 - finish.value), seen)
        washOf(nil, context, layout, base, right, strength * finish.value, seen)
    }

    private func washOf(_ ayah: Int?, _ context: GraphicsContext, _ layout: PageLayout, _ base: CGFloat, _ right: CGFloat, _ strength: Double, _ seen: [Double?]) {
        guard strength > 0.003 else { return }
        var lines: [Int: (from: CGFloat, to: CGFloat, y: CGFloat)] = [:]
        for word in layout.words where ayah == nil || word.ayah == ayah {
            let old = lines[word.line]
            lines[word.line] = (min(old?.from ?? .infinity, word.right), max(old?.to ?? 0, word.right + word.width), word.baseline)
        }
        for mark in layout.marks where ayah == nil || mark.ayah == ayah {
            if let old = lines[mark.line] { lines[mark.line] = (old.from, max(old.to, mark.center + mark.diameter / 2), old.y) }
        }
        let rows = lines.sorted { $0.key < $1.key }.compactMap { number, line in
            let to = line.to > column - layout.size * 0.6 ? column : line.to // a line that ends with an ayah mark reaches the edge as well
            return seen[number].map { (box: CGRect(x: right - to - 3.5, y: base + line.y - layout.size * 1.26, width: to - line.from + 7, height: layout.size * 2.04), part: $0) }
        }
        guard let first = rows.first?.box.minY, let end = rows.last?.box.maxY else { return }
        let tone = theme.isDark ? Tone(0x2B4C88) : theme.leaf, full = (theme.isDark ? 0.5 : 0.24) * strength
        var stops: [Gradient.Stop] = []
        for row in rows {
            for y in [row.box.minY, row.box.maxY] { stops.append(Gradient.Stop(color: tone.color.opacity(full * row.part), location: clamp((y - first) / (end - first)))) }
        }
        context.fill(Path(passage: rows.map(\.box), radius: 8), with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: 0, y: first), endPoint: CGPoint(x: 0, y: end)))
    }

    private func basmalah(_ context: GraphicsContext, _ text: SurahText, _ y: CGFloat, _ strength: Double) {
        guard strength > 0.003, !text.basmalah.isEmpty else { return }
        let size = 24 * options.scale, words = text.basmalah.map { InkFont.quran.word($0) }
        var x = self.size.width / 2 + (words.reduce(0) { $0 + $1.width } + 0.6) * size / 2
        for word in words {
            x -= word.width * size
            word.fill(context, left: x, baseline: y, size: size, with: .color(theme.ink(theme.ink, strength)))
            x -= size * 0.2
        }
    }

    private func panel(_ context: GraphicsContext, _ surah: Surah, _ y: CGFloat, _ strength: Double) {
        guard strength > 0.003 else { return }
        let box = CGRect(x: (size.width - column) / 2, y: y, width: column, height: Self.panelHeight)
        var c = context
        c.opacity = strength
        c.draw(picture(of: surah), in: box.insetBy(dx: -6, dy: -6))
    }

    private func picture(of surah: Surah) -> Image {
        if let image = panels[surah] { return image }
        let theme = theme, size = CGSize(width: column + 12, height: Self.panelHeight + 12)
        let renderer = ImageRenderer(content: Canvas { context, size in
            Ornament.panel(context, box: CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6), title: InkFont.kufi.word(surah.title), theme: theme)
        }.frame(width: size.width, height: size.height))
        renderer.scale = 3
        let image = renderer.uiImage.map { Image(uiImage: $0) } ?? Image(systemName: "book")
        panels[surah] = image
        return image
    }
}

/// A line of text, or anything else that stands on its own, is there or not there. In between it fades for a moment, so that
/// nothing is ever cut by an edge or left standing half faded.
@MainActor
private final class Lines {
    enum Name: Hashable { case page(Surah, Int), heading(Surah), basmalah(Surah), open(Int, Int), opening, more }
    private struct Line { var value: Double, isIn: Bool, frame: Int }
    private var lines: [Name: Line] = [:], frame = 0

    var areStill: Bool { lines.values.allSatisfy { $0.value == ($0.isIn ? 1 : 0) } }
    func begin() { frame += 1 }

    /// Notes whether it fits now, and returns how much of it is there. `over` says how far it reaches into the header or the
    /// controls. When it is moved there faster than it fades, it is gone after ten points.
    func seen(_ name: Name, _ over: CGFloat) -> Double {
        let isIn = over <= 0, value = lines[name]?.value ?? (isIn ? 1 : 0)
        lines[name] = Line(value: value, isIn: isIn, frame: frame)
        return eased(value) * clamp(1 - over / 10)
    }

    /// Moves everything on by a part of the time that a line takes to come or go. What was not drawn last time is forgotten.
    func advance(_ part: Double) {
        for (name, line) in lines {
            if line.frame < frame { lines[name] = nil } else { lines[name]?.value = clamp(line.value + (line.isIn ? part : -part)) }
        }
    }
}

private extension Path {
    /// The lines of a passage as one shape: each reaches down to the next, and the corners in between are cut in.
    init(passage rows: [CGRect], radius: CGFloat) {
        self.init()
        var group: [CGRect] = []
        for row in rows {
            var row = row
            if let last = group.last {
                if min(last.maxX, row.maxX) - max(last.minX, row.minX) < 24 { addRounded(group, radius); group = [] }
                else {
                    let middle = (last.maxY + row.minY) / 2
                    group[group.count - 1].size.height = middle - last.minY
                    row = CGRect(x: row.minX, y: middle, width: row.width, height: row.maxY - middle)
                }
            }
            group.append(row)
        }
        addRounded(group, radius)
    }

    private mutating func addRounded(_ rows: [CGRect], _ radius: CGFloat) {
        let all = rows.flatMap { [CGPoint(x: $0.maxX, y: $0.minY), CGPoint(x: $0.maxX, y: $0.maxY)] }
            + rows.reversed().flatMap { [CGPoint(x: $0.minX, y: $0.maxY), CGPoint(x: $0.minX, y: $0.minY)] }
        let n = all.count
        let p = all.indices.filter { !(abs(all[($0 + n - 1) % n].x - all[$0].x) < 0.01 && abs(all[($0 + 1) % n].x - all[$0].x) < 0.01) }.map { all[$0] }
        guard p.count > 2 else { return }
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        func half(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) / 2 }
        move(to: middle(p[p.count - 1], p[0]))
        for i in p.indices {
            let before = p[(i + p.count - 1) % p.count], corner = p[i], after = p[(i + 1) % p.count]
            addArc(tangent1End: corner, tangent2End: middle(corner, after), radius: min(radius, half(before, corner), half(corner, after)))
        }
        closeSubpath()
    }
}

extension Surah {
    /// The name as it stands over a surah.
    var title: String { "\u{0633}\u{0648}\u{0631}\u{0629} " + info.arabic }
}

// MARK: VoiceOver

extension Stage {
    struct Spoken { let label: String, value: String?, hint: String, frame: CGRect, surah: Surah, ayah: Int, word: Int?, isCurrent: Bool }

    /// What VoiceOver finds: the ayahs in view on the page, or the words of the open ayah.
    func spoken() -> [Spoken] { isOpen ? spokenWords() : spokenPage() }

    private func spokenPage() -> [Spoken] {
        let right = (size.width + column) / 2
        return sections().flatMap { section -> [Spoken] in
            var frames: [Int: CGRect] = [:]
            for word in section.layout.words {
                let y = top - 10 - scroll + section.start + word.baseline
                guard y > top, y < size.height - bottom else { continue }
                let box = CGRect(x: right - word.right - word.width, y: y - section.layout.size, width: word.width, height: section.layout.size * 1.6)
                frames[word.ayah] = frames[word.ayah]?.union(box) ?? box
            }
            return frames.sorted { $0.key < $1.key }.map { ayah, box in
                let isCurrent = section.text.surah == moment.surah && ayah == moment.ayah - 1
                return Spoken(label: "Ayah \(ayah + 1), " + section.text.verses[ayah].map(\.reading.text).joined(separator: " "), value: section.text.surah.info.name,
                              hint: isCurrent ? "Open this ayah" : "Choose this ayah", frame: box, surah: section.text.surah, ayah: ayah + 1, word: nil, isCurrent: isCurrent)
            }
        }
    }

    private func spokenWords() -> [Spoken] {
        guard let text, let place = places()[moment.ayah - 1] else { return [] }
        let block = block(moment.ayah - 1)
        // Nothing is read out that you are about to recite.
        if veil.target == 1 {
            return [Spoken(label: "Your turn", value: "Ayah \(moment.ayah)", hint: "Double tap when you are done", frame: CGRect(x: (size.width - column) / 2, y: place.y, width: column, height: block.height),
                           surah: moment.surah, ayah: moment.ayah, word: nil, isCurrent: true)]
        }
        let current = currentWord(text.verses[moment.ayah - 1])
        return zip(text.verses[moment.ayah - 1], block.words).enumerated().map { i, pair in
            let (word, spot) = pair, y = place.y + spot.baseline
            let rules = TajwidRule.allCases.filter { rule in word.reading.marks.contains { $0.rule == rule } }.map(\.guide.title)
            return Spoken(label: [word.reading.text, word.reading.latin].compactMap { $0 }.joined(separator: ", "), value: rules.isEmpty ? nil : rules.joined(separator: ", "),
                          hint: "Play from this word", frame: CGRect(x: size.width / 2 - spot.center - spot.width / 2, y: y - block.above, width: spot.width, height: block.above + block.below),
                          surah: moment.surah, ayah: moment.ayah, word: i, isCurrent: current == i)
        }
    }
}
