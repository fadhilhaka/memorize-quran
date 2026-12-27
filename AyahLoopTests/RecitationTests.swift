import AVFoundation
import UIKit
import XCTest
@testable import AyahLoop

final class RecitationTests: XCTestCase {
    func testOfflineCatalogAndRecallTimeline() async throws {
        let fontAvailable = await MainActor.run { UIFont(name: "AmiriQuran-Regular", size: 40) != nil }
        XCTAssertTrue(fontAvailable)
        for surah in [Surah.fatihah, .ikhlas, .falaq, .nas] {
            XCTAssertTrue(RecordingLibrary.shared.isComplete(surah))
            for ayah in 1...surah.info.count {
                let recording = try await Recitation.make(Selection(surah: surah, ayah: ayah, mode: .listen))
                XCTAssertGreaterThan(recording.duration, 0)
                let words = Selection(surah: surah, ayah: ayah).words
                XCTAssertFalse(words.isEmpty)
                for word in words {
                    let timing = try XCTUnwrap(word.timing)
                    XCTAssertLessThanOrEqual(Double(timing.upperBound), recording.duration * 1000 + 2)
                }
            }
        }
        let practice = try await Recitation.make(Selection())
        let tracks = try await practice.asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        let segments = try await track.load(.segments)
        XCTAssertEqual(segments.map(\.isEmpty), [false, true, false])
        guard segments.count == 3 else { return }
        let first = try XCTUnwrap(segments[0] as? AVCompositionTrackSegment)
        let last = try XCTUnwrap(segments[2] as? AVCompositionTrackSegment)
        XCTAssertEqual(first.sourceURL?.lastPathComponent, "6222.mp3")
        XCTAssertEqual(first.sourceURL, last.sourceURL)
        for segment in segments {
            XCTAssertEqual(segment.timeMapping.target.duration.seconds, practice.duration / 3, accuracy: 0.01)
        }
    }

    func testCorruptOrOutOfRangeBookmark() throws {
        XCTAssertEqual(Selection.restore(Data([0xff])), Selection())
        XCTAssertEqual(Selection.restore(try JSONEncoder().encode(Selection(surah: .nas, ayah: 7))), Selection())
    }

    func testWordTimingAcrossBothPasses() {
        let words = Selection().words
        XCTAssertEqual(words.map(\.text).joined(separator: " "), "قُلْ هُوَ ٱللَّهُ أَحَدٌ")
        XCTAssertEqual(words.compactMap(\.latin).joined(separator: " "), "qul huwa allāhu aḥadun")
        XCTAssertEqual(Selection(surah: .fatihah, ayah: 6).words[1].latin, "aṣ-ṣirāṭa")
        XCTAssertEqual(Selection(surah: .nas, ayah: 1).words[3].latin, "an-nāsi")
        XCTAssertEqual(words.last?.marks.last?.rule, .qalqalah)
        func active(_ time: Double) -> Int? {
            ReadingPosition(mode: .practice, elapsed: time, duration: 9).wordIndex(in: words)
        }
        XCTAssertNil(active(0))
        XCTAssertEqual(active(0.08), 0)
        XCTAssertEqual(active(0.65), 1)
        XCTAssertEqual(active(1.24), 2)
        XCTAssertEqual(active(1.70), 3)
        XCTAssertNil(active(2.7))
        XCTAssertNil(active(3))
        XCTAssertNil(active(4.24))
        XCTAssertNil(active(5.999))
        XCTAssertEqual(active(6.08), 0)
        XCTAssertEqual(active(7.24), 2)
        XCTAssertNil(active(9))
        XCTAssertEqual(ReadingPosition(mode: .listen, elapsed: 1.3, duration: 3).wordIndex(in: words), 2)
        XCTAssertNil(ReadingPosition(mode: .listen, elapsed: 3, duration: 3).wordIndex(in: words))
    }

    @MainActor
    func testIncompleteSurahShowsAnErrorAndNeverPlays() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AyahLoopTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Everything but the third ayah.
        let library = RecordingLibrary(folder: folder, origin: URL(fileURLWithPath: "/"), bundled: {
            $0 == 6224 ? nil : Bundle.main.url(forResource: String($0), withExtension: "mp3")
        })
        let av = AVPlayer()
        av.isMuted = true
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "AyahLoopTests.\(UUID().uuidString)"))
        let player = RecitationPlayer(output: av, defaults: defaults, library: library)
        let ok = await player.play()
        XCTAssertFalse(ok)
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(av.currentItem)
        XCTAssertEqual(player.selection, Selection())
        XCTAssertTrue(try XCTUnwrap(player.problem).contains("Al-Ikhlas"))
        player.clearProblem()
        XCTAssertNil(player.problem)
    }

    @MainActor
    func testPlayFromWordAndPause() async throws {
        let av = AVPlayer()
        av.isMuted = true
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "AyahLoopTests.\(UUID().uuidString)"))
        let player = RecitationPlayer(output: av, defaults: defaults)
        let verse = player.selection
        XCTAssertFalse(player.hasStarted)
        let ok = await player.play(fromWord: 2, in: verse)
        XCTAssertTrue(ok)
        player.pause()
        XCTAssertTrue(player.hasStarted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(av.currentTime().seconds, 0.8, accuracy: 0.1)
        XCTAssertEqual(player.readingPosition.wordIndex(in: verse.words), 2)
        await player.move(1)
        let stale = await player.play(fromWord: 2, in: verse)
        XCTAssertFalse(stale)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.progress, 0)
    }

    @MainActor
    func testPlaybackPauseSkipAndRestore() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "AyahLoopTests.\(UUID().uuidString)"))
        let av = AVPlayer()
        av.isMuted = true
        let player = RecitationPlayer(output: av, defaults: defaults)
        XCTAssertFalse(player.isPlaying)
        let ok = await player.play()
        XCTAssertTrue(ok)
        for _ in 0..<120 {
            if player.progress > 0.36 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertGreaterThan(player.progress, 1.0 / 3)
        XCTAssertLessThan(player.progress, 2.0 / 3)
        player.pause()
        let paused = av.currentTime().seconds
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(av.currentTime().seconds, paused, accuracy: 0.08)
        await player.move(1)
        XCTAssertEqual(player.selection.ayah, 2)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(Selection.restore(defaults.data(forKey: "selection")), player.selection)
        let last = Selection(surah: .ikhlas, ayah: 4, mode: .listen)
        await player.select(last, play: true)
        for _ in 0..<130 {
            if !player.isPlaying { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertNil(player.problem)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.selection.ayah, 1)
        XCTAssertEqual(player.selection.mode, .listen)
        XCTAssertFalse(player.hasStarted)
    }
}
