import Foundation

/// A notice the app sends, each kind with its own switch.
public struct Notice: Equatable {
    public enum Kind: String, CaseIterable, Codable, Equatable {
        case low, reached, stopped, weakCharger, hot, otherLow, truthStep

        public var title: String {
            switch self {
            case .low: return "Battery low"
            case .reached: return "Your level is reached"
            case .stopped: return "Charging has stopped"
            case .weakCharger: return "Power in too weak"
            case .hot: return "Battery hot"
            case .otherLow: return "Another battery is low"
            case .truthStep: return "Truth run needs you"
            }
        }
        /// The line next to its switch in Settings.
        public var explains: String {
            switch self {
            case .low: return "When the battery falls to 20 % and the Mac is not plugged in."
            case .reached: return "When the Mac has charged to your level and holds it."
            case .stopped: return "When the Mac is plugged in but stops charging well below your level."
            case .weakCharger: return "When a charger or power bank gives less than the Mac uses, or nothing at all."
            case .hot: return "When the battery has been at 35° or more for five minutes."
            case .otherLow: return "When headphones, a keyboard or a mouse fall to 15 %."
            case .truthStep: return "During a truth run: when to unplug, when to plug in again, and when it is done."
            }
        }
    }
    public var kind: Kind
    public var text: String
    public init(kind: Kind, text: String) { self.kind = kind; self.text = text }
}

/// What the app remembers so that each notice comes once, not again and again.
public struct NoticeMemory: Codable, Equatable {
    public var wasPlugged: Bool?
    public var lowTold = false
    public var reachedTold = false
    public var weakTold = false
    public var stoppedSince: Double?
    public var stoppedTold = false
    public var hotSince: Double?
    public var hotToldAt: Double?
    /// Other batteries: name → when it was last told.
    public var othersTold: [String: Double] = [:]
    public init() {}
}

public enum NoticeRules {
    public static let lowLevel = LowPowerRule.level
    /// Charging must have stood still this long before the app says so.
    public static let stoppedPatience = 180.0
    public static let hotPatience = 300.0
    public static let hotAgainAfter = 6.0 * 3600
    public static let otherLowLevel = 15
    public static let otherAgainAfter = 20.0 * 3600

    /// One look: which notices are due now? `on`: the kinds that are switched on.
    public static func step(_ memory: inout NoticeMemory, reading: Reading, hold: Hold, phase: Steering.Phase,
                            charger: ChargerCheck.Verdict, now: Double, on: Set<Notice.Kind>) -> [Notice] {
        var due: [Notice] = []
        // A new plug-in or a new unplug: every "once" counts afresh.
        if memory.wasPlugged != reading.plugged {
            memory.wasPlugged = reading.plugged
            memory.reachedTold = false; memory.weakTold = false; memory.stoppedTold = false; memory.stoppedSince = nil
            if reading.plugged { memory.lowTold = false }
        }
        // Low.
        if reading.plugged || reading.level >= lowLevel + 5 { memory.lowTold = false }
        if !reading.plugged, reading.level <= lowLevel, !memory.lowTold {
            memory.lowTold = true
            due.append(Notice(kind: .low, text: "\(Words.percent(reading.level)) left. Plug in when you can."))
        }
        let target = hold.supported ? hold.limit : 100
        let holding = hold.holding(reading)
        // Reached.
        if reading.plugged, !memory.reachedTold, holding || (target >= 100 && reading.full) {
            memory.reachedTold = true
            due.append(Notice(kind: .reached, text: holding ? "Holding at \(hold.limit) %." : "The battery is full."))
        }
        // Stopped: at the plug, not charging, and well under where it should stop. With no limit set the Mac's own
        // "optimised charging" may wait at 80 % on purpose, so only a stop under 80 % counts.
        let stopped = reading.plugged && !reading.charging && !reading.full && !holding
            && reading.level < min(target, 80) - Hold.slack && charger != .tooWeak && charger != .noPower
        if stopped {
            if memory.stoppedSince == nil { memory.stoppedSince = now }
            if let since = memory.stoppedSince, now - since >= stoppedPatience, !memory.stoppedTold {
                memory.stoppedTold = true
                let why = Heat.level(reading.temperature) == .hot ? " The battery is hot; the Mac waits for it to cool." : ""
                due.append(Notice(kind: .stopped, text: "Plugged in, but not charging, at \(Words.percent(reading.level))." + why))
            }
        } else {
            memory.stoppedSince = nil
        }
        // A charger at the plug that gives nothing (0.6.5): told once, like a weak charger.
        if charger == .noPower, !memory.weakTold {
            memory.weakTold = true
            due.append(Notice(kind: .weakCharger, text: "Something is plugged in, but no power comes. Is the power bank empty or off?"))
        }
        // Weak charger.
        if charger == .tooWeak, !memory.weakTold {
            memory.weakTold = true
            let watts = reading.charger.map { " (\($0.watts) W)" } ?? ""
            due.append(Notice(kind: .weakCharger, text: "Less power comes in\(watts) than the Mac uses. The Mac battery is emptying."))
        }
        // Hot.
        if Heat.level(reading.temperature) == .hot {
            if memory.hotSince == nil { memory.hotSince = now }
            let waited = now - (memory.hotSince ?? now) >= hotPatience
            let quiet = memory.hotToldAt.map { now - $0 < hotAgainAfter } ?? false
            if waited, !quiet {
                memory.hotToldAt = now
                let degrees = reading.temperature.map { Words.degrees($0) } ?? ""
                due.append(Notice(kind: .hot, text: "The battery has been at \(degrees) for five minutes. Give the Mac air"
                                  + (reading.charging ? ", or unplug for a while." : ".")))
            }
        } else {
            memory.hotSince = nil
        }
        return due.filter { on.contains($0.kind) }
    }

    /// Notices for the other batteries: once when one falls to 15 %, again only after it was charged or most of a day (20 hours) passed.
    public static func others(_ memory: inout NoticeMemory, batteries: [OtherBattery], now: Double, on: Set<Notice.Kind>) -> [Notice] {
        var due: [Notice] = []
        for battery in batteries {
            if battery.lowest >= 30 { memory.othersTold[battery.name] = nil }
            guard battery.lowest <= otherLowLevel else { continue }
            if let told = memory.othersTold[battery.name], now - told < otherAgainAfter { continue }
            memory.othersTold[battery.name] = now
            due.append(Notice(kind: .otherLow, text: "\(battery.name): \(battery.words)."))
        }
        return on.contains(.otherLow) ? due : []
    }
}

// MARK: The app's housekeeping rules (the same as in the other AMS menu apps)

/// Two copies of the app must never sit in the menu bar.
public enum OneCopy {
    public struct Copy: Equatable {
        public let started: Double
        public let pid: Int32
        public init(started: Double, pid: Int32) { self.started = started; self.pid = pid }
    }
    /// The copies that started before `me`. Same start time: the smaller process number counts as earlier.
    public static func earlier(than me: Copy, among others: [Copy]) -> [Copy] {
        others.filter { $0.started < me.started || ($0.started == me.started && $0.pid < me.pid) }
    }
}

/// The keeper: the Mac opens the app at login and again after an unexpected stop.
public enum Keeper {
    public static let label = "com.schabbauer.AMSBatteryManager.keeper"
    public static let argument = "--keeper"
    /// For checks: a copy opened with this never hands itself over to the keeper.
    public static let plainArgument = "--plain"

    public static func plist(executable: String, bundleID: String) -> [String: Any] {
        [
            "Label": label,
            "ProgramArguments": [executable, argument],
            "RunAtLoad": true,
            // Again after an unexpected stop, but not after Quit (a clean end).
            "KeepAlive": ["SuccessfulExit": false],
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
            "AssociatedBundleIdentifiers": [bundleID],
        ]
    }
    public static func handsOver(wanted: Bool, openedByKeeper: Bool, plain: Bool, inApplications: Bool) -> Bool {
        wanted && !openedByKeeper && !plain && inApplications
    }
}

/// Where the mark sits in the menu bar, and when it has to be fetched back into sight.
public enum BarPlace {
    /// The starting place: an ordering number from the right edge (Apple's own battery mark sits near 283).
    public static let home = 280.0
    public static let farLeft = 1000.0
    public static let patience = 10.0

    public static func needsRepair(saved: Double?, visible: Bool, unseenSeconds: Double) -> Bool {
        guard let saved, !visible else { return false }
        return saved > farLeft && unseenSeconds >= patience
    }
}
