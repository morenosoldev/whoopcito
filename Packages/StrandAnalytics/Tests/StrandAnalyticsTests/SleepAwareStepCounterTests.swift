import XCTest
import WhoopProtocol
@testable import StrandAnalytics

final class SleepAwareStepCounterTests: XCTestCase {
    private func sample(_ ts: Int, _ counter: Int, _ cls: Int? = 1) -> StepSample {
        StepSample(ts: ts, counter: counter, activityClass: cls)
    }
    private func sleep(stages: [StageSegment] = []) -> SleepSession {
        SleepSession(start: 0, end: 100, efficiency: 1, stages: stages, restingHR: nil, avgHRV: nil)
    }

    func testIsolatedBedMotionIsRejected() {
        XCTAssertNil(SleepAwareStepCounter.stepsInWindow([
            sample(0, 0), sample(1, 1), sample(20, 2)
        ], sleepSessions: [sleep()]))
    }

    func testCoherentNightWalkCounts() {
        XCTAssertEqual(SleepAwareStepCounter.stepsInWindow([
            sample(0, 0), sample(1, 2), sample(2, 4), sample(3, 6), sample(4, 8), sample(5, 10)
        ], sleepSessions: [sleep()]), 10)
    }

    func testExplicitWakeGapCountsImmediately() {
        let wake = StageSegment(start: 10, end: 20, stage: "wake")
        XCTAssertEqual(SleepAwareStepCounter.stepsInWindow([
            sample(9, 0), sample(10, 2)
        ], sleepSessions: [sleep(stages: [wake])]), 2)
    }

    func testDiagnosticRejectionReasonsAreSeparated() {
        let count = SleepAwareStepCounter.count([
            sample(0, 100, 0), sample(1, 102, 1), sample(2, 110, 1),
            sample(4, 117, 2), sample(5, 120, 0)
        ], sleepSessions: [])
        XCTAssertEqual(count.totalTicks, 9)
        XCTAssertEqual(count.rejectedActivityClassTicks, 3)
        XCTAssertEqual(count.rejectedImplausibleTicks, 8)
    }

    // MARK: hourly buckets — the split behind the Apple Health step write-back

    private func bucketed(_ samples: [StepSample], sessions: [SleepSession] = [],
                          anchor: Int = 0, width: Int = 3600) -> (total: Int, buckets: [Int: Int]) {
        let acc = SleepAwareStepCounter.Accumulator(sleepSessions: sessions, hasActivityClasses: true,
                                                    bucketAnchor: anchor, bucketSeconds: width)
        acc.acceptPage(samples)
        let total = acc.finish().totalTicks
        return (total, acc.acceptedTicksByBucket)
    }

    func testBucketsSplitByTheLaterSamplesHourAndSumToTheTotal() {
        // 3590->3595 (+10) ends in hour 0; 3595->3600 (+5) and 3600->3610 (+20) end in hour 3600.
        let r = bucketed([sample(3590, 100), sample(3595, 110), sample(3600, 115), sample(3610, 135)])
        XCTAssertEqual(r.buckets, [0: 10, 3600: 25])
        XCTAssertEqual(r.total, 35)
    }

    func testACoherentSleepBoutIsCreditedAtTheTimesItHappened() {
        // Ten ticks at ts 1...5 (two each), in 3 s buckets: ts 1,2 -> bucket 0; ts 3,4,5 -> bucket 3.
        let r = bucketed([sample(0, 0), sample(1, 2), sample(2, 4), sample(3, 6), sample(4, 8), sample(5, 10)],
                         sessions: [sleep()], width: 3)
        XCTAssertEqual(r.buckets, [0: 4, 3: 6])
        XCTAssertEqual(r.total, 10)
    }

    func testRejectedSleepTicksReachNoBucket() {
        let r = bucketed([sample(0, 0), sample(1, 1), sample(20, 2)], sessions: [sleep()])
        XCTAssertTrue(r.buckets.isEmpty)
        XCTAssertEqual(r.total, 0)
    }

    func testASampleBeforeTheAnchorFloorsToTheBucketBelow() {
        XCTAssertEqual(bucketed([sample(7190, 100), sample(7195, 110)], anchor: 7200).buckets, [3600: 10])
    }

    func testBucketsAreOffUnlessAskedFor() {
        let acc = SleepAwareStepCounter.Accumulator(sleepSessions: [], hasActivityClasses: true)
        acc.acceptPage([sample(0, 100), sample(5, 110)])
        XCTAssertEqual(acc.finish().totalTicks, 10)
        XCTAssertTrue(acc.acceptedTicksByBucket.isEmpty)
    }
}
