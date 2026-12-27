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
                XCTAssertGreaterThan(recording.timeline.clip, 0)
                let words = Selection(surah: surah, ayah: ayah).words
                XCTAssertFalse(words.isEmpty)
                for word in words {
                    let timing = try XCTUnwrap(word.timing)
                    XCTAssertLessThanOrEqual(Double(timing.upperBound), recording.timeline.clip * 1000 + 2)
                }
            }
        }
        let practice = try await Recitation.make(Selection())
        let tracks = try await practice.asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        let segments = try await track.load(.segments)
        XCTAssertEqual(segments.map(\.isEmpty), [true, false, true, false])
        guard segments.count == 4 else { return }
        let first = try XCTUnwrap(segments[1] as? AVCompositionTrackSegment)
        let last = try XCTUnwrap(segments[3] as? AVCompositionTrackSegment)
        XCTAssertEqual(first.sourceURL?.lastPathComponent, "6222.mp3")
        XCTAssertEqual(first.sourceURL, last.sourceURL)
        for (segment, start) in zip([first, last], practice.timeline.voices) {
            XCTAssertEqual(segment.timeMapping.target.start.seconds, start, accuracy: 0.01)
            XCTAssertEqual(segment.timeMapping.target.duration.seconds, practice.timeline.clip, accuracy: 0.01)
        }
        XCTAssertEqual(practice.asset.duration.seconds, practice.timeline.end, accuracy: 0.01)
        // Your turn is longer than the recitation, with a moment to begin.
        XCTAssertGreaterThan(practice.timeline.turn - practice.timeline.first, practice.timeline.clip + Timeline.wait)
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
            ReadingPosition(Timeline(mode: .practice, clip: 3, pace: 1), elapsed: time).wordIndex(in: words)
        }
        let again = Timeline(mode: .practice, clip: 3, pace: 1).again
        XCTAssertEqual(again, 8.35, accuracy: 0.001)
        XCTAssertNil(active(0))
        XCTAssertNil(active(0.7))
        XCTAssertEqual(active(0.83), 0)
        XCTAssertEqual(active(1.40), 1)
        XCTAssertEqual(active(1.99), 2)
        XCTAssertEqual(active(2.45), 3)
        XCTAssertNil(active(3.45))
        XCTAssertNil(active(3.75))
        XCTAssertNil(active(5.9))
        XCTAssertNil(active(8.2))
        XCTAssertEqual(active(again + 0.08), 0)
        XCTAssertEqual(active(again + 1.24), 2)
        XCTAssertNil(active(12))
        XCTAssertEqual(ReadingPosition(Timeline(mode: .listen, clip: 3), elapsed: 2.05).wordIndex(in: words), 2)
        XCTAssertNil(ReadingPosition(Timeline(mode: .listen, clip: 3), elapsed: 3.75).wordIndex(in: words))
    }

    func testYourTurnRunsAtItsOwnPace() {
        let timeline = Timeline(mode: .practice, clip: 4, pace: 1.5)
        func at(_ time: Double) -> ReadingPosition { ReadingPosition(timeline, elapsed: timeline.first + time) }
        XCTAssertEqual(at(-0.01).phase, .listen)
        XCTAssertEqual(at(0.5).phase, .recall)
        XCTAssertEqual(at(0.5).milliseconds, 0)
        XCTAssertEqual(at(0.5).ready, 0.5, accuracy: 0.001)
        XCTAssertEqual(at(1 + 3).milliseconds, 2000, accuracy: 0.01)
        XCTAssertEqual(at(1 + 6.01).phase, .repeatAyah)
        XCTAssertEqual(at(1 + 6.01).milliseconds, 0)
        XCTAssertEqual(at(1 + 6 + Timeline.back + 4).parts, [1, 1, 1])
        XCTAssertEqual(ReadingPosition(nil, elapsed: 0).parts, [0, 0, 0])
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
        XCTAssertEqual(av.currentTime().seconds, Timeline.lead + 0.8, accuracy: 0.1)
        XCTAssertEqual(player.position.wordIndex(in: verse.words), 2)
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
        XCTAssertEqual(player.position.phase, .recall)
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
        // At the end of a surah the way goes on to the next one.
        XCTAssertTrue(player.isComplete)
        XCTAssertEqual(player.next, Selection(surah: .falaq, ayah: 1, mode: .listen))
        await player.move(1)
        XCTAssertEqual(player.selection.surah, .falaq)
        XCTAssertFalse(player.isComplete)
        XCTAssertFalse(player.isPlaying)
    }

    @MainActor
    private func wait(_ seconds: Double, until isDone: () -> Bool) async throws {
        for _ in 0..<Int(seconds * 20) where !isDone() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(isDone())
    }

    @MainActor
    private func quietPlayer() throws -> RecitationPlayer {
        let av = AVPlayer()
        av.isMuted = true
        return RecitationPlayer(output: av, defaults: try XCTUnwrap(UserDefaults(suiteName: "AyahLoopTests.\(UUID().uuidString)")))
    }

    @MainActor
    func testATurnCanEndEarlyStandStillAndRepeat() async throws {
        let player = try quietPlayer()
        player.rounds = 2
        await player.play()
        try await wait(8) { player.position.phase == .recall && player.position.ready == 1 }
        player.hold(true)
        let held = player.elapsed
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(player.elapsed, held, accuracy: 0.08)
        XCTAssertTrue(player.isPlaying)
        player.hold(false)
        try await wait(3) { player.elapsed > held + 0.2 }
        await player.finishTurn()
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.position.phase, .repeatAyah)
        XCTAssertEqual(player.round, 1)
        try await wait(8) { player.round == 2 }
        XCTAssertEqual(player.selection.ayah, 1)
        try await wait(3) { player.isPlaying && player.position.phase == .listen }
        player.close()
        XCTAssertEqual(player.round, 1)
    }

    @MainActor
    func testATurnCanWaitForATap() async throws {
        let player = try quietPlayer()
        player.turnTime = .untilTapped
        await player.play()
        try await wait(16) { player.isResting }
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.position.phase, .recall)
        await player.play()
        XCTAssertFalse(player.isResting)
        try await wait(3) { player.position.phase == .repeatAyah }
        player.close()
    }
}
