import XCTest
@testable import BatteryCore

final class NoticesTests: XCTestCase {
    private let all = Set(Notice.Kind.allCases)
    private func step(_ m: inout NoticeMemory, _ r: Reading, hold: Hold = Hold(limit: 80), phase: Steering.Phase = .holding,
                      charger: ChargerCheck.Verdict = .fine, at now: Double, on: Set<Notice.Kind>? = nil) -> [Notice.Kind] {
        NoticeRules.step(&m, reading: r, hold: hold, phase: phase, charger: charger, now: now, on: on ?? all).map(\.kind)
    }

    func testLowOnceAndRearms() {
        var m = NoticeMemory()
        XCTAssertEqual(step(&m, Reading(level: 20, plugged: false), at: 0), [.low])
        XCTAssertEqual(step(&m, Reading(level: 19, plugged: false), at: 60), [])
        XCTAssertEqual(step(&m, Reading(level: 24, plugged: false), at: 120), [])
        XCTAssertEqual(step(&m, Reading(level: 20, plugged: false), at: 180), [])           // not yet re-armed
        XCTAssertEqual(step(&m, Reading(level: 25, plugged: false), at: 240), [])           // +5 re-arms
        XCTAssertEqual(step(&m, Reading(level: 20, plugged: false), at: 300), [.low])
        XCTAssertEqual(step(&m, Reading(level: 20, plugged: true, charging: true), at: 360), [])   // the plug re-arms
        XCTAssertEqual(step(&m, Reading(level: 20, plugged: false), at: 420), [.low])
    }
    func testReachedHoldingOnce() {
        var m = NoticeMemory()
        let r = Reading(level: 80, plugged: true, charging: false)
        XCTAssertEqual(NoticeRules.step(&m, reading: r, hold: Hold(limit: 80), phase: .holding, charger: .fine, now: 0, on: all).first?.text, "Holding at 80 %.")
        XCTAssertEqual(step(&m, r, at: 60), [])
    }
    func testReachedFullWithoutALimit() {
        var m = NoticeMemory()
        let r = Reading(level: 100, plugged: true, charging: false, full: true)
        XCTAssertEqual(NoticeRules.step(&m, reading: r, hold: Hold(limit: 100), phase: .off, charger: .fine, now: 0, on: all).first?.text, "The battery is full.")
    }
    func testStoppedNeedsThreeMinutesAndIsToldOnce() {
        var m = NoticeMemory()
        let r = Reading(level: 50, plugged: true, charging: false)
        XCTAssertEqual(step(&m, r, at: 0), [])
        XCTAssertEqual(step(&m, r, at: 179), [])
        XCTAssertEqual(step(&m, r, at: 180), [.stopped])
        XCTAssertEqual(step(&m, r, at: 400), [])
    }
    func testWeakChargerOnce() {
        var m = NoticeMemory()
        let r = Reading(level: 50, plugged: true, charging: true, charger: Charger(watts: 30, name: "USB-C charger"))
        let first = NoticeRules.step(&m, reading: r, hold: Hold(limit: 80), phase: .holding, charger: .tooWeak, now: 0, on: all)
        XCTAssertEqual(first.map(\.kind), [.weakCharger]); XCTAssertTrue(first[0].text.contains("(30 W)"))
        XCTAssertEqual(step(&m, r, charger: .tooWeak, at: 60), [])
    }
    func testHotNeedsFiveMinutesAndStaysQuietSixHours() {
        var m = NoticeMemory()
        let r = Reading(level: 60, plugged: false, temperature: 36)
        XCTAssertEqual(step(&m, r, at: 0), [])
        XCTAssertEqual(step(&m, r, at: 299), [])
        XCTAssertEqual(step(&m, r, at: 300), [.hot])
        XCTAssertEqual(step(&m, r, at: 301), [])
        XCTAssertEqual(step(&m, r, at: 300 + 6 * 3600 - 1), [])
        XCTAssertEqual(step(&m, r, at: 300 + 6 * 3600), [.hot])
    }
    func testSwitchedOffKindsSendNothing() {
        var m = NoticeMemory()
        XCTAssertEqual(step(&m, Reading(level: 10, plugged: false), at: 0, on: []), [])
        XCTAssertEqual(step(&m, Reading(level: 10, plugged: false), at: 60, on: [.hot]), [])
    }

    func testOthersOnceAgainAfterTwentyHoursAndAfterCharging() {
        var m = NoticeMemory()
        func buds(_ l: Int) -> [OtherBattery] { [OtherBattery(name: "Invented Buds", kind: .headphones, parts: [(label: "L", percent: l), (label: "R", percent: 40)])] }
        let first = NoticeRules.others(&m, batteries: buds(14), now: 0, on: all)
        XCTAssertEqual(first.map(\.text), ["Invented Buds: L 14 · R 40."])
        XCTAssertTrue(NoticeRules.others(&m, batteries: buds(14), now: 3600, on: all).isEmpty)
        XCTAssertEqual(NoticeRules.others(&m, batteries: buds(14), now: 20 * 3600, on: all).count, 1)
        _ = NoticeRules.others(&m, batteries: [OtherBattery(name: "Invented Buds", kind: .headphones, parts: [(label: "", percent: 90)])], now: 21 * 3600, on: all)
        XCTAssertEqual(NoticeRules.others(&m, batteries: buds(10), now: 22 * 3600, on: all).count, 1)   // charged meanwhile: told at once
        XCTAssertTrue(NoticeRules.others(&m, batteries: buds(5), now: 99 * 3600, on: []).isEmpty)
    }

    // MARK: Housekeeping
    func testOneCopy() {
        let me = OneCopy.Copy(started: 100, pid: 50)
        let others = [OneCopy.Copy(started: 90, pid: 900), OneCopy.Copy(started: 100, pid: 40), OneCopy.Copy(started: 100, pid: 60), OneCopy.Copy(started: 110, pid: 10)]
        XCTAssertEqual(OneCopy.earlier(than: me, among: others).map(\.pid), [900, 40])
    }
    func testKeeper() {
        XCTAssertTrue(Keeper.handsOver(wanted: true, openedByKeeper: false, plain: false, inApplications: true))
        XCTAssertFalse(Keeper.handsOver(wanted: false, openedByKeeper: false, plain: false, inApplications: true))
        XCTAssertFalse(Keeper.handsOver(wanted: true, openedByKeeper: true, plain: false, inApplications: true))
        XCTAssertFalse(Keeper.handsOver(wanted: true, openedByKeeper: false, plain: true, inApplications: true))
        XCTAssertFalse(Keeper.handsOver(wanted: true, openedByKeeper: false, plain: false, inApplications: false))
        let plist = Keeper.plist(executable: "/Applications/Invented.app/x", bundleID: "com.example.invented")
        XCTAssertEqual(plist["Label"] as? String, Keeper.label)
        XCTAssertEqual(plist["ProgramArguments"] as? [String], ["/Applications/Invented.app/x", "--keeper"])
        XCTAssertEqual((plist["KeepAlive"] as? [String: Bool])?["SuccessfulExit"], false)
    }
    func testBarPlaceNeedsRepair() {
        XCTAssertFalse(BarPlace.needsRepair(saved: nil, visible: false, unseenSeconds: 99))
        XCTAssertFalse(BarPlace.needsRepair(saved: 1500, visible: true, unseenSeconds: 99))
        XCTAssertFalse(BarPlace.needsRepair(saved: 900, visible: false, unseenSeconds: 99))
        XCTAssertFalse(BarPlace.needsRepair(saved: 1500, visible: false, unseenSeconds: 9))
        XCTAssertTrue(BarPlace.needsRepair(saved: 1500, visible: false, unseenSeconds: 10))
    }
    func testNoticeKindsHaveTitles() {
        XCTAssertEqual(Set(Notice.Kind.allCases.map(\.title)).count, Notice.Kind.allCases.count)
    }
}
