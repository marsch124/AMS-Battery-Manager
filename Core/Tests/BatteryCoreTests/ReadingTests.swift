import XCTest
@testable import BatteryCore

final class ReadingTests: XCTestCase {
    private func sample() -> [String: Any] {
        [
            "CurrentCapacity": 67, "Voltage": 12473, "Amperage": 4133, "Temperature": 3011, "CycleCount": 212,
            "DesignCapacity": 8694, "NominalChargeCapacity": 7187, "AppleRawCurrentCapacity": 4800,
            "ExternalConnected": true, "IsCharging": true, "FullyCharged": false,
            "BatteryData": ["CellVoltage": [4163, 4150, 4160], "DailyMinSoc": 31, "DailyMaxSoc": 88] as [String: Any],
            "AdapterDetails": ["Watts": 100, "Description": "pd charger"] as [String: Any],
            "PowerTelemetryData": ["SystemPowerIn": 84896, "SystemLoad": 34031] as [String: Any],
            "AvgTimeToEmpty": 65535, "AvgTimeToFull": 95,
        ]
    }

    func testParseReadsTheMacsList() throws {
        let r = try XCTUnwrap(Reading.parse(sample()))
        XCTAssertEqual(r.level, 67)
        XCTAssertTrue(r.plugged); XCTAssertTrue(r.charging); XCTAssertFalse(r.full)
        XCTAssertEqual(r.volts, 12.473, accuracy: 0.0001)
        XCTAssertEqual(r.battery, 4.133 * 12.473, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(r.temperature), 30.11, accuracy: 0.001)
        XCTAssertEqual(r.rounds, 212)
        XCTAssertEqual(r.whenNew, 8694); XCTAssertEqual(r.fullToday, 7187); XCTAssertEqual(r.insideNow, 4800)
        XCTAssertEqual(r.cells, [4.163, 4.150, 4.160])
        XCTAssertEqual(r.charger, Charger(watts: 100, name: "USB-C charger"))
        XCTAssertEqual(try XCTUnwrap(r.chargerGives), 84.896, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(r.macUses), 34.031, accuracy: 0.001)
        XCTAssertNil(r.macSaysToEmpty)          // 65535 = no guess
        XCTAssertEqual(r.macSaysToFull, 95)
        XCTAssertEqual(r.lowToday, 31); XCTAssertEqual(r.highToday, 88)
    }

    func testDischargingCurrentAsHugeUnsignedNumberIsNegative() throws {
        var list = sample()
        list["Amperage"] = UInt64(bitPattern: -1500)
        list["ExternalConnected"] = false; list["IsCharging"] = false
        let r = try XCTUnwrap(Reading.parse(list))
        XCTAssertEqual(r.battery, -1.5 * 12.473, accuracy: 0.001)
        XCTAssertNil(r.charger)                 // no charger when unplugged
    }

    func testListWithoutTheNeededKeysIsNil() {
        XCTAssertNil(Reading.parse(["Foo": 1]))
        XCTAssertNil(Reading.parse(["CurrentCapacity": 50]))   // no voltage
    }

    func testChargerNames() throws {
        var list = sample()
        list["AdapterDetails"] = ["Watts": 70, "Name": "MagSafe 3"] as [String: Any]
        XCTAssertEqual(try XCTUnwrap(Reading.parse(list)).charger, Charger(watts: 70, name: "MagSafe charger"))
        list["AdapterDetails"] = ["Watts": 30, "Description": "something"] as [String: Any]
        XCTAssertEqual(try XCTUnwrap(Reading.parse(list)).charger, Charger(watts: 30, name: "Charger"))
    }

    func testDerivedFigures() {
        XCTAssertEqual(Reading(cells: []).restVolts, 11.46, accuracy: 0.001)
        let r = Reading(fullToday: 7000, cells: [4, 4, 4])
        XCTAssertEqual(r.restVolts, 11.46, accuracy: 0.001)
        XCTAssertEqual(r.wattHoursFull, 7 * 11.46, accuracy: 0.001)
    }

    // MARK: Flow
    func testFlowPluggedWithTheMacsOwnFigures() {
        let f = Flow(Reading(plugged: true, battery: 20, chargerGives: 80, macUses: 60))
        XCTAssertEqual(f.fromCharger, 80); XCTAssertEqual(f.toMac, 60); XCTAssertEqual(f.toBattery, 20)
    }
    func testFlowPluggedWithoutOwnFiguresIsWorkedOut() {
        // Only the charger known: the Mac gets the rest.
        let a = Flow(Reading(plugged: true, battery: 20, chargerGives: 80))
        XCTAssertEqual(a.toMac, 60)
        // Only the Mac's use known: the charger gives that plus the battery's share.
        let b = Flow(Reading(plugged: true, battery: 20, macUses: 60))
        XCTAssertEqual(b.fromCharger, 80)
        // Neither known: the Mac is assumed to use nothing (see report).
        let c = Flow(Reading(plugged: true, battery: 20))
        XCTAssertEqual(c.fromCharger, 20); XCTAssertEqual(c.toMac, 0)
    }
    func testFlowOnBattery() {
        let f = Flow(Reading(plugged: false, battery: -18))
        XCTAssertEqual(f.fromCharger, 0); XCTAssertEqual(f.toMac, 18); XCTAssertEqual(f.toBattery, -18)
        XCTAssertFalse(f.batteryRests)
        XCTAssertTrue(Flow(Reading(battery: 0.4)).batteryRests)
    }

    // MARK: Words
    func testWords() {
        XCTAssertEqual(Words.watts(50.4), "50 W")
        XCTAssertEqual(Words.signedWatts(50.9), "+51 W")
        XCTAssertEqual(Words.signedWatts(-18.2), "\u{2212}18 W")
        XCTAssertEqual(Words.signedWatts(0.3), "0 W")
        XCTAssertEqual(Words.percent(67), "67 %")
        XCTAssertEqual(Words.degrees(30.11), "30°")
        XCTAssertEqual(Words.clock(minutes: 80), "1:20")
        XCTAssertEqual(Words.clock(minutes: -5), "0:00")
        XCTAssertEqual(Words.count(1000), "1,000")
        XCTAssertEqual(Words.count(12), "12")
        XCTAssertEqual(Words.count(-1234567), "\u{2212}1,234,567")
        XCTAssertEqual(Words.timeOfDay(minutes: 425), "07:05")
        XCTAssertEqual(Words.volts(4.163), "4.16 V")
        XCTAssertEqual(Words.hours(2.34), "2.3 h")
        XCTAssertEqual(Words.hours(12.4), "12 h")
    }
}
