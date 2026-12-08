import XCTest
@testable import BatteryCore

final class SteeringTests: XCTestCase {
    private var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func at(_ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Double {
        cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: h, minute: min))!.timeIntervalSince1970
    }
    private let now = 1_800_000_000.0
    private func plugged(_ level: Int = 50, temp: Double = 25) -> Reading { Reading(level: level, plugged: true, charging: true, temperature: temp) }
    private func away(_ level: Int = 50) -> Reading { Reading(level: level, plugged: false) }
    private func decide(_ s: inout Steering, _ r: Reading, at t: Double, fill: Int = 60) -> Steering.Decision {
        s.decide(reading: r, now: t, calendar: cal, minutesToFill: fill)
    }

    // MARK: Hold
    func testHoldNearest() {
        XCTAssertEqual(Hold.nearest(82), 80)
        XCTAssertEqual(Hold.nearest(83), 85)
        XCTAssertEqual(Hold.nearest(100), 100)
        XCTAssertEqual(Hold.nearest(40), 80)
    }
    func testHoldHolding() {
        let hold = Hold(limit: 80)
        XCTAssertTrue(hold.holding(Reading(level: 73, plugged: true, charging: false)))
        XCTAssertFalse(hold.holding(Reading(level: 72, plugged: true, charging: false)))
        XCTAssertFalse(hold.holding(Reading(level: 80, plugged: true, charging: true)))
        XCTAssertFalse(hold.holding(Reading(level: 80, plugged: false)))
        XCTAssertFalse(Hold(supported: false, limit: 80).holding(Reading(level: 80, plugged: true)))
        XCTAssertFalse(Hold(limit: 100).holding(Reading(level: 100, plugged: true)))
    }

    // MARK: Steering.decide
    func testHoldOffMeansOneHundred() {
        var s = Steering(); s.holdOn = false; s.fillOnceSince = now
        let d = decide(&s, plugged(), at: now)
        XCTAssertEqual(d, Steering.Decision(limit: 100, phase: .off))
        XCTAssertNil(s.fillOnceSince)
    }
    func testPlainHoldingIsYourLevel() {
        var s = Steering(); s.level = 85
        XCTAssertEqual(decide(&s, plugged(), at: now), Steering.Decision(limit: 85, phase: .holding))
        s.level = 82
        XCTAssertEqual(decide(&s, plugged(), at: now).limit, 80)
    }
    func testFillOnceEndsWhenTheCableIsPulledAfterSeeingTheCharger() {
        var s = Steering(); s.fillOnceSince = now
        XCTAssertEqual(decide(&s, away(), at: now + 60), Steering.Decision(limit: 100, phase: .fillOnce))  // charger not seen yet
        XCTAssertEqual(decide(&s, plugged(), at: now + 120), Steering.Decision(limit: 100, phase: .fillOnce))
        XCTAssertTrue(s.fillSawCharger)
        XCTAssertEqual(decide(&s, away(), at: now + 3600), Steering.Decision(limit: 80, phase: .holding))
        XCTAssertNil(s.fillOnceSince)
    }
    func testFillOnceIsGivenUpAfterTwelveHours() {
        var s = Steering(); s.fillOnceSince = now
        XCTAssertEqual(decide(&s, away(), at: now + 12 * 3600 - 1).phase, .fillOnce)
        XCTAssertEqual(decide(&s, away(), at: now + 12 * 3600 + 1), Steering.Decision(limit: 80, phase: .holding))
    }
    func testFullByOnceWaitsFillsAndIsDone() {
        var s = Steering(); let deadline = now + 3 * 3600; s.fullByOnce = deadline
        let start = deadline - 3600 - 600
        XCTAssertEqual(decide(&s, plugged(), at: now), Steering.Decision(limit: 80, phase: .fullByWaiting(deadline: deadline, start: start)))
        XCTAssertEqual(decide(&s, plugged(), at: start + 1), Steering.Decision(limit: 100, phase: .fullByFilling(deadline: deadline)))
        XCTAssertEqual(decide(&s, away(), at: start + 600), Steering.Decision(limit: 80, phase: .holding))   // cable pulled: done
        XCTAssertNil(s.fullByOnce); XCTAssertEqual(s.doneFullBy, deadline)
        XCTAssertEqual(decide(&s, plugged(), at: start + 700).phase, .holding)                                // not started again
    }
    func testWeeklyPlanPicksTheRightNextWeekday() {
        var s = Steering(); s.weekly = [6: 7 * 60]              // Fridays 07:00
        XCTAssertEqual(s.nextWeekly(now: at(12, 8, 12), calendar: cal), at(12, 11, 7))   // Tuesday 8 Dec 2026 -> Friday 11 Dec
        s.weekly = [3: 8 * 60]                                  // Tuesdays 08:00
        XCTAssertEqual(s.nextWeekly(now: at(12, 8, 10), calendar: cal), at(12, 8, 8))    // still counts for 3 h after
        XCTAssertEqual(s.nextWeekly(now: at(12, 8, 12), calendar: cal), at(12, 15, 8))   // over: next week
        XCTAssertNil(Steering().nextWeekly(now: now, calendar: cal))
        s.fullByOnce = at(12, 9, 6)                             // the one-off comes first
        XCTAssertEqual(s.deadline(now: at(12, 8, 12), calendar: cal), at(12, 9, 6))
    }
    func testHeatGuardPausesAtThirtyFiveAndResumesBelowThirtyThree() {
        var s = Steering(); s.fillOnceSince = now
        XCTAssertEqual(decide(&s, plugged(temp: 34), at: now).phase, .fillOnce)
        XCTAssertEqual(decide(&s, plugged(temp: 35), at: now + 60), Steering.Decision(limit: 80, phase: .heatPause))
        XCTAssertEqual(decide(&s, plugged(temp: 34), at: now + 120).phase, .heatPause)       // still paused between 33 and 35
        XCTAssertEqual(decide(&s, plugged(temp: 32.9), at: now + 180), Steering.Decision(limit: 100, phase: .fillOnce))
        s.heatGuard = false
        XCTAssertEqual(decide(&s, plugged(temp: 40), at: now + 240).phase, .fillOnce)
    }

    // MARK: Fill time and time left
    func testFillTimeCountsPointsAbove80TwoAndAHalfTimes() {
        // 60 Wh battery, 30 W: one point = 1.2 min. 60 -> 80 = 20 points; 80 -> 100 = 20 x 2.5 = 50 points.
        XCTAssertEqual(FillTime.minutes(from: 60, to: 80, wattHoursFull: 60, watts: 30), 24)
        XCTAssertEqual(FillTime.minutes(from: 80, to: 100, wattHoursFull: 60, watts: 30), 60)
        XCTAssertEqual(FillTime.minutes(from: 70, to: 100, wattHoursFull: 60, watts: 30), 12 + 60)
        XCTAssertEqual(FillTime.minutes(from: 90, to: 80, wattHoursFull: 60, watts: 30), 0)
        XCTAssertEqual(FillTime.typicalWatts(charger: nil, learned: nil), 50)
        XCTAssertEqual(FillTime.typicalWatts(charger: Charger(watts: 140, name: "Charger"), learned: nil), 84, accuracy: 0.001)
        XCTAssertEqual(FillTime.typicalWatts(charger: nil, learned: 33), 33)
    }
    func testSteadyBatteryNeedsTwoMinutesOfSameKindSamples() {
        let n = now
        let few = [Sample(t: n - 60, level: 50, battery: 20, plugged: true), Sample(t: n, level: 50, battery: 30, plugged: true)]
        XCTAssertNil(TimeLeft.steadyBattery(samples: few, now: n, plugged: true))
        let enough = (0...3).map { Sample(t: n - Double(3 - $0) * 60, level: 50, battery: Double(10 * ($0 + 1)), plugged: true) }
        XCTAssertEqual(try XCTUnwrap(TimeLeft.steadyBattery(samples: enough, now: n, plugged: true)), 25, accuracy: 0.001)
        XCTAssertNil(TimeLeft.steadyBattery(samples: enough, now: n, plugged: false))   // other kind
        let mixed = [Sample(t: n - 240, level: 50, battery: 10, plugged: false)] + enough.suffix(2)
        XCTAssertNil(TimeLeft.steadyBattery(samples: mixed, now: n, plugged: true))     // the older kind stops the run
    }
    func testTimeLeftAnswerChargingToAHoldLevel() {
        let r = Reading(level: 60, plugged: true, charging: true, battery: 30, fullToday: 5000, cells: [])
        // 5 Ah x 11.46 V = 57.3 Wh; 20 points at 30 W = 22.9 -> 23 min.
        XCTAssertEqual(TimeLeft.answer(r, steady: 30, target: 80), .full(minutes: 23, at: 80))
        XCTAssertEqual(TimeLeft.answer(Reading(level: 80, plugged: true, charging: true), steady: 30, target: 80), .none)
    }
    func testTimeLeftAnswerChargingToHundred() {
        var r = Reading(level: 60, plugged: true, charging: true, battery: 0.5)
        r.macSaysToFull = 90
        XCTAssertEqual(TimeLeft.answer(r, steady: nil, target: 100), .full(minutes: 90, at: 100))
        r.battery = 30; r.macSaysToFull = nil; r.fullToday = 5000
        guard case .full(_, let at) = TimeLeft.answer(r, steady: nil, target: 100) else { return XCTFail("expected full") }
        XCTAssertEqual(at, 100)
    }
    func testTimeLeftAnswerOnBattery() {
        let r = Reading(level: 50, plugged: false, battery: -20, insideNow: 4000, cells: [])
        // 4 Ah x 11.46 V = 45.84 Wh at 20 W = 2.292 h = 138 min.
        XCTAssertEqual(TimeLeft.answer(r, steady: nil, target: 100), .empty(minutes: 138))
        var guess = Reading(level: 50, plugged: false, battery: 0); guess.macSaysToEmpty = 200
        XCTAssertEqual(TimeLeft.answer(guess, steady: nil, target: 100), .empty(minutes: 200))
        XCTAssertEqual(TimeLeft.answer(Reading(plugged: false), steady: nil, target: 100), .none)
    }
    func testTimeLeftWords() {
        XCTAssertEqual(TimeLeft.words(.none), "")
        XCTAssertEqual(TimeLeft.words(.full(minutes: 80, at: 100)), "full in 1:20")
        XCTAssertEqual(TimeLeft.words(.full(minutes: 23, at: 80)), "at 80 % in 0:23")
        XCTAssertEqual(TimeLeft.words(.empty(minutes: 125)), "2:05 left")
    }

    // MARK: Low Power Mode rule
    func testLowPowerRule() {
        var we = false
        XCTAssertEqual(LowPowerRule.step(auto: true, reading: Reading(level: 21, plugged: false), isOn: false, weSwitched: &we), .none)
        XCTAssertEqual(LowPowerRule.step(auto: false, reading: Reading(level: 20, plugged: false), isOn: false, weSwitched: &we), .none)
        XCTAssertEqual(LowPowerRule.step(auto: true, reading: Reading(level: 20, plugged: false), isOn: false, weSwitched: &we), .switchOn)
        XCTAssertTrue(we)
        // The owner switched it off meanwhile: not on a second time.
        XCTAssertEqual(LowPowerRule.step(auto: true, reading: Reading(level: 15, plugged: false), isOn: false, weSwitched: &we), .none)
        // At the plug: off again only because the app switched it on.
        we = true
        XCTAssertEqual(LowPowerRule.step(auto: true, reading: Reading(level: 15, plugged: true), isOn: true, weSwitched: &we), .switchOff)
        XCTAssertFalse(we)
        XCTAssertEqual(LowPowerRule.step(auto: true, reading: Reading(level: 15, plugged: true), isOn: true, weSwitched: &we), .none)  // the owner's own: left alone
    }

    /// Review 0.1: a fill that has begun stays begun, even when the level climbs faster than the sum expected.
    func testFullByFillStaysBegunOnceItStarted() {
        var plan = Steering()
        let deadline = 100_000.0
        plan.fullByOnce = deadline
        let calendar = Calendar(identifier: .gregorian)
        // 60 minutes to fill: the fill begins 70 minutes before (10 minutes of margin).
        let begun = plan.decide(reading: Reading(level: 80, plugged: true), now: deadline - 69 * 60, calendar: calendar, minutesToFill: 60)
        XCTAssertEqual(begun, Steering.Decision(limit: 100, phase: .fullByFilling(deadline: deadline)))
        // A minute later the level has jumped and only 20 minutes are left to fill: still filling, not back to waiting.
        let later = plan.decide(reading: Reading(level: 93, plugged: true), now: deadline - 68 * 60, calendar: calendar, minutesToFill: 20)
        XCTAssertEqual(later, Steering.Decision(limit: 100, phase: .fullByFilling(deadline: deadline)))
    }

    /// Review 0.1: at the plug the app switches off what it switched on, whatever the Mac says is on right now.
    func testLowPowerSwitchedOffAtThePlugEvenWhenTheMacSaysOff() {
        var we = true
        XCTAssertEqual(LowPowerRule.step(auto: true, reading: Reading(level: 18, plugged: true), isOn: false, weSwitched: &we), .switchOff)
        XCTAssertFalse(we)
    }

    /// Review 0.1: watts measured above 80 % are already the slow ones.
    func testMeasuredWattsAboveEightyAreNotSlowedTwice() {
        XCTAssertEqual(FillTime.minutes(from: 90, to: 100, wattHoursFull: 100, watts: 10, measuredNow: true), 60)
        XCTAssertEqual(FillTime.minutes(from: 90, to: 100, wattHoursFull: 100, watts: 10), 150)
    }
}
