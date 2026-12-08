import XCTest
@testable import BatteryCore

final class FillingTests: XCTestCase {
    func testNoBoltWhileTheBatteryEmptiesAtTheCharger() {
        var reading = Reading(whenNew: 8694, fullToday: 6892)
        reading.plugged = true; reading.charging = true; reading.battery = -7
        XCTAssertFalse(reading.filling)
        XCTAssertEqual(Mark(reading: reading, hold: Hold()).sign, .plug)
        reading.battery = 20
        XCTAssertEqual(Mark(reading: reading, hold: Hold()).sign, .bolt)
    }
}
