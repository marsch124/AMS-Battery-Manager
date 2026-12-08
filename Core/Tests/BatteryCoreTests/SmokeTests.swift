import XCTest
@testable import BatteryCore

final class SmokeTests: XCTestCase {
    func testWords() {
        XCTAssertEqual(Words.signedWatts(50.9), "+51 W")
        XCTAssertEqual(Words.clock(minutes: 80), "1:20")
        XCTAssertEqual(Words.count(1000), "1,000")
    }
}
