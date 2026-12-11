import XCTest
@testable import BatteryCore

final class HealthTests: XCTestCase {
    private func day(_ offset: Int, pct: Double) -> Health.Day {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let date = cal.date(byAdding: .day, value: offset, to: cal.date(from: DateComponents(year: 2026, month: 10, day: 1))!)!
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return Health.Day(day: String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!), full: pct * 100, whenNew: 10000, rounds: 100 + offset)
    }

    func testPercentAndVerdictBorders() {
        XCTAssertEqual(Health.percent(Reading(whenNew: 8694, fullToday: 7187)), 83)
        XCTAssertEqual(Health.percent(Reading(whenNew: 8000, fullToday: 8200)), 100)   // capped
        XCTAssertEqual(Health.percent(Reading(whenNew: 0, fullToday: 8200)), 0)
        XCTAssertEqual(Health.verdict(percent: 90), .likeNew)
        XCTAssertEqual(Health.verdict(percent: 89), .good)
        XCTAssertEqual(Health.verdict(percent: 80), .good)
        XCTAssertEqual(Health.verdict(percent: 79), .tired)
        XCTAssertEqual(Health.verdict(percent: 70), .tired)
        XCTAssertEqual(Health.verdict(percent: 69), .worn)
    }

    func testHealthWords() {
        XCTAssertEqual(Health.words(percent: 95, rounds: 10, madeFor: 1000), "Like new.")
        XCTAssertEqual(Health.words(percent: 85, rounds: 10, madeFor: 1000), "Good for its age.")
        XCTAssertTrue(Health.words(percent: 75, rounds: 10, madeFor: 1000).hasPrefix("Getting tired"))
        XCTAssertTrue(Health.words(percent: 60, rounds: 10, madeFor: 1000).hasPrefix("Worn"))
        XCTAssertTrue(Health.words(percent: 95, rounds: 1000, madeFor: 1000).hasSuffix("more rounds than it was made for."))
    }

    func testRecordReplacesTheSameDayAndKeepsOrder() {
        var days = [day(1, pct: 90), day(0, pct: 91)]
        Health.record(&days, today: day(1, pct: 85))
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days.map(\.day), days.map(\.day).sorted())
        XCTAssertEqual(days[1].percent, 85, accuracy: 0.001)
        Health.record(&days, today: day(2, pct: 84))
        XCTAssertEqual(days.count, 3)
    }

    func testForecastNeedsDays() {
        XCTAssertEqual(Health.forecast([]), .needsDays(14))
        XCTAssertEqual(Health.forecast((0..<3).map { day($0, pct: 90) }), .needsDays(11))
    }
    func testForecastSteady() {
        XCTAssertEqual(Health.forecast((0..<20).map { day($0, pct: 85) }), .steady)
    }
    func testForecastBelow() {
        XCTAssertEqual(Health.forecast((0..<20).map { day($0, pct: 79 - Double($0) * 0.01) }), .below)
    }
    func testForecastReaches() {
        // 30 days falling 0.02 % a day from 83 %: last entry 82.42 %, 2.42 / 0.02 = about 121 days after it.
        let days = (0..<30).map { day($0, pct: 83 - 0.02 * Double($0)) }
        guard case .reaches(let n) = Health.forecast(days) else { return XCTFail("expected reaches") }
        XCTAssertEqual(n, 121, accuracy: 2)
    }

    func testForecastWords() {
        XCTAssertEqual(Health.words(.needsDays(1)), "A forecast needs 1 more day of readings.")
        XCTAssertEqual(Health.words(.needsDays(5)), "A forecast needs 5 more days of readings.")
        XCTAssertTrue(Health.words(.steady).hasPrefix("Holding steady"))
        XCTAssertTrue(Health.words(.below).hasPrefix("Already under 80"))
        XCTAssertEqual(Health.words(.reaches(days: 10)), "At this pace it reaches 80 % in about 1 week.")
        XCTAssertEqual(Health.words(.reaches(days: 21)), "At this pace it reaches 80 % in about 3 weeks.")
        XCTAssertEqual(Health.words(.reaches(days: 150)), "At this pace it reaches 80 % in about 5 months.")
        XCTAssertEqual(Health.words(.reaches(days: 800)), "At this pace it reaches 80 % in about 2 years.")
    }

    // MARK: Cells
    func testCells() {
        XCTAssertEqual(Cells.verdict([4.16]), .unknown)
        XCTAssertEqual(Cells.verdict([4.163, 4.150, 4.160]), .even)
        XCTAssertEqual(Cells.verdict([4.20, 4.15, 4.17]), .apart)
        XCTAssertEqual(Cells.verdict([4.20, 4.10, 4.19]), .behind(cell: 2))
        XCTAssertEqual(Cells.spread([4.1, 4.2]), 0.1, accuracy: 0.0001)
        XCTAssertEqual(Cells.spread([]), 0)
        XCTAssertEqual(Cells.word(.unknown), "No word"); XCTAssertEqual(Cells.word(.even), "Even")
        XCTAssertEqual(Cells.word(.apart), "A little apart"); XCTAssertEqual(Cells.word(.behind(cell: 2)), "Cell 2 behind")
    }

    // MARK: Heat
    func testHeatBorders() {
        XCTAssertEqual(Heat.level(nil), .unknown)
        XCTAssertEqual(Heat.level(29.9), .fine)
        XCTAssertEqual(Heat.level(30), .warm)
        XCTAssertEqual(Heat.level(34.9), .warm)
        XCTAssertEqual(Heat.level(35), .hot)
        XCTAssertEqual([Heat.Level.unknown, .fine, .warm, .hot].map(Heat.word), ["No word", "Fine", "Warm", "Hot"])
    }

    // MARK: Charger check
    func testChargerCheck() {
        let big = Charger(watts: 100, name: "USB-C charger"), small = Charger(watts: 30, name: "USB-C charger")
        XCTAssertEqual(ChargerCheck.verdict(Reading(plugged: false), steadyBattery: nil), .none)
        XCTAssertEqual(ChargerCheck.verdict(Reading(plugged: true, charger: big), steadyBattery: 20), .fine)
        XCTAssertEqual(ChargerCheck.verdict(Reading(plugged: true, charger: small), steadyBattery: 20), .small)
        XCTAssertEqual(ChargerCheck.verdict(Reading(plugged: true, charger: big), steadyBattery: -5), .tooWeak)
        XCTAssertEqual(ChargerCheck.verdict(Reading(plugged: true, full: true, charger: big), steadyBattery: -5), .fine)
        XCTAssertEqual([ChargerCheck.Verdict.none, .fine, .small, .tooWeak].map(ChargerCheck.word),
                       ["Nothing plugged in", "Enough for the Mac", "Slow, under 45 W", "Too weak for the Mac"])
    }

    // MARK: Hungriest
    func testHungriestAppName() {
        XCTAssertEqual(Hungriest.appName(path: "/Applications/Invented Editor.app/Contents/MacOS/Invented Editor"), "Invented Editor")
        XCTAssertEqual(Hungriest.appName(path: "/usr/libexec/mds"), "Spotlight")
        XCTAssertEqual(Hungriest.appName(path: "/usr/sbin/inventedd"), "inventedd")
    }
    func testHungriestPick() {
        XCTAssertEqual(Hungriest.pick([("Safari", 10), ("Safari", 8), ("Mail", 12)]), "Safari")   // summed by app
        XCTAssertNil(Hungriest.pick([("Safari", 10), ("Mail", 4)]))                                // nothing stands out
        XCTAssertNil(Hungriest.pick([("kernel_task", 90)]))                                        // skipped
    }
    func testHungriestParseTakesTheLastBlock() {
        let text = "PID POWER\n1 0.0\n2 0.0\nPID POWER\n10 25,5\n11 3.0\nnot a row\n"
        let rows = Hungriest.parse(top: text)
        XCTAssertEqual(rows.map(\.pid), [10, 11])
        XCTAssertEqual(rows.map(\.energy), [25.5, 3.0])
        XCTAssertTrue(Hungriest.parse(top: "").isEmpty)
    }

    // MARK: Other batteries
    func testOtherBatteryParseHeadphonesAndKeyboard() {
        let json: [String: Any] = ["SPBluetoothDataType": [[
            "device_connected": [
                ["Invented Buds": ["device_minorType": "Headphones", "device_batteryLevelLeft": "80%",
                                   "device_batteryLevelRight": "78%", "device_batteryLevelCase": "60%"] as [String: Any]],
                ["Invented Keys": ["device_minorType": "Keyboard", "device_batteryLevelMain": "55%"] as [String: Any]],
            ] as [[String: Any]],
            "device_not_connected": [["Silent Mouse": ["device_minorType": "Mouse"] as [String: Any]]] as [[String: Any]],
        ] as [String: Any]]]
        let found = OtherBattery.parse(bluetooth: json)
        XCTAssertEqual(found.map(\.name), ["Invented Buds", "Invented Keys"])   // the mouse says no level
        XCTAssertEqual(found[0].kind, .headphones)
        XCTAssertEqual(found[0].parts.map(\.label), ["L", "R", "Case"])
        XCTAssertEqual(found[0].lowest, 60)
        XCTAssertEqual(found[0].words, "L 80 · R 78 · Case 60")
        XCTAssertEqual(found[1].kind, .keyboard)
        XCTAssertEqual(found[1].words, "55 %")
    }
    func testOtherBatteryWordsWhenAllPartsEqual() {
        let b = OtherBattery(name: "Invented Buds", kind: .headphones, parts: [(label: "L", percent: 80), (label: "R", percent: 80)])
        XCTAssertEqual(b.words, "80 %")
    }
}
