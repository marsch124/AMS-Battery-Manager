import XCTest
@testable import BatteryCore

final class TruthRunTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)

    /// The four steps, one after the other, then your level again with the result kept.
    func testTheFourStepsThenYourLevel() {
        var plan = Steering()
        plan.truth = TruthRun(now: 0, healthBefore: 83)
        var reading = Reading(level: 80, plugged: true, charging: true)
        reading.whenNew = 100; reading.fullToday = 84
        XCTAssertEqual(plan.decide(reading: reading, now: 10, calendar: calendar, minutesToFill: 30).phase, .truthRun(.fill))
        reading.level = 100; reading.charging = false
        XCTAssertEqual(plan.decide(reading: reading, now: 20, calendar: calendar, minutesToFill: 0), .init(limit: 100, phase: .truthRun(.rest)))
        XCTAssertEqual(plan.decide(reading: reading, now: 20 + 3600, calendar: calendar, minutesToFill: 0).phase, .truthRun(.drain))
        reading.plugged = false; reading.level = 10
        XCTAssertEqual(plan.decide(reading: reading, now: 9000, calendar: calendar, minutesToFill: 0).phase, .truthRun(.refill))
        reading.plugged = true; reading.level = 100
        let back = plan.decide(reading: reading, now: 20000, calendar: calendar, minutesToFill: 0)
        XCTAssertEqual(back, .init(limit: 80, phase: .holding))
        XCTAssertNil(plan.truth)
        XCTAssertEqual(plan.truthLast, TruthRun.Result(at: 20000, before: 83, after: 84))
        XCTAssertEqual(plan.truthJustDone, plan.truthLast)
    }

    /// A run that never ends is given up after a week, without a result.
    func testGivenUpAfterAWeek() {
        var plan = Steering()
        plan.truth = TruthRun(now: 0, healthBefore: 83)
        _ = plan.decide(reading: Reading(level: 50, plugged: false), now: 8 * 86400, calendar: calendar, minutesToFill: 0)
        XCTAssertNil(plan.truth)
        XCTAssertNil(plan.truthLast)
    }

    /// Due two weeks after first use, then every 90 days.
    func testWhenItIsDue() {
        XCTAssertFalse(TruthRun.due(last: nil, firstSeen: 0, now: 13 * 86400))
        XCTAssertTrue(TruthRun.due(last: nil, firstSeen: 0, now: 14 * 86400))
        let last = TruthRun.Result(at: 0, before: 83, after: 84)
        XCTAssertFalse(TruthRun.due(last: last, firstSeen: 0, now: 89 * 86400))
        XCTAssertTrue(TruthRun.due(last: last, firstSeen: 0, now: 90 * 86400))
    }
}
