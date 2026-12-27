import XCTest
@testable import QuranCore

final class RepeatPlanTests: XCTestCase {
    let range = AyahRange(surah: 1, start: 1, end: 3)

    private func segments(_ steps: [PlaybackStep]) -> [String] {
        steps.compactMap { step -> String? in
            if case let .play(segment, _, _) = step { return segment.description }
            return nil
        }
    }

    func testAyahByAyahWithoutCuesOrGaps() {
        let s = MemorizationSettings(method: .ayahByAyah, repeatsPerAyah: 3, rangeRepeats: 2, recitationGap: 0, spokenCues: false)
        let steps = RepeatPlanner.steps(for: range, settings: s)
        XCTAssertEqual(steps.count, 11)
        XCTAssertEqual(steps[0], .play(segment: AyahRange(surah: 1, start: 1, end: 1), pass: 1, of: 3))
        XCTAssertEqual(steps[9], .play(segment: range, pass: 1, of: 2))
        XCTAssertEqual(steps[10], .play(segment: range, pass: 2, of: 2))
        XCTAssertEqual(segments(steps), ["1:1", "1:1", "1:1", "1:2", "1:2", "1:2", "1:3", "1:3", "1:3", "1:1-3", "1:1-3"])
    }

    func testCuesFrameEachAyah() {
        let s = MemorizationSettings(method: .ayahByAyah, repeatsPerAyah: 3, rangeRepeats: 2, recitationGap: 0, spokenCues: true)
        let steps = RepeatPlanner.steps(for: range, settings: s)
        XCTAssertEqual(steps.count, 16)
        XCTAssertEqual(steps.first, .cue(.ayah(1, times: 3)))
        XCTAssertEqual(steps.last, .cue(.sessionComplete))
        XCTAssertTrue(steps.contains(.cue(.wholeRange(range, times: 2))))
    }

    func testRecitationGapFollowsEveryPass() {
        let s = MemorizationSettings(method: .ayahByAyah, repeatsPerAyah: 3, rangeRepeats: 2, recitationGap: 1, spokenCues: false)
        let steps = RepeatPlanner.steps(for: range, settings: s)
        XCTAssertEqual(steps.count, 22)
        XCTAssertEqual(steps[1], .gap(after: AyahRange(surah: 1, start: 1, end: 1), multiplier: 1))
    }

    func testChainMethodLinksEachNewAyahToTheStart() {
        let s = MemorizationSettings(method: .chain, repeatsPerAyah: 2, rangeRepeats: 5, recitationGap: 0, spokenCues: false)
        let steps = RepeatPlanner.steps(for: range, settings: s)
        XCTAssertEqual(segments(steps), ["1:1", "1:1", "1:2", "1:2", "1:1-2", "1:1-2", "1:3", "1:3", "1:1-3", "1:1-3"])
    }

    func testSingleAyahHasNoJoiningPass() {
        let s = MemorizationSettings(method: .ayahByAyah, repeatsPerAyah: 3, rangeRepeats: 2, recitationGap: 0, spokenCues: false)
        XCTAssertEqual(RepeatPlanner.steps(for: AyahRange(surah: 1, start: 4, end: 4), settings: s).count, 3)
    }

    func testWholeRangePlaysAtLeastOnce() {
        let s = MemorizationSettings(method: .wholeRange, repeatsPerAyah: 9, rangeRepeats: 0, recitationGap: 0, spokenCues: false)
        XCTAssertEqual(RepeatPlanner.steps(for: range, settings: s), [.play(segment: range, pass: 1, of: 1)])
    }

    func testSettingsClampBadValues() {
        let s = MemorizationSettings(repeatsPerAyah: 0, rangeRepeats: -3, recitationGap: -1)
        XCTAssertEqual(s.repeatsPerAyah, 1)
        XCTAssertEqual(s.rangeRepeats, 0)
        XCTAssertEqual(s.recitationGap, 0)
    }

    func testEstimatedDuration() {
        let timeline = AyahTimeline(surah: 1, timings: [
            AyahTiming(ayah: 1, startMs: 0, endMs: 1000),
            AyahTiming(ayah: 2, startMs: 1200, endMs: 3000),
        ])
        let s = MemorizationSettings(method: .ayahByAyah, repeatsPerAyah: 2, rangeRepeats: 1, recitationGap: 0.5, spokenCues: false)
        let steps = RepeatPlanner.steps(for: AyahRange(surah: 1, start: 1, end: 2), settings: s)
        // Plays: 2 x 1000 + 2 x 1800 + 3000 = 8600. Gaps: half of that = 4300.
        XCTAssertEqual(RepeatPlanner.estimatedDurationMs(of: steps, timeline: timeline), 12900)
    }

    func testSkippingMovesToTheNextBlockAndItsCue() {
        let s = MemorizationSettings(method: .ayahByAyah, repeatsPerAyah: 2, rangeRepeats: 1, recitationGap: 0, spokenCues: true)
        let steps = RepeatPlanner.steps(for: AyahRange(surah: 1, start: 1, end: 2), settings: s)
        // 0 cue, 1-2 ayah 1, 3 cue, 4-5 ayah 2, 6 cue, 7 range, 8 complete
        XCTAssertEqual(steps.count, 9)
        XCTAssertEqual(RepeatPlanner.nextBlockIndex(in: steps, after: 1), 3)
        XCTAssertEqual(RepeatPlanner.nextBlockIndex(in: steps, after: 4), 6)
        XCTAssertNil(RepeatPlanner.nextBlockIndex(in: steps, after: 7))
        XCTAssertEqual(RepeatPlanner.blockStartIndex(in: steps, containing: 2), 1)
        XCTAssertEqual(RepeatPlanner.blockStartIndex(in: steps, containing: 5), 4)
        XCTAssertEqual(RepeatPlanner.blockStartIndex(in: steps, containing: 0), 0)
    }

    func testSkippingAcrossGaps() {
        let s = MemorizationSettings(method: .ayahByAyah, repeatsPerAyah: 2, rangeRepeats: 0, recitationGap: 1, spokenCues: false)
        let steps = RepeatPlanner.steps(for: AyahRange(surah: 1, start: 1, end: 2), settings: s)
        // 0 play1, 1 gap1, 2 play1, 3 gap1, 4 play2 ...
        XCTAssertEqual(RepeatPlanner.nextBlockIndex(in: steps, after: 1), 4)
        XCTAssertEqual(RepeatPlanner.blockStartIndex(in: steps, containing: 3), 0)
    }
}
