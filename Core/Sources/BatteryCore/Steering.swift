import Foundation

/// What the Mac's own charge limit is set to right now.
public struct Hold: Equatable {
    /// This Mac has a charge limit at all (macOS 26.4 and later).
    public var supported: Bool
    /// Where the Mac stops charging; 100 = no limit.
    public var limit: Int
    public init(supported: Bool = true, limit: Int = 100) { self.supported = supported; self.limit = limit }

    /// The levels the Mac offers.
    public static let levels = [80, 85, 90, 95, 100]
    public static func nearest(_ level: Int, among levels: [Int] = Hold.levels) -> Int {
        levels.min { abs($0 - level) < abs($1 - level) || (abs($0 - level) == abs($1 - level) && $0 > $1) } ?? 100
    }
    /// The Mac stops a few points under the limit and only charges again after a fall of more than five.
    public static let slack = 7

    /// Plugged in, not charging, and at the limit: the Mac is holding the level.
    public func holding(_ reading: Reading) -> Bool {
        supported && limit < 100 && reading.plugged && !reading.charging && reading.level >= limit - Hold.slack
    }
}

/// What you asked for: your level, and the times the battery should be full anyway.
public struct Steering: Codable, Equatable {
    /// Hold my level: on or off.
    public var holdOn = true
    /// Your level (80 to 95).
    public var level = 80
    /// "Fill up once" was pressed at this time.
    public var fillOnceSince: Double?
    /// The fill has seen the charger since it began (so pulling the cable ends it).
    public var fillSawCharger = false
    /// "Full by", once: the moment it should be full.
    public var fullByOnce: Double?
    /// "Full by", every week: weekday (1 = Sunday … 7 = Saturday) → minutes after midnight.
    public var weekly: [Int: Int] = [:]
    /// The "full by" moment that is finished or was given up, so it does not begin again.
    public var doneFullBy: Double?
    /// Pause a fill while the battery is hot.
    public var heatGuard = true
    /// A fill is paused for heat right now.
    public var heatPaused = false
    /// The "full by" moment whose fill has begun. Once begun it stays begun: the start time is worked out
    /// from the level, and a level that climbs faster than expected must not call the fill off again.
    public var fillStartedFor: Double?
    /// The truth run on now, the last one finished, and when the app first ran (a first run is due after two weeks).
    public var truth: TruthRun?
    public var truthLast: TruthRun.Result?
    public var firstSeen: Double?
    /// The truth run that just ended (finished), for the app to tell.
    public var truthJustDone: TruthRun.Result?

    public init() {}

    public enum Phase: Equatable {
        /// Hold is off: the Mac charges to 100 %.
        case off
        case holding
        case fillOnce
        /// Full by …: still holding, the fill begins at `start`.
        case fullByWaiting(deadline: Double, start: Double)
        case fullByFilling(deadline: Double)
        /// A fill is called off while the battery is hot.
        case heatPause
        /// The truth run is on, at this step.
        case truthRun(TruthRun.Stage)
    }

    public struct Decision: Equatable {
        /// What the Mac's charge limit should be now.
        public var limit: Int
        public var phase: Phase
    }

    /// A "Fill up once" ends after this long at the latest, pulled plug or not; then your level counts again.
    public static let fillOnceGivesUp = 12.0 * 3600
    /// After the "full by" moment the battery stays full this long, then your level counts again.
    public static let staysFull = 3.0 * 3600
    /// The fill begins this much earlier than the sum says, to be safe.
    public static let margin = 10.0 * 60

    /// The next weekly "full by" moment that is not yet over (it counts until `staysFull` after it).
    public func nextWeekly(now: Double, calendar: Calendar) -> Double? {
        guard !weekly.isEmpty else { return nil }
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: now))
        var best: Double?
        for offset in -1...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let minutes = weekly[calendar.component(.weekday, from: day)],
                  // By the clock, not by counting minutes: right also on the day summer time begins or ends.
                  let moment = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)?.timeIntervalSince1970 else { continue }
            if moment + Steering.staysFull > now, moment != doneFullBy, best.map({ moment < $0 }) ?? true { best = moment }
        }
        return best
    }

    /// The "full by" moment that counts now: the one-off one first, then the weekly plan.
    public func deadline(now: Double, calendar: Calendar) -> Double? {
        if let once = fullByOnce, once + Steering.staysFull > now, once != doneFullBy { return once }
        return nextWeekly(now: now, calendar: calendar)
    }

    /// Works out what the charge limit should be now, and tidies away fills that are over.
    /// `minutesToFill`: how long charging from here to 100 % takes.
    public mutating func decide(reading: Reading, now: Double, calendar: Calendar, minutesToFill: Int) -> Decision {
        if firstSeen == nil { firstSeen = now }
        truthJustDone = nil
        // The truth run comes before everything else: the Mac charges to 100 % for it.
        if var run = truth {
            if run.advance(reading, now: now) {
                truth = run
                if heatGuard, run.stage == .fill || run.stage == .refill, let degrees = reading.temperature {
                    if degrees >= Heat.hotFrom { heatPaused = true } else if degrees < Heat.cooledBelow { heatPaused = false }
                    if heatPaused { return Decision(limit: Hold.nearest(min(level, 95)), phase: .heatPause) }
                }
                heatPaused = false
                return Decision(limit: 100, phase: .truthRun(run.stage))
            }
            truth = nil
            heatPaused = false
            // Finished (not given up): what it showed is kept.
            if run.stage == .refill, now - run.started < TruthRun.givesUp {
                let result = TruthRun.Result(at: now, before: run.healthBefore, after: Health.percent(reading))
                truthLast = result
                truthJustDone = result
            }
        }
        guard holdOn else {
            fillOnceSince = nil; fillSawCharger = false; heatPaused = false; fillStartedFor = nil
            return Decision(limit: 100, phase: .off)
        }
        let mine = Hold.nearest(min(level, 95))
        // A one-off "full by" that is long over is forgotten.
        if let once = fullByOnce, once + Steering.staysFull <= now { fullByOnce = nil }

        var filling: Phase?
        if let since = fillOnceSince {
            if reading.plugged { fillSawCharger = true }
            let cablePulled = fillSawCharger && !reading.plugged
            if cablePulled || now - since > Steering.fillOnceGivesUp {
                fillOnceSince = nil; fillSawCharger = false
            } else {
                filling = .fillOnce
            }
        }
        if filling == nil, let moment = deadline(now: now, calendar: calendar) {
            let start = moment - Double(minutesToFill) * 60 - Steering.margin
            if now < start, fillStartedFor != moment {
                heatPaused = false; fillStartedFor = nil
                return Decision(limit: mine, phase: .fullByWaiting(deadline: moment, start: start))
            }
            fillStartedFor = moment
            if reading.plugged { fillSawCharger = true }
            // Off you went with the Mac: this "full by" is done.
            if fillSawCharger && !reading.plugged {
                doneFullBy = moment; fillSawCharger = false; fillStartedFor = nil
                if fullByOnce == moment { fullByOnce = nil }
            } else {
                filling = .fullByFilling(deadline: moment)
            }
        }
        guard let filling else {
            heatPaused = false; fillStartedFor = nil
            if fillOnceSince == nil { fillSawCharger = false }
            return Decision(limit: mine, phase: .holding)
        }
        // Heat guard: no filling to the top while the battery is hot; on again once it has cooled.
        if heatGuard, let degrees = reading.temperature {
            if degrees >= Heat.hotFrom { heatPaused = true } else if degrees < Heat.cooledBelow { heatPaused = false }
        } else {
            heatPaused = false
        }
        if heatPaused { return Decision(limit: mine, phase: .heatPause) }
        return Decision(limit: 100, phase: filling)
    }
}

/// How long charging takes.
public enum FillTime {
    /// Watts a charger of this size typically pushes into the battery of a big MacBook.
    public static func typicalWatts(charger: Charger?, learned: Double?) -> Double {
        if let learned, learned > 5 { return learned }
        guard let charger else { return 50 }
        return max(10, min(Double(charger.watts) * 0.6, 85))
    }
    /// Above 80 % the battery takes its charge more and more slowly: those points count this many times.
    public static let slowTop = 2.5

    /// Minutes from `level` to `target` at `watts` into the battery.
    /// `measuredNow`: the watts were measured just now. Above 80 % they are then already the slow ones,
    /// so the slow part is not counted slow a second time.
    public static func minutes(from level: Int, to target: Int, wattHoursFull: Double, watts: Double, measuredNow: Bool = false) -> Int {
        guard target > level, watts > 0, wattHoursFull > 0 else { return 0 }
        let quick = Double(max(0, min(target, 80) - min(level, 80)))
        let slow = Double(max(0, target - max(level, 80)))
        let factor = measuredNow && level >= 80 ? 1 : slowTop
        return Int(((quick + slow * factor) / 100 * wattHoursFull / watts * 60).rounded())
    }
}

/// Time left, worked out from your own last ten minutes instead of the Mac's guess.
public enum TimeLeft {
    public static let window = 600.0
    /// Fewer seconds of readings than this, and the Mac's own guess is used.
    public static let needs = 120.0

    /// Average watts into (+) or out of (−) the battery over the last ten minutes of the same kind
    /// (plugged or not) as now. Nil with too few readings.
    public static func steadyBattery(samples: [Sample], now: Double, plugged: Bool) -> Double? {
        var recent: [Sample] = []
        for sample in samples.reversed() {
            guard now - sample.t <= window, sample.plugged == plugged else { break }
            recent.append(sample)
        }
        guard let newest = recent.first, let oldest = recent.last, newest.t - oldest.t >= needs else { return nil }
        return recent.map(\.battery).reduce(0, +) / Double(recent.count)
    }

    public enum Answer: Equatable {
        case none
        /// Minutes until it reaches this level (your hold level, or 100).
        case full(minutes: Int, at: Int)
        case empty(minutes: Int)
    }

    /// `target`: where charging stops (your hold level, or 100).
    public static func answer(_ reading: Reading, steady: Double?, target: Int) -> Answer {
        if reading.powered {
            guard reading.charging, reading.level < target else { return .none }
            if let steady, steady > 1 {
                return .full(minutes: FillTime.minutes(from: reading.level, to: target, wattHoursFull: reading.wattHoursFull, watts: steady, measuredNow: true), at: target)
            }
            if let minutes = reading.macSaysToFull, target >= 100 { return .full(minutes: minutes, at: target) }
            if reading.battery > 1 {
                return .full(minutes: FillTime.minutes(from: reading.level, to: target, wattHoursFull: reading.wattHoursFull, watts: reading.battery, measuredNow: true), at: target)
            }
            return .none
        }
        let out = -(steady ?? reading.battery)
        if out > 0.5 {
            return .empty(minutes: Int((reading.insideNow / 1000 * reading.restVolts / out * 60).rounded()))
        }
        if let minutes = reading.macSaysToEmpty { return .empty(minutes: minutes) }
        return .none
    }

    public static func words(_ answer: Answer) -> String {
        switch answer {
        case .none: return ""
        case .full(let minutes, let at): return (at >= 100 ? "full in " : "at \(at) % in ") + Words.clock(minutes: minutes)
        case .empty(let minutes): return Words.clock(minutes: minutes) + " left"
        }
    }
}

/// Low Power Mode by itself: on when the battery is low, off again at the plug — but only what the app
/// switched on itself is switched off again.
public enum LowPowerRule {
    public enum Action: Equatable { case none, switchOn, switchOff }
    public static let level = 20

    public static func step(auto: Bool, reading: Reading, isOn: Bool, weSwitched: inout Bool) -> Action {
        // Back at the plug: what the app switched on, it switches off. Not asked whether it is on right now:
        // at the plug the Mac may say "off" while the setting for battery power is still on.
        if weSwitched, reading.plugged {
            weSwitched = false
            return .switchOff
        }
        // You switched it off yourself meanwhile: the app does not switch it on a second time.
        guard auto, !reading.plugged, reading.level <= level, !isOn, !weSwitched else { return .none }
        weSwitched = true
        return .switchOn
    }
}
