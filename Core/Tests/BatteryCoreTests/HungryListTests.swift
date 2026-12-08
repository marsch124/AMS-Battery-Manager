import XCTest
@testable import BatteryCore

final class HungryListTests: XCTestCase {
    func testTopThreeSummedAndSorted() {
        let rows: [(name: String, energy: Double)] = [("Xcode", 30), ("Spotify", 12), ("Xcode", 10), ("Mail", 1), ("Safari", 5), ("Notes", 4), ("kernel_task", 99)]
        let top = Hungriest.top(rows)
        XCTAssertEqual(top.map(\.name), ["Xcode", "Spotify", "Safari"])
        XCTAssertEqual(top.first?.energy, 40)
    }
}
