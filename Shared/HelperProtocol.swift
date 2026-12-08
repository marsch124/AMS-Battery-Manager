import Foundation

/// What the app may ask the helper to do. Nothing else: only Low Power Mode on battery, one wake-up time, and the charger light.
@objc protocol BatteryHelperProtocol {
    /// The helper's own version, so the app notices an old one.
    func version(reply: @escaping (String) -> Void)
    /// Switches Low Power Mode on or off for battery power (the Mac runs `pmset -b lowpowermode 1` or `0`, or `-b powermode` on a Mac that lists that word).
    func setLowPowerOnBattery(_ on: Bool, reply: @escaping (Bool, String) -> Void)
    /// Reads it back. First answer: could the helper read it. Second: is it on.
    func lowPowerOnBattery(reply: @escaping (Bool, Bool, String) -> Void)
    /// Asks the Mac to wake up at that time. Only between 1 minute and 8 days ahead.
    /// The helper remembers this one wake, so it can cancel exactly this one later.
    func scheduleWake(_ at: Date, reply: @escaping (Bool, String) -> Void)
    /// Cancels the wake this helper scheduled. Wakes made by anything else are never touched.
    func cancelWake(reply: @escaping (Bool, String) -> Void)
    /// Sets the light on the charger cable (SMC key ACLC). Only the codes in `HelperInfo.lightCodes` are accepted.
    /// Answer: does the Mac now hold that code (read back), and a few words when not.
    func setChargerLight(_ code: Int, reply: @escaping (Bool, String) -> Void)
}

enum HelperInfo {
    /// Also the helper's file name and the name of its start order.
    static let label = "com.schabbauer.AMSBatteryManager.helper"
    /// Raised whenever the helper's own code changes; the app then offers to update the helper.
    static let version = "2"
    /// The SMC key of the charger light, and the only codes ever written to it:
    /// 0 = the Mac decides again, 1 = off, 3 = green, 4 = amber (batt: pkg/smc/magsafe.go; values 5-7 are error blinks, not used).
    static let lightKey = "ACLC"
    static let lightCodes: [Int] = [0, 1, 3, 4]
    static let appID = "com.schabbauer.AMSBatteryManager"
    static let team = "D24ENP83QQ"
    static let toolPath = "/Library/PrivilegedHelperTools/\(label)"
    static let orderPath = "/Library/LaunchDaemons/\(label).plist"
    static let logPath = "/Library/Logs/AMS Battery Manager/helper.log"
    /// Where the helper remembers the one wake it scheduled (only root can change it).
    static let wakeFilePath = "/Library/Application Support/AMS Battery Manager/wake.txt"

    /// Only the real app, signed by its maker, may talk to the helper.
    static var appRequirement: String {
        "identifier \"\(appID)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }
    /// Only the real helper is the one the app talks to.
    static var helperRequirement: String {
        "identifier \"\(label)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }
}
