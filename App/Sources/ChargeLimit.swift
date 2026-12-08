import BatteryCore
import Foundation

/// The Mac's own charge limit (System Settings › Battery › Charging, macOS 26.4 and later), read and set through
/// the same door System Settings uses. No password and no helper: the Mac itself holds the level, also asleep.
///
/// The door is not a public one, so every step is checked first: a Mac without it simply has no limit to hold,
/// and the app says so instead of failing.
final class ChargeLimit {
    private let client: NSObject?
    /// Every call waits its turn here, off the main thread: a slow answer never freezes the menu bar.
    private let queue = DispatchQueue(label: "com.schabbauer.AMSBatteryManager.chargeLimit")

    private typealias ErrorSlot = AutoreleasingUnsafeMutablePointer<NSError?>?
    private typealias ReadByte = @convention(c) (AnyObject, Selector, ErrorSlot) -> UInt8
    private typealias ReadWord = @convention(c) (AnyObject, Selector, ErrorSlot) -> UInt64
    private typealias ReadObject = @convention(c) (AnyObject, Selector, ErrorSlot) -> Unmanaged<AnyObject>?
    private typealias WriteByte = @convention(c) (AnyObject, Selector, UInt8, ErrorSlot) -> Bool
    private typealias Act = @convention(c) (AnyObject, Selector, ErrorSlot) -> Bool
    private typealias Ask = @convention(c) (AnyObject, Selector) -> Bool

    private static let needed = ["isMCLSupported", "getMCLLimitWithError:", "setMCLLimit:error:", "isMCLCurrentlyEnabled:",
                                 "availableChargeLimitsWithError:"]

    init() {
        dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW)
        guard let kind = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type,
              Self.needed.allSatisfy({ kind.instancesRespond(to: NSSelectorFromString($0)) }),
              kind.instancesRespond(to: NSSelectorFromString("initWithClientName:")),
              let empty = (kind as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue(),
              let made = empty.perform(NSSelectorFromString("initWithClientName:"), with: "AMSBatteryManager" as NSString)?
                  .takeUnretainedValue() as? NSObject else {
            client = nil
            return
        }
        client = made
    }

    private func imp<T>(_ name: String, as type: T.Type) -> (T, Selector)? {
        guard let client else { return nil }
        let selector = NSSelectorFromString(name)
        guard client.responds(to: selector), let pointer = client.method(for: selector) else { return nil }
        return (unsafeBitCast(pointer, to: type), selector)
    }

    /// What the limit is right now. Runs on the caller's thread; use `read(_:)` from the main thread.
    private func readNow() -> Hold {
        guard let client, let (supported, supportedName) = imp("isMCLSupported", as: Ask.self), supported(client, supportedName),
              let (get, getName) = imp("getMCLLimitWithError:", as: ReadByte.self),
              let (enabled, enabledName) = imp("isMCLCurrentlyEnabled:", as: ReadWord.self) else {
            return Hold(supported: false, limit: 100)
        }
        var error: NSError?
        let on = enabled(client, enabledName, &error) != 0
        guard error == nil else { return Hold(supported: false, limit: 100) }
        let limit = Int(get(client, getName, &error))
        guard error == nil, (50...100).contains(limit) else { return Hold(supported: false, limit: 100) }
        return Hold(supported: true, limit: on ? limit : 100)
    }

    /// The levels this Mac offers (80, 85, 90, 95, 100 on macOS 26).
    private func levelsNow() -> [Int] {
        guard let client, let (list, name) = imp("availableChargeLimitsWithError:", as: ReadObject.self) else { return Hold.levels }
        var error: NSError?
        let found = (list(client, name, &error)?.takeUnretainedValue() as? [NSNumber])?.map(\.intValue).sorted() ?? []
        return found.isEmpty ? Hold.levels : found
    }

    /// Reads the limit; the answer comes on the main thread.
    func read(_ done: @escaping (Hold) -> Void) {
        queue.async {
            let hold = self.readNow()
            DispatchQueue.main.async { done(hold) }
        }
    }

    /// Reads the limit and waits for it — for the checks that print and quit.
    func readAndWait() -> Hold { queue.sync { readNow() } }

    /// Sets the limit (100 = no limit), then reads it back. The answer comes on the main thread:
    /// what the Mac says now, and a few words when it did not take the new level.
    func set(_ wanted: Int, _ done: @escaping (Hold, String?) -> Void) {
        queue.async {
            let (after, trouble) = self.setNow(wanted)
            DispatchQueue.main.async { done(after, trouble) }
        }
    }

    /// The same, waiting for the answer: for the moment the app quits.
    func setAndWait(_ wanted: Int) -> (Hold, String?) { queue.sync { setNow(wanted) } }

    private func setNow(_ wanted: Int) -> (Hold, String?) {
        do {
            var trouble: String?
            let before = self.readNow()
            if !before.supported {
                trouble = "This Mac has no charge limit to set."
            } else if let client = self.client, let (write, writeName) = self.imp("setMCLLimit:error:", as: WriteByte.self) {
                let level = Hold.nearest(wanted, among: self.levelsNow())
                var error: NSError?
                let fine = write(client, writeName, UInt8(level), &error)
                if !fine || error != nil { trouble = "The Mac did not take \(level) %" + (error.map { ": \($0.localizedDescription)" } ?? ".") }
                // Below 100 the limit also has to be switched on; at 100 it is switched off.
                if trouble == nil, let (act, actName) = self.imp(level < 100 ? "enableMCL:" : "disableMCL:", as: Act.self) {
                    var second: NSError?
                    // Only an error the Mac names counts here; whether the limit really stands is read back below.
                    _ = act(client, actName, &second)
                    if second != nil {
                        trouble = "The Mac did not switch the limit \(level < 100 ? "on" : "off")" + (second.map { ": \($0.localizedDescription)" } ?? ".")
                    }
                }
            }
            let after = self.readNow()
            if trouble == nil, after.supported, after.limit != Hold.nearest(wanted, among: self.levelsNow()) {
                trouble = "The Mac still says \(after.limit) % after asking for \(wanted) %."
            }
            return (after, trouble)
        }
    }
}
