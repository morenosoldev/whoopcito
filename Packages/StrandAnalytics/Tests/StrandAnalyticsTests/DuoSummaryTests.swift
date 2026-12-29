import XCTest
import WhoopStore
@testable import StrandAnalytics

final class DuoSummaryTests: XCTestCase {
    private func metric(_ day: String, recovery: Double? = nil, strain: Double? = nil) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil,
                    lightMin: nil, disturbances: nil, restingHr: nil, avgHrv: nil,
                    recovery: recovery, strain: strain, exerciseCount: nil)
    }

    func testRecentKeepsOnlyTodayAndYesterday() {
        let out = DuoSummary.recent(
            days: [metric("2026-12-28", recovery: 10), metric("2026-12-29", recovery: 50, strain: 40),
                   metric("2026-12-30", strain: 12.6), metric("2026-12-31", recovery: 99)],
            sleepScores: ["2026-12-29": 81.4],
            today: "2026-12-30")
        XCTAssertEqual(out, [DuoDay(day: "2026-12-29", recovery: 50, strain: 40, sleep: 81),
                             DuoDay(day: "2026-12-30", recovery: nil, strain: 13, sleep: nil)])
    }

    func testRecentCrossesAYearAndClamps() {
        let out = DuoSummary.recent(days: [metric("2026-12-31", recovery: 120, strain: -3)],
                                    sleepScores: [:], today: "2027-01-01")
        XCTAssertEqual(out, [DuoDay(day: "2026-12-31", recovery: 100, strain: 0, sleep: nil)])
    }

    func testRecentDropsEmptyDays() {
        XCTAssertEqual(DuoSummary.recent(days: [metric("2026-12-30")], sleepScores: [:], today: "2026-12-30"), [])
    }

    func testCardCarriesLastNightButNotYesterdaysStrain() {
        let card = DuoSummary.card(from: [DuoDay(day: "2026-12-29", recovery: 60, strain: 70, sleep: 80),
                                          DuoDay(day: "2026-12-30", recovery: nil, strain: 5, sleep: nil)],
                                   today: "2026-12-30")
        XCTAssertEqual(card, DuoCard(recovery: 60, sleep: 80, strain: 5, fromYesterday: true))
    }

    func testCardPrefersToday() {
        let card = DuoSummary.card(from: [DuoDay(day: "2026-12-29", recovery: 60, strain: 70, sleep: 80),
                                          DuoDay(day: "2026-12-30", recovery: 33, strain: nil, sleep: 44)],
                                   today: "2026-12-30")
        XCTAssertEqual(card, DuoCard(recovery: 33, sleep: 44, strain: nil, fromYesterday: false))
    }

    func testCardAcceptsAFriendWhoIsAlreadyOnTomorrow() {
        let card = DuoSummary.card(from: [DuoDay(day: "2026-12-31", recovery: 70, strain: 2, sleep: 90)],
                                   today: "2026-12-30")
        XCTAssertEqual(card, DuoCard(recovery: 70, sleep: 90, strain: 2, fromYesterday: false))
    }

    func testCardIgnoresOldData() {
        XCTAssertTrue(DuoSummary.card(from: [DuoDay(day: "2026-12-27", recovery: 60, strain: 70, sleep: 80)],
                                      today: "2026-12-30").isEmpty)
    }
}
