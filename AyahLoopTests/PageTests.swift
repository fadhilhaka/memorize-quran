import SwiftUI
import XCTest
@testable import AyahLoop

/// The page has to show the whole text: every word once, in order, in shapes of the Quran font.
final class PageTests: XCTestCase {
    func testEveryWordStandsOnThePageOnceAndInOrder() throws {
        for surah in Surah.allCases {
            let text = try XCTUnwrap(SurahText(surah))
            let page = PageLayout(verses: text.verses.map { $0.map(\.width) }, width: 354, sizes: [25, 26, 27])
            XCTAssertEqual(page.words.map { [$0.ayah, $0.index] }, text.verses.enumerated().flatMap { ayah, words in words.indices.map { [ayah, $0] } }, "\(surah.info.name)")
            XCTAssertEqual(page.marks.map(\.ayah), Array(0..<surah.info.count))
            for (word, next) in zip(page.words, page.words.dropFirst()) {
                if word.line == next.line {
                    XCTAssertGreaterThan(next.right, word.right + word.width, "Words overlap in \(surah.info.name) \(word.ayah + 1)")
                } else {
                    XCTAssertEqual(next.line, word.line + 1)
                }
            }
            for word in page.words {
                XCTAssertGreaterThan(word.right, -0.01)
                XCTAssertEqual(word.stretch, 1, accuracy: 0.0351)
                XCTAssertLessThan(word.right + word.width, 354.01, "\(surah.info.name) \(word.ayah + 1) runs over the edge")
            }
            // All lines but the last reach both edges.
            let ends = Dictionary(page.words.map { ($0.line, $0.right) }, uniquingKeysWith: min)
            XCTAssertTrue(ends.filter { $0.key < page.lineCount - 1 }.allSatisfy { abs($0.value) < 0.01 }, "\(surah.info.name) has a short line")
        }
    }

    func testAnOpenAyahKeepsItsWordsInOrder() throws {
        for (surah, ayah) in [(Surah.ikhlas, 1), (.fatihah, 7), (Surah(rawValue: 2)!, 282), (Surah(rawValue: 20)!, 1), (Surah(rawValue: 55)!, 13)] {
            let words = try XCTUnwrap(SurahText(surah)).verses[ayah - 1]
            let metrics = words.map { word in
                let ink = InkFont.quran.word(word.reading.text, marks: word.reading.marks)
                return AyahBlock.Metric(width: ink.width, top: ink.box.minY, bottom: ink.box.maxY)
            }
            for hints in [nil, words.map { InkFont.hint.width($0.reading.latin ?? "") * 14.5 }] {
                let block = AyahBlock(words: metrics, hints: hints, width: 354)
                XCTAssertEqual(block.words.count, words.count)
                for (word, next) in zip(block.words, block.words.dropFirst()) {
                    XCTAssertTrue(next.line == word.line + 1 || next.line == word.line && next.center - next.width / 2 > word.center + word.width / 2 && next.restCenter > word.restCenter)
                }
                for word in block.words { XCTAssertLessThan(abs(word.center) + word.width / 2, 177.01) }
                XCTAssertGreaterThan(block.mark.center, block.words[words.count - 1].center)
            }
        }
    }

    func testTheFontsHaveEveryLetter() {
        var words = Set<String>(), hints = Set<String>()
        for surah in Surah.allCases {
            let page = ReadingBook.shared.page(surah)
            words.formUnion(page?.basmalah?.components(separatedBy: " ") ?? [])
            for word in page?.verses.flatMap({ $0 }) ?? [] { words.insert(word.text); hints.insert(word.latin ?? "") }
        }
        XCTAssertGreaterThan(words.count, 18_000)
        XCTAssertEqual(words.filter { !InkFont.quran.covers($0) }, [])
        XCTAssertEqual(hints.filter { !InkFont.hint.covers($0) }, [])
        XCTAssertEqual(Surah.allCases.filter { !InkFont.kufi.covers($0.title) || !InkFont.quran.covers($0.info.arabic) }.map(\.info.name), [])
        XCTAssertTrue(InkFont.quran.covers("\u{660}\u{661}\u{662}\u{663}\u{664}\u{665}\u{666}\u{667}\u{668}\u{669}"))
    }

    /// The stroke under a small alif is drawn, but it changes nothing in the text.
    func testTheTextIsDrawnUnchanged() {
        var strokes = 0
        for surah in Surah.allCases {
            for word in ReadingBook.shared.verses(surah).flatMap({ $0 }) {
                let (drawn, places) = InkFont.seated(word.text), signs = Array(drawn.utf16)
                XCTAssertEqual(signs.count, places.count)
                let own = zip(signs, places).filter { $0.1 >= 0 }
                XCTAssertEqual(own.map(\.0), Array(word.text.utf16))
                XCTAssertEqual(own.map(\.1), Array(0..<word.text.utf16.count))
                for (sign, place) in zip(signs, places) where place < 0 { XCTAssertEqual(sign, 0x640); strokes += 1 }
            }
        }
        XCTAssertEqual(strokes, 5912)
    }

    func testColoredPartsMakeUpTheWholeWord() {
        for word in Selection(surah: .fatihah, ayah: 7).words where !word.marks.isEmpty {
            let ink = InkFont.quran.word(word.text, marks: word.marks), plain = InkFont.quran.word(word.text)
            let parts = ink.parts.reduce(CGRect.null) { $0.union($1.path.cgPath.boundingBoxOfPath) }
            XCTAssertEqual(parts.width, ink.box.width, accuracy: 0.001)
            XCTAssertEqual(ink.box, plain.box)
            XCTAssertTrue(ink.parts.contains { $0.family != nil })
        }
    }

    @MainActor
    func testTheStageFollowsTheRecitation() throws {
        let stage = Stage()
        stage.add(try XCTUnwrap(SurahText(.ikhlas)))
        var now = Moment(surah: .ikhlas, ayah: 1)
        stage.advance(0.016, to: now)
        XCTAssertFalse(stage.isOpen)
        XCTAssertEqual(stage.spoken().first?.isCurrent, true)
        now.hasStarted = true; now.isPlaying = true; now.length = 2978; now.milliseconds = 1300
        for _ in 0..<120 { stage.advance(1 / 60, to: now) }
        XCTAssertTrue(stage.isOpen)
        XCTAssertEqual(stage.spoken().map(\.isCurrent), [false, false, true, false])
        for (i, word) in stage.spoken().enumerated() {
            let hit = try XCTUnwrap(stage.hit(CGPoint(x: word.frame.midX, y: word.frame.midY)))
            XCTAssertEqual([hit.ayah, hit.word], [1, i])
        }
        // At the end the ayah goes back to its place before the next one is chosen, and then everything rests.
        now = Moment(surah: .ikhlas, ayah: 2)
        stage.advance(1 / 60, to: now)
        XCTAssertEqual(stage.moment.ayah, 1)
        for _ in 0..<240 { stage.advance(1 / 60, to: now) }
        XCTAssertEqual(stage.moment.ayah, 2)
        XCTAssertTrue(stage.isStill)
    }
}
