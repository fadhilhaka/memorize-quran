import XCTest
@testable import QuranCore

final class SchedulerTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    var scheduler: ReviewScheduler { ReviewScheduler(calendar: calendar) }

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testNewPassageIsDueTomorrow() {
        let p = scheduler.newPassage(AyahRange(surah: 67, start: 1, end: 5), on: date(2026, 12, 15))
        XCTAssertEqual(p.dueOn, date(2026, 12, 16, 0))
        XCTAssertEqual(p.intervalDays, 1)
        XCTAssertTrue(p.isRecent)
    }

    func testGoodStretchesTheInterval() {
        let p = scheduler.newPassage(AyahRange(surah: 67, start: 1, end: 5), on: date(2026, 12, 15))
        let r = scheduler.review(p, rating: .good, on: date(2026, 12, 15))
        XCTAssertEqual(r.intervalDays, 3)
        XCTAssertEqual(r.dueOn, date(2026, 12, 18, 0))
        XCTAssertEqual(r.reviewCount, 1)
        XCTAssertNotNil(r.lastReviewed)
    }

    func testAgainResetsAndCountsALapse() {
        var p = scheduler.newPassage(AyahRange(surah: 67, start: 1, end: 5), on: date(2026, 12, 1))
        p.intervalDays = 20
        let r = scheduler.review(p, rating: .again, on: date(2026, 12, 15))
        XCTAssertEqual(r.intervalDays, 1)
        XCTAssertEqual(r.lapses, 1)
        XCTAssertEqual(r.ease, 2.3, accuracy: 0.0001)
    }

    func testHardAndEasy() {
        var p = scheduler.newPassage(AyahRange(surah: 67, start: 1, end: 5), on: date(2026, 12, 1))
        p.intervalDays = 10
        let hard = scheduler.review(p, rating: .hard, on: date(2026, 12, 15))
        XCTAssertEqual(hard.intervalDays, 12)
        XCTAssertEqual(hard.ease, 2.35, accuracy: 0.0001)

        let fresh = scheduler.newPassage(AyahRange(surah: 67, start: 1, end: 5), on: date(2026, 12, 15))
        let easy = scheduler.review(fresh, rating: .easy, on: date(2026, 12, 15))
        XCTAssertEqual(easy.intervalDays, 3)
        XCTAssertEqual(easy.ease, 2.65, accuracy: 0.0001)
    }

    func testEaseNeverFallsBelowFloor() {
        var p = scheduler.newPassage(AyahRange(surah: 1, start: 1, end: 7), on: date(2026, 12, 1))
        for _ in 0..<20 { p = scheduler.review(p, rating: .again, on: date(2026, 12, 15)) }
        XCTAssertEqual(p.ease, 1.3, accuracy: 0.0001)
    }

    func testNextNewLessonFollowsThePath() {
        var progress = HifzProgress(path: .fromEnd, dailyNewAyahs: 5)
        XCTAssertEqual(scheduler.nextNewLesson(in: progress), AyahRange(surah: 114, start: 1, end: 5))

        progress.passages = [scheduler.newPassage(AyahRange(surah: 114, start: 1, end: 6), on: date(2026, 12, 1))]
        XCTAssertEqual(scheduler.nextNewLesson(in: progress), AyahRange(surah: 113, start: 1, end: 5))

        progress.passages = [scheduler.newPassage(AyahRange(surah: 114, start: 1, end: 2), on: date(2026, 12, 1))]
        XCTAssertEqual(scheduler.nextNewLesson(in: progress), AyahRange(surah: 114, start: 3, end: 6))

        progress.passages = [
            scheduler.newPassage(AyahRange(surah: 114, start: 1, end: 2), on: date(2026, 12, 1)),
            scheduler.newPassage(AyahRange(surah: 114, start: 5, end: 5), on: date(2026, 12, 1)),
        ]
        XCTAssertEqual(scheduler.nextNewLesson(in: progress), AyahRange(surah: 114, start: 3, end: 4))

        var forward = HifzProgress(path: .fromStart, dailyNewAyahs: 5)
        forward.passages = [
            scheduler.newPassage(AyahRange(surah: 1, start: 1, end: 7), on: date(2026, 12, 1)),
            scheduler.newPassage(AyahRange(surah: 2, start: 1, end: 3), on: date(2026, 12, 1)),
        ]
        XCTAssertEqual(scheduler.nextNewLesson(in: forward), AyahRange(surah: 2, start: 4, end: 8))
    }

    func testDailyPlanSplitsRecentAndOldAndCapsOldReview() {
        let today = date(2026, 12, 15)
        var a = scheduler.newPassage(AyahRange(surah: 114, start: 1, end: 6), on: date(2026, 12, 14))
        a.dueOn = date(2026, 12, 15, 0)
        var b = scheduler.newPassage(AyahRange(surah: 67, start: 1, end: 30), on: date(2026, 11, 1))
        b.intervalDays = 10
        b.dueOn = date(2026, 12, 14, 0)
        var c = scheduler.newPassage(AyahRange(surah: 78, start: 1, end: 20), on: date(2026, 11, 1))
        c.intervalDays = 14
        c.dueOn = date(2026, 12, 15, 0)
        var d = scheduler.newPassage(AyahRange(surah: 113, start: 1, end: 5), on: date(2026, 12, 14))
        d.dueOn = date(2026, 12, 16, 0)

        let progress = HifzProgress(passages: [a, b, c, d], path: .fromEnd, dailyNewAyahs: 5, dailyManzilAyahs: 40)
        let plan = scheduler.plan(for: progress, on: today)
        XCTAssertEqual(plan.recentReview.map(\.id), [a.id])
        XCTAssertEqual(plan.oldReview.map(\.id), [b.id], "c would go past the 40-ayah budget")
        XCTAssertEqual(plan.newLesson, AyahRange(surah: 112, start: 1, end: 4))
        XCTAssertFalse(plan.isEmpty)
    }

    func testStreak() {
        var progress = HifzProgress()
        XCTAssertEqual(scheduler.streak(in: progress, on: date(2026, 12, 15)), 0)
        progress.activeDays = ["2026-12-13", "2026-12-14", "2026-12-15"]
        XCTAssertEqual(scheduler.streak(in: progress, on: date(2026, 12, 15)), 3)
        XCTAssertEqual(scheduler.streak(in: progress, on: date(2026, 12, 16)), 3, "today not done yet still counts yesterday's run")
        XCTAssertEqual(scheduler.streak(in: progress, on: date(2026, 12, 17)), 0)
        progress.activeDays = ["2026-12-13", "2026-12-15"]
        XCTAssertEqual(scheduler.streak(in: progress, on: date(2026, 12, 15)), 1)
        XCTAssertEqual(scheduler.dayKey(date(2026, 1, 5)), "2026-01-05")
    }

    func testMemorizedPerJuz() {
        let progress = HifzProgress(passages: [
            scheduler.newPassage(AyahRange(surah: 1, start: 1, end: 7), on: date(2026, 12, 1)),
            scheduler.newPassage(AyahRange(surah: 78, start: 1, end: 5), on: date(2026, 12, 1)),
            scheduler.newPassage(AyahRange(surah: 78, start: 3, end: 5), on: date(2026, 12, 2)),
        ])
        let perJuz = progress.memorizedPerJuz
        XCTAssertEqual(perJuz[0], 7)
        XCTAssertEqual(perJuz[29], 5, "overlapping passages count each ayah once")
        XCTAssertEqual(progress.memorizedAyahCount, 12)
    }
}
