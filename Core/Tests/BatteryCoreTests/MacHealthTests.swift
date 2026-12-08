import XCTest
@testable import BatteryCore

final class MacHealthTests: XCTestCase {
    func testTheMacsOwnFigureCounts() throws {
        let json: [String: Any] = ["SPPowerDataType": [["sppower_battery_health_info": ["sppower_battery_health_maximum_capacity": "83 %"]]]]
        XCTAssertEqual(MacHealth.parse(json), 83)
        var reading = Reading(whenNew: 8694, fullToday: 6892)
        XCTAssertEqual(Health.percent(reading), 79)
        reading.macHealth = 83
        XCTAssertEqual(Health.percent(reading), 83)
        XCTAssertEqual(Health.Day(day: "2026-12-08", full: 6892, whenNew: 8694, rounds: 797, mac: 83).percent, 83)
    }
}
