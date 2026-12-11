import XCTest
@testable import BatteryCore

final class CoachTests: XCTestCase {
    private let clock: (Double) -> String = { "T\(Int($0))" }
    private func line(_ r: Reading, hold: Hold = Hold(limit: 80), phase: Steering.Phase = .holding,
                      charger: ChargerCheck.Verdict = .fine, left: TimeLeft.Answer = .none) -> Coach {
        Coach.line(reading: r, hold: hold, phase: phase, charger: charger, left: left, clock: clock)
    }

    func testHot() {
        XCTAssertEqual(line(Reading(plugged: true, charging: true, temperature: 36), phase: .heatPause).text, "Hot (36°). Filling up waits until the battery has cooled.")
        XCTAssertEqual(line(Reading(plugged: true, charging: true, temperature: 36)).text, "Hot (36°) while charging. Give the Mac air, or unplug for a while.")
        let c = line(Reading(plugged: false, temperature: 36))
        XCTAssertEqual(c.text, "The battery is hot (36°). Give the Mac some air."); XCTAssertEqual(c.tone, .harm)
    }
    func testNearlyEmptyAndLow() {
        XCTAssertEqual(line(Reading(level: 10, plugged: false)), Coach(tone: .harm, text: "Nearly empty. Plug in now."))
        XCTAssertEqual(line(Reading(level: 20, plugged: false)), Coach(tone: .note, text: "Getting low. Plug in when you can."))
    }
    /// 0.6.5: a charger at the plug that gives 0 W counts as no power: river from the battery, its own verdict and line.
    func testChargerGivesNoPower() {
        var r = Reading(plugged: true)
        r.chargerGives = 0; r.macUses = 43; r.battery = -44
        XCTAssertTrue(r.noPower); XCTAssertFalse(r.powered)
        XCTAssertEqual(ChargerCheck.verdict(r, steadyBattery: -44), .noPower)
        let flow = Flow(r)
        XCTAssertEqual(flow.fromCharger, 0); XCTAssertEqual(flow.toMac, 43)
        XCTAssertTrue(line(r, charger: .noPower).text.hasPrefix("A charger is plugged in, but no power"))
        XCTAssertEqual(ChargerCheck.verdict(r, steadyBattery: 3, noPowerFor: 5), .fine, "a few seconds of 0 W do not count")
        XCTAssertEqual(ChargerCheck.verdict(r, steadyBattery: 3, noPowerFor: 25), .noPower, "an old battery average does not hide it")
        XCTAssertEqual(line(r, charger: .noPower).tone, .note)
        r.level = 8
        XCTAssertEqual(line(r, charger: .noPower).tone, .harm)
        r.battery = 0
        XCTAssertFalse(r.noPower, "holding with a tiny load is not 'no power'")
        r.battery = -44; r.chargerGives = 60
        XCTAssertFalse(r.noPower)
    }

    func testWeakCharger() {
        XCTAssertEqual(line(Reading(plugged: true), charger: .tooWeak).tone, .note)
        XCTAssertTrue(line(Reading(plugged: true), charger: .tooWeak).text.hasPrefix("This charger gives less"))
    }
    func testHeatPauseWithoutHotReadingStillSaysWait() {
        // Only reachable when the reading cooled below 35 while the pause (until 33) still stands.
        XCTAssertEqual(line(Reading(plugged: true, temperature: 34), phase: .heatPause).text, "Filling up waits until the battery has cooled (34°).")
    }
    func testFillOnce() {
        XCTAssertEqual(line(Reading(level: 50, plugged: true, charging: true), phase: .fillOnce).text, "Filling up to 100 % once. Your level counts again once you unplug.")
        XCTAssertEqual(line(Reading(level: 100, plugged: true, full: true), phase: .fillOnce).text, "Full. Your level counts again once you unplug.")
    }
    func testFullByWaitingAndFilling() {
        XCTAssertEqual(line(Reading(plugged: true), phase: .fullByWaiting(deadline: 200, start: 100)).text, "Holding at 80 % until T100, then filling up for T200.")
        XCTAssertEqual(line(Reading(plugged: true, charging: true), phase: .fullByFilling(deadline: 200)).text, "Filling up, to be full by T200.")
    }
    func testHolding() {
        XCTAssertEqual(line(Reading(level: 80, plugged: true, charging: false)), Coach(tone: .fine, text: "Holding at 80 %. All fine."))
    }
    func testFullAtThePlugWithHoldOff() {
        let c = line(Reading(level: 100, plugged: true, full: true), hold: Hold(limit: 100), phase: .off)
        XCTAssertEqual(c.tone, .note); XCTAssertTrue(c.text.hasPrefix("Full and at the plug."))
    }
    func testNoChargeLimitOnThisMac() {
        XCTAssertTrue(line(Reading(level: 50, plugged: true, charging: true), hold: Hold(supported: false), phase: .off).text.contains("no charge limit"))
    }
    func testWarmWhileCharging() {
        XCTAssertEqual(line(Reading(plugged: true, charging: true, temperature: 31)).text, "A little warm (31°) while charging. Fine, but cooler is kinder.")
    }
    func testCharging() {
        XCTAssertEqual(line(Reading(plugged: true, charging: true), left: .full(minutes: 80, at: 80)).text, "Charging: at 80 % in 1:20.")
        XCTAssertEqual(line(Reading(plugged: true, charging: true)).text, "Charging.")
    }
    func testAtThePlugNotCharging() {
        XCTAssertEqual(line(Reading(level: 50, plugged: true, charging: false)).text, "At the plug. All fine.")
    }
    func testOnBattery() {
        XCTAssertEqual(line(Reading(level: 50, plugged: false), left: .empty(minutes: 125)).text, "On battery, about 2:05 left.")
        XCTAssertEqual(line(Reading(level: 50, plugged: false)).text, "On battery.")
        XCTAssertTrue(line(Reading(level: 50, plugged: false, temperature: 31)).text.hasPrefix("A little warm (31°)."))
    }

    // MARK: Mark
    func testMarkTintAndSign() {
        // The colour tells the level: green above 40, yellow 20 to 40, red under 20; plugged in or not, hot or not.
        XCTAssertEqual(Mark.tint(level: 100), .green); XCTAssertEqual(Mark.tint(level: 41), .green)
        XCTAssertEqual(Mark.tint(level: 40), .yellow); XCTAssertEqual(Mark.tint(level: 20), .yellow)
        XCTAssertEqual(Mark.tint(level: 19), .red); XCTAssertEqual(Mark.tint(level: 0), .red)
        XCTAssertEqual(Mark(reading: Reading(level: 15, plugged: true, charging: true), hold: Hold(limit: 80)).tint, .red)
        XCTAssertEqual(Mark(reading: Reading(level: 50, plugged: true, charging: true, temperature: 36), hold: Hold(limit: 80)).tint, .green)
        let holding = Mark(reading: Reading(level: 80, plugged: true, charging: false), hold: Hold(limit: 80))
        XCTAssertEqual(holding.tint, .green); XCTAssertEqual(holding.sign, .plug)
        let off = Mark(reading: Reading(level: 50, plugged: false), hold: Hold(limit: 80))
        XCTAssertEqual(off.sign, .none); XCTAssertEqual(off.fill, 0.5)
        XCTAssertEqual(Mark(reading: Reading(level: 120), hold: Hold()).fill, 1)
    }
    func testMarkNumberUnder20() {
        // The figure shows next to the mark only under 20 %.
        XCTAssertEqual(Mark.number(level: 19), 19); XCTAssertEqual(Mark.number(level: 3), 3)
        XCTAssertNil(Mark.number(level: 20)); XCTAssertNil(Mark.number(level: 80))
        XCTAssertEqual(Mark(reading: Reading(level: 14, plugged: false), hold: Hold()).number, 14)
    }
    func testSplashOnPlug() {
        XCTAssertTrue(SplashRule.showOnPlug(wasPlugged: false, plugged: true, secondsSinceLast: 999))
        XCTAssertFalse(SplashRule.showOnPlug(wasPlugged: false, plugged: true, secondsSinceLast: 10))   // loose cable
        XCTAssertFalse(SplashRule.showOnPlug(wasPlugged: nil, plugged: true, secondsSinceLast: 999))    // first reading
        XCTAssertFalse(SplashRule.showOnPlug(wasPlugged: true, plugged: true, secondsSinceLast: 999))
        XCTAssertFalse(SplashRule.showOnPlug(wasPlugged: true, plugged: false, secondsSinceLast: 999))  // unplugging
    }
    func testSplashOnUnplug() {
        XCTAssertTrue(SplashRule.showOnUnplug(wasPlugged: true, plugged: false, secondsSinceLast: 999))
        XCTAssertFalse(SplashRule.showOnUnplug(wasPlugged: true, plugged: false, secondsSinceLast: 10))  // loose cable
        XCTAssertFalse(SplashRule.showOnUnplug(wasPlugged: nil, plugged: false, secondsSinceLast: 999))  // first reading
        XCTAssertFalse(SplashRule.showOnUnplug(wasPlugged: false, plugged: true, secondsSinceLast: 999)) // plugging in
    }
    func testSplashOnLow() {
        XCTAssertTrue(SplashRule.showOnLow(wasLevel: 20, level: 19, plugged: false))
        XCTAssertFalse(SplashRule.showOnLow(wasLevel: 19, level: 18, plugged: false))  // already under
        XCTAssertFalse(SplashRule.showOnLow(wasLevel: nil, level: 15, plugged: false))  // first reading
        XCTAssertFalse(SplashRule.showOnLow(wasLevel: 20, level: 19, plugged: true))    // at the plug
        XCTAssertFalse(SplashRule.showOnLow(wasLevel: 25, level: 21, plugged: false))
        XCTAssertFalse(SplashRule.showOnLow(wasLevel: 20, level: 19, plugged: false, secondsSinceLast: 120))  // wobble
    }
    func testMarkHover() {
        let hold = Hold(limit: 80)
        let r1 = Reading(level: 80, plugged: true, charging: false)
        XCTAssertEqual(Mark.hover(reading: r1, flow: Flow(r1), left: .none, hold: hold), "80 % · holding at 80 %")
        let r2 = Reading(level: 50, plugged: true, charging: true, battery: 30)
        XCTAssertEqual(Mark.hover(reading: r2, flow: Flow(r2), left: .full(minutes: 80, at: 80), hold: hold), "50 % · charging +30 W · at 80 % in 1:20")
        let r3 = Reading(level: 50, plugged: true, charging: false)
        XCTAssertEqual(Mark.hover(reading: r3, flow: Flow(r3), left: .none, hold: hold), "50 % · at the plug")
        let r4 = Reading(level: 50, plugged: false, battery: -20)
        XCTAssertEqual(Mark.hover(reading: r4, flow: Flow(r4), left: .empty(minutes: 125), hold: hold), "50 % · on battery \u{2212}20 W · 2:05 left")
    }
}
