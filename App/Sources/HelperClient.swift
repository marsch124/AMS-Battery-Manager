import Foundation

/// The app's line to the helper. Every answer comes back on the main thread, exactly once, and a helper
/// that is dead or silent never hangs the app: after a few seconds the answer is "no".
final class HelperClient {
    private var connection: NSXPCConnection?

    private func open() -> NSXPCConnection {
        if let connection { return connection }
        let new = NSXPCConnection(machServiceName: HelperInfo.label, options: .privileged)
        new.remoteObjectInterface = NSXPCInterface(with: BatteryHelperProtocol.self)
        // The Mac itself makes sure the other end is the real helper.
        new.setCodeSigningRequirement(HelperInfo.helperRequirement)
        new.invalidationHandler = { [weak self, weak new] in
            DispatchQueue.main.async { if self?.connection === new { self?.connection = nil } }
        }
        new.resume()
        connection = new
        return new
    }

    /// Lets go of the line, for example after the helper was installed afresh or removed.
    func reset() {
        connection?.invalidate()
        connection = nil
    }

    /// One answer only: the helper's, or the line's complaint, or silence after a few seconds.
    private final class Once<T> {
        private var done = false
        private let lock = NSLock()
        private let finish: (T) -> Void
        init(_ finish: @escaping (T) -> Void) { self.finish = finish }
        func call(_ value: T) {
            lock.lock()
            let first = !done
            done = true
            lock.unlock()
            guard first else { return }
            DispatchQueue.main.async { self.finish(value) }
        }
    }

    private func proxy(_ once: Once<(Bool, String)>) -> BatteryHelperProtocol? {
        open().remoteObjectProxyWithErrorHandler { error in
            once.call((false, "the helper did not answer: \(error.localizedDescription)"))
        } as? BatteryHelperProtocol
    }

    /// The helper's version; nil when it does not answer.
    func version(_ done: @escaping (String?) -> Void) {
        let once = Once(done)
        let helper = open().remoteObjectProxyWithErrorHandler { _ in once.call(nil) } as? BatteryHelperProtocol
        guard let helper else { once.call(nil); return }
        helper.version { once.call($0) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { once.call(nil) }
    }

    /// Switches Low Power Mode on battery on or off. Answer: did it work, and a few words when it did not.
    func setLowPowerOnBattery(_ on: Bool, _ done: @escaping (Bool, String) -> Void) {
        let once = Once<(Bool, String)> { done($0.0, $0.1) }
        guard let helper = proxy(once) else { once.call((false, "the helper is not there")); return }
        helper.setLowPowerOnBattery(on) { ok, text in once.call((ok, text)) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15) { once.call((false, "the helper did not answer in time")) }
    }

    /// Reads Low Power Mode on battery. Answer: could it be read, is it on, and a few words when it could not.
    func lowPowerOnBattery(_ done: @escaping (Bool, Bool, String) -> Void) {
        let once = Once<(Bool, Bool, String)> { done($0.0, $0.1, $0.2) }
        let helper = open().remoteObjectProxyWithErrorHandler { error in
            once.call((false, false, "the helper did not answer: \(error.localizedDescription)"))
        } as? BatteryHelperProtocol
        guard let helper else { once.call((false, false, "the helper is not there")); return }
        helper.lowPowerOnBattery { ok, on, text in once.call((ok, on, text)) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15) { once.call((false, false, "the helper did not answer in time")) }
    }

    /// Asks the Mac to wake at that time (between 1 minute and 8 days ahead).
    func scheduleWake(_ at: Date, _ done: @escaping (Bool, String) -> Void) {
        let once = Once<(Bool, String)> { done($0.0, $0.1) }
        guard let helper = proxy(once) else { once.call((false, "the helper is not there")); return }
        helper.scheduleWake(at) { ok, text in once.call((ok, text)) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15) { once.call((false, "the helper did not answer in time")) }
    }

    /// Cancels the wake the helper scheduled (and only that one).
    func cancelWake(_ done: @escaping (Bool, String) -> Void = { _, _ in }) {
        let once = Once<(Bool, String)> { done($0.0, $0.1) }
        guard let helper = proxy(once) else { once.call((false, "the helper is not there")); return }
        helper.cancelWake { ok, text in once.call((ok, text)) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15) { once.call((false, "the helper did not answer in time")) }
    }

    /// Sets the charger light: 0 = the Mac decides, 1 = off, 3 = green, 4 = amber. The helper refuses any other code.
    func setChargerLight(_ code: UInt8, _ done: @escaping (Bool, String) -> Void) {
        let once = Once<(Bool, String)> { done($0.0, $0.1) }
        guard let helper = proxy(once) else { once.call((false, "the helper is not there")); return }
        helper.setChargerLight(Int(code)) { ok, text in once.call((ok, text)) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15) { once.call((false, "the helper did not answer in time")) }
    }
}
