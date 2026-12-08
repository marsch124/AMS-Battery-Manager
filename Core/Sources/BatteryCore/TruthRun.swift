import Foundation

/// The truth run: one full round, now and then, so the battery's own count of what it holds stays honest.
/// Step 1 charge to 100 %, step 2 stay plugged in for an hour, step 3 use the Mac on battery down to 10 %,
/// step 4 charge to 100 % again. Then your level counts again.
public struct TruthRun: Codable, Equatable {
    public enum Stage: String, Codable, Equatable, CaseIterable {
        case fill, rest, drain, refill

        public var number: Int { (Stage.allCases.firstIndex(of: self) ?? 0) + 1 }
        public var title: String {
            switch self {
            case .fill: return "Charge to 100 %"
            case .rest: return "Stay plugged in for an hour"
            case .drain: return "Use it on battery down to \(TruthRun.lowEnd) %"
            case .refill: return "Charge to 100 % again"
            }
        }
    }

    /// What one finished run showed: health before and after.
    public struct Result: Codable, Equatable {
        public var at: Double
        public var before: Int
        public var after: Int
        public init(at: Double, before: Int, after: Int) { self.at = at; self.before = before; self.after = after }
    }

    public var stage: Stage
    public var since: Double
    public var started: Double
    public var healthBefore: Int

    public static let restFor = 3600.0
    public static let lowEnd = 10
    /// A run not finished after this long is given up.
    public static let givesUp = 7.0 * 86400
    /// A run is due again after this long.
    public static let dueAfter = 90.0 * 86400

    public init(now: Double, healthBefore: Int) {
        stage = .fill; since = now; started = now; self.healthBefore = healthBefore
    }

    static func atTop(_ reading: Reading) -> Bool { reading.full || reading.level >= 100 }

    /// Moves on when a step is done. Answers false when the run is over (finished or given up).
    public mutating func advance(_ reading: Reading, now: Double) -> Bool {
        guard now - started < TruthRun.givesUp else { return false }
        switch stage {
        case .fill:
            if TruthRun.atTop(reading) && reading.plugged { stage = .rest; since = now }
        case .rest:
            // Unplugged early: fine, the next step begins anyway.
            if !reading.plugged || now - since >= TruthRun.restFor { stage = .drain; since = now }
        case .drain:
            if reading.level <= TruthRun.lowEnd { stage = .refill; since = now }
        case .refill:
            if TruthRun.atTop(reading) && reading.plugged { return false }
        }
        return true
    }

    /// Whether a run is due: never done, or the last one long ago.
    public static func due(last: Result?, firstSeen: Double?, now: Double) -> Bool {
        if let last { return now - last.at >= dueAfter }
        // Never done: due once the app has been in use for a while, not on the first day.
        guard let firstSeen else { return false }
        return now - firstSeen >= 14 * 86400
    }

    /// The line on top of the panel while a run is on.
    public func words(_ reading: Reading, clock: (Double) -> String) -> String {
        let step = "Truth run, step \(stage.number) of 4: "
        switch stage {
        case .fill:
            return step + (reading.plugged ? "charging to 100 %." : "plug in and charge to 100 %.")
        case .rest:
            return step + "full. Stay plugged in until \(clock(since + TruthRun.restFor))."
        case .drain:
            return step + (reading.plugged ? "unplug now and use the Mac on battery down to \(TruthRun.lowEnd) %."
                                           : "use the Mac on battery down to \(TruthRun.lowEnd) % (now \(Words.percent(reading.level))).")
        case .refill:
            return step + (reading.plugged ? "charging to 100 % again." : "plug in now and charge to 100 %.")
        }
    }
}
