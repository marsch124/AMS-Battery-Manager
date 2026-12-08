import Foundation

// The helper of AMS Battery Manager. It runs with the Mac's deepest rights, so it does as little as possible:
// it switches Low Power Mode for battery power, reads that setting back, and schedules or cancels ONE wake-up.
// It listens only to the AMS Battery Manager app. No text from the app ever reaches a command: the commands
// below are fixed, and the only variable parts are a 0 or 1 and a date the helper formats itself.

/// A short log anybody on this Mac can read: what was done and when. Only the newest lines are kept.
enum HelperLog {
    private static let keep = 300
    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func note(_ text: String) {
        let url = URL(fileURLWithPath: HelperInfo.logPath)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o755])
        var lines = ((try? String(contentsOf: url, encoding: .utf8)) ?? "")
            .split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        lines.append(stamp.string(from: Date()) + "  " + text)
        if lines.count > keep { lines.removeFirst(lines.count - keep) }
        try? (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
    }
}

/// Runs /usr/bin/pmset with fixed arguments, without a shell, and waits at most 10 seconds.
enum Pmset {
    static func run(_ arguments: [String]) -> (ok: Bool, output: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = arguments
        task.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "en_US.UTF-8"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        task.standardInput = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in finished.signal() }
        do { try task.run() } catch { return (false, "pmset did not start: \(error.localizedDescription)") }
        var collected = Data()
        let reader = DispatchQueue(label: "pmset.read")
        let readDone = DispatchSemaphore(value: 0)
        reader.async {
            collected = pipe.fileHandleForReading.readDataToEndOfFile()
            readDone.signal()
        }
        if finished.wait(timeout: .now() + 10) == .timedOut {
            task.terminate()
            return (false, "pmset took too long")
        }
        _ = readDone.wait(timeout: .now() + 2)
        let text = (String(data: collected, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (task.terminationStatus == 0, text)
    }
}

/// Everything that changes the Mac's power settings, one thing at a time.
final class PowerWriter {
    static let shared = PowerWriter()
    let queue = DispatchQueue(label: "com.schabbauer.AMSBatteryManager.helper.power")

    /// The wake time as pmset wants it, in the Mac's own local time: "MM/dd/yy HH:mm:ss".
    private let wakeFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "MM/dd/yy HH:mm:ss"
        return formatter
    }()

    /// Only this shape is ever handed to pmset: digits, slashes, colons and one space.
    private func isWakeString(_ text: String) -> Bool {
        text.range(of: #"^[0-9]{2}/[0-9]{2}/[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$"#, options: .regularExpression) != nil
    }

    func setLowPower(_ on: Bool) -> (Bool, String) {
        // The only commands that can ever run: "-b lowpowermode 1|0", or on a Mac that lists "powermode"
        // instead (0 normal, 1 low, 2 high), "-b powermode 1|0". Which word: the one the Mac itself lists.
        let listed = batteryLine()
        let word = listed?.word ?? "lowpowermode"
        // "High Power" on battery is the owner's own choice: switching Low Power off never touches it.
        if !on, word == "powermode", listed?.value != "1" {
            HelperLog.note("Low Power Mode on battery off: was not on, nothing changed")
            return (true, "")
        }
        let answer = Pmset.run(["-b", word, on ? "1" : "0"])
        // Believed only when the Mac lists the new state afterwards.
        let after = batteryLine()
        let stands = after.map { ($0.value == "1") == on } ?? answer.ok
        let fine = answer.ok && stands
        HelperLog.note("Low Power Mode on battery \(on ? "on" : "off") (\(word)): " + (fine ? "done" : "failed (\(answer.output))"))
        return (fine, fine ? "" : (answer.output.isEmpty ? "the Mac did not take it" : answer.output))
    }

    /// The Low Power line of the "Battery Power:" block of `pmset -g custom`: the Mac's word for it and its value.
    private func batteryLine() -> (word: String, value: String)? {
        let answer = Pmset.run(["-g", "custom"])
        guard answer.ok else { return nil }
        var inBattery = false
        for raw in answer.output.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if let first = line.first, !first.isWhitespace {
                inBattery = trimmed.hasPrefix("Battery Power")
                continue
            }
            guard inBattery else { continue }
            let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2, parts[0] == "lowpowermode" || parts[0] == "powermode" { return (String(parts[0]), String(parts[1])) }
        }
        return nil
    }

    /// Reads the "Battery Power:" block of `pmset -g custom` and finds its "lowpowermode" line.
    func readLowPower() -> (Bool, Bool, String) {
        let answer = Pmset.run(["-g", "custom"])
        guard answer.ok else { return (false, false, answer.output) }
        var inBattery = false
        for raw in answer.output.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            // A block title starts at the left edge ("Battery Power:", "AC Power:").
            if let first = line.first, !first.isWhitespace {
                inBattery = trimmed.hasPrefix("Battery Power")
                continue
            }
            guard inBattery else { continue }
            let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" })
            // Older macOS lists "lowpowermode 0/1"; newer macOS lists "powermode" (0 normal, 1 low, 2 high).
            if parts.count >= 2, parts[0] == "lowpowermode" || parts[0] == "powermode" {
                if parts[1] == "1" { return (true, true, "") }
                if parts[1] == "0" || parts[1] == "2" { return (true, false, "") }
            }
        }
        return (false, false, "the Mac did not list Low Power Mode for battery power")
    }

    /// The wake this helper scheduled earlier, if it is still on file.
    private func rememberedWake() -> String? {
        guard let text = try? String(contentsOfFile: HelperInfo.wakeFilePath, encoding: .utf8) else { return nil }
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return isWakeString(line) ? line : nil
    }

    private func remember(_ text: String?) {
        let url = URL(fileURLWithPath: HelperInfo.wakeFilePath)
        if let text {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o755])
            try? (text + "\n").write(to: url, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func scheduleWake(_ at: Date) -> (Bool, String) {
        let ahead = at.timeIntervalSinceNow
        guard ahead >= 60, ahead <= 8 * 24 * 3600 else {
            HelperLog.note("Wake refused: not between 1 minute and 8 days ahead")
            return (false, "the wake time must be between 1 minute and 8 days ahead")
        }
        let text = wakeFormat.string(from: at)
        guard isWakeString(text) else { return (false, "the wake time could not be written") }
        // Only one wake at a time: the earlier one this helper made goes first.
        if let old = rememberedWake(), old != text {
            _ = Pmset.run(["schedule", "cancel", "wake", old])
        }
        let answer = Pmset.run(["schedule", "wake", text])
        if answer.ok { remember(text) }
        HelperLog.note("Wake \(text): " + (answer.ok ? "scheduled" : "failed (\(answer.output))"))
        return (answer.ok, answer.ok ? "" : answer.output)
    }

    func cancelWake() -> (Bool, String) {
        guard let text = rememberedWake() else { return (true, "no wake of ours was scheduled") }
        let answer = Pmset.run(["schedule", "cancel", "wake", text])
        // Whether pmset still knew it or not, our note is cleared: the wake is gone either way.
        remember(nil)
        HelperLog.note("Wake \(text): " + (answer.ok ? "cancelled" : "cancel answered (\(answer.output))"))
        return (true, answer.ok ? "" : "pmset said: \(answer.output)")
    }
}

/// The light on the charger cable. One key, four codes, nothing else.
enum ChargerLightWriter {
    static func set(_ code: Int) -> (Bool, String) {
        guard HelperInfo.lightCodes.contains(code) else {
            HelperLog.note("Charger light refused: code \(code) is not allowed")
            return (false, "that light code is not allowed")
        }
        guard let smc = SMC(), smc.exists(HelperInfo.lightKey) else {
            HelperLog.note("Charger light refused: this Mac has no \(HelperInfo.lightKey)")
            return (false, "this Mac has no charger light key")
        }
        let result = smc.write(HelperInfo.lightKey, bytes: [UInt8(code)])
        let after = smc.read(HelperInfo.lightKey)?.bytes.first
        // Given back (0): the Mac shows its own colour at once, so the key reads that colour, not 0.
        let stands = result == 0 && (code == 0 || after == UInt8(code))
        HelperLog.note("Charger light \(code): " + (stands ? "done" : "failed (write \(result.map(String.init) ?? "refused"), read back \(after.map(String.init) ?? "none"))"))
        return (stands, stands ? "" : "the Mac did not hold the light code")
    }
}

final class Service: NSObject, NSXPCListenerDelegate, BatteryHelperProtocol {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: BatteryHelperProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func version(reply: @escaping (String) -> Void) { reply(HelperInfo.version) }

    func setLowPowerOnBattery(_ on: Bool, reply: @escaping (Bool, String) -> Void) {
        PowerWriter.shared.queue.async {
            let answer = PowerWriter.shared.setLowPower(on)
            reply(answer.0, answer.1)
        }
    }

    func lowPowerOnBattery(reply: @escaping (Bool, Bool, String) -> Void) {
        PowerWriter.shared.queue.async {
            let answer = PowerWriter.shared.readLowPower()
            reply(answer.0, answer.1, answer.2)
        }
    }

    func scheduleWake(_ at: Date, reply: @escaping (Bool, String) -> Void) {
        PowerWriter.shared.queue.async {
            let answer = PowerWriter.shared.scheduleWake(at)
            reply(answer.0, answer.1)
        }
    }

    func setChargerLight(_ code: Int, reply: @escaping (Bool, String) -> Void) {
        PowerWriter.shared.queue.async {
            let answer = ChargerLightWriter.set(code)
            reply(answer.0, answer.1)
        }
    }

    func cancelWake(reply: @escaping (Bool, String) -> Void) {
        PowerWriter.shared.queue.async {
            let answer = PowerWriter.shared.cancelWake()
            reply(answer.0, answer.1)
        }
    }
}

// A polite stop (the Mac shutting down, an update, a removal).
signal(SIGTERM, SIG_IGN)
let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: PowerWriter.shared.queue)
stop.setEventHandler {
    HelperLog.note("Asked to stop")
    exit(0)
}
stop.resume()

HelperLog.note("Helper \(HelperInfo.version) started")
let service = Service()
let listener = NSXPCListener(machServiceName: HelperInfo.label)
// The Mac itself turns away every caller that is not the real app, signed by its maker.
listener.setConnectionCodeSigningRequirement(HelperInfo.appRequirement)
listener.delegate = service
listener.resume()
dispatchMain()
