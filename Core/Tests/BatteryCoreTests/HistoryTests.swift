import XCTest
@testable import BatteryCore

final class HistoryTests: XCTestCase {
    private let now = 1_800_000_000.0   // divisible by 300

    func testAddKeepsOneAMinute() {
        var h = History()
        XCTAssertTrue(h.add(Sample(t: now, level: 50)))
        XCTAssertFalse(h.add(Sample(t: now + 30, level: 50)))
        XCTAssertTrue(h.add(Sample(t: now + 60, level: 50)))
        XCTAssertEqual(h.samples.count, 2)
    }
    func testTidyThinsAfter26HoursAndDropsAfterEightDays() {
        var h = History()
        h.samples.append(Sample(t: now - 9 * 86400, level: 50))                              // too old
        for i in 0..<30 { h.samples.append(Sample(t: now - 27 * 3600 + Double(i) * 60, level: 50)) }   // 30 min, minute by minute, 27 h ago
        for i in 0..<3 { h.samples.append(Sample(t: now - 180 + Double(i) * 60, level: 50)) }          // recent
        h.tidy(now: now)
        XCTAssertEqual(h.samples.count, 6 + 3)     // six five-minute slots + the three recent ones
        XCTAssertFalse(h.samples.contains { now - $0.t > 8 * 86400 })
    }

    func testWeekFiguresHoursAboveEightyHotAndOnBattery() {
        var samples: [Sample] = []
        for i in 0..<30 { samples.append(Sample(t: now + Double(i) * 60, level: 90, battery: 5, temp: 25, plugged: true)) }
        for i in 30..<60 { samples.append(Sample(t: now + Double(i) * 60, level: 70, battery: -20, temp: 36, plugged: false)) }
        let f = WeekFigures.figures(samples, now: now + 3600)
        XCTAssertEqual(f.hoursSeen, 1, accuracy: 1e-9)
        XCTAssertEqual(f.hoursOnBattery, 0.5, accuracy: 1e-9)
        XCTAssertEqual(f.hoursAbove80, 0.5, accuracy: 1e-9)
        XCTAssertEqual(f.hoursHot, 0.5, accuracy: 1e-9)
        XCTAssertEqual(f.wattHoursOut, 10, accuracy: 1e-9)
        XCTAssertEqual(f.lowest, 70); XCTAssertEqual(f.highest, 90)
        XCTAssertEqual(WeekFigures.hoursHot(samples, since: now, now: now + 3600), 0.5, accuracy: 1e-9)
    }
    func testWeekFiguresWarmCountsSeparately() {
        let f = WeekFigures.figures([Sample(t: now, level: 50, temp: 31)], now: now + 60)
        XCTAssertEqual(f.hoursWarm, 60.0 / 3600, accuracy: 1e-9); XCTAssertEqual(f.hoursHot, 0)
    }
    func testWeekFiguresSleepGapCountsForNothing() {
        let samples = [Sample(t: now, level: 50, battery: -20), Sample(t: now + 3600, level: 50, battery: -20)]
        let f = WeekFigures.figures(samples, now: now + 3660)
        XCTAssertEqual(f.hoursSeen, 60.0 / 3600, accuracy: 1e-9)    // only the last minute
        XCTAssertEqual(f.wattHoursOut, 20.0 / 60, accuracy: 1e-9)
    }

    func testGraphLineIsCutAtAGap() {
        let times = [0.0, 60, 120, 1000, 1060]
        let samples = times.map { Sample(t: now - 2000 + $0, level: 50) }
        let pieces = GraphLine.pieces(samples, kind: .level, span: .hour, now: now)
        XCTAssertEqual(pieces.map(\.count), [3, 2])
    }
    func testGraphLineThinsToTheWidthAndSkipsMissingTemperature() {
        let samples = (0..<10).map { Sample(t: now - 600 + Double($0) * 60, level: 50, temp: 0) }
        XCTAssertEqual(GraphLine.pieces(samples, kind: .level, span: .hour, now: now, width: 2).first?.count, 3)
        XCTAssertTrue(GraphLine.pieces(samples, kind: .temperature, span: .hour, now: now).isEmpty)
    }
    func testGraphScale() {
        XCTAssertTrue(GraphLine.scale(kind: .level, values: [50]) == (0, 100))
        XCTAssertTrue(GraphLine.scale(kind: .temperature, values: [28, 31]) == (15, 40))
        XCTAssertTrue(GraphLine.scale(kind: .temperature, values: [10, 45]) == (8, 47))
        let b = GraphLine.scale(kind: .battery, values: [-50, 30]); XCTAssertEqual(b.low, -55, accuracy: 1e-9); XCTAssertEqual(b.high, 55, accuracy: 1e-9)
        XCTAssertTrue(GraphLine.scale(kind: .charger, values: [10]) == (0, 20))
    }
    func testGraphNearest() {
        let samples = [Sample(t: now, level: 1), Sample(t: now + 300, level: 2)]
        XCTAssertEqual(GraphLine.nearest(samples, to: now + 200)?.level, 2)
        XCTAssertNil(GraphLine.nearest(samples, to: now + 2000))
    }
    func testGraphWords() {
        XCTAssertEqual(GraphKind.battery.words(-18.2), "\u{2212}18 W")
        XCTAssertEqual(GraphKind.level.words(67.4), "67 %")
    }
}
