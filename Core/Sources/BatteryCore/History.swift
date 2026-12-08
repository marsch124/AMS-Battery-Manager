import Foundation

/// One kept reading, about once a minute.
public struct Sample: Codable, Equatable {
    /// Seconds since 1970.
    public var t: Double
    public var level: Int
    /// Watts into the battery (+) or out of it (−).
    public var battery: Double
    /// Watts from the charger.
    public var charger: Double
    /// Watts the Mac uses.
    public var mac: Double
    /// Degrees; 0 = no word.
    public var temp: Double
    public var plugged: Bool

    public init(t: Double, level: Int, battery: Double = 0, charger: Double = 0, mac: Double = 0, temp: Double = 0, plugged: Bool = false) {
        self.t = t; self.level = level; self.battery = battery; self.charger = charger; self.mac = mac; self.temp = temp; self.plugged = plugged
    }
    public init(t: Double, reading: Reading) {
        let flow = Flow(reading)
        self.init(t: t, level: reading.level, battery: (reading.battery * 10).rounded() / 10, charger: (flow.fromCharger * 10).rounded() / 10,
                  mac: (flow.toMac * 10).rounded() / 10, temp: ((reading.temperature ?? 0) * 10).rounded() / 10, plugged: reading.plugged)
    }
    enum CodingKeys: String, CodingKey { case t, level = "l", battery = "b", charger = "c", mac = "m", temp = "d", plugged = "p" }
}

/// The kept readings: one a minute for the last 26 hours, one every five minutes for the rest of eight days.
public struct History: Codable, Equatable {
    public var samples: [Sample] = []
    public init(samples: [Sample] = []) { self.samples = samples }

    public static let everySeconds = 60.0
    public static let fineFor = 26.0 * 3600
    public static let keptFor = 8.0 * 86400
    /// Readings further apart than this have a gap between them: the Mac slept or was off.
    public static let gapFrom = 7.0 * 60

    /// Adds a reading when a minute has passed since the last one. Returns whether it was added.
    @discardableResult
    public mutating func add(_ sample: Sample) -> Bool {
        if let last = samples.last, sample.t - last.t < History.everySeconds - 1, sample.t >= last.t { return false }
        // The Mac's clock was set back: readings "from the future" go, so the list stays in order.
        if let last = samples.last, sample.t < last.t { samples.removeAll { $0.t >= sample.t } }
        samples.append(sample)
        tidy(now: sample.t)
        return true
    }

    /// Drops what is older than eight days and thins what is older than 26 hours to one in five minutes.
    public mutating func tidy(now: Double) {
        var lastKeptSlot = -1
        samples = samples.filter { sample in
            let age = now - sample.t
            if age > History.keptFor || age < -3600 { return false }
            if age <= History.fineFor { return true }
            let slot = Int(sample.t / 300)
            if slot == lastKeptSlot { return false }
            lastKeptSlot = slot
            return true
        }
    }

    public func since(_ start: Double) -> [Sample] { samples.filter { $0.t >= start } }
}

/// The last seven days in a few figures.
public struct WeekFigures: Equatable {
    /// Hours the app has readings for (the Mac awake).
    public var hoursSeen = 0.0
    public var hoursOnBattery = 0.0
    public var hoursAbove80 = 0.0
    public var hoursWarm = 0.0
    public var hoursHot = 0.0
    public var lowest: Int?
    public var highest: Int?
    /// Watt-hours taken out of the battery, and how many full batteries that is.
    public var wattHoursOut = 0.0

    public init() {}

    public static func figures(_ samples: [Sample], now: Double, days: Double = 7) -> WeekFigures {
        var out = WeekFigures()
        let kept = samples.filter { now - $0.t <= days * 86400 && $0.t <= now }
        for (index, sample) in kept.enumerated() {
            out.lowest = min(out.lowest ?? sample.level, sample.level)
            out.highest = max(out.highest ?? sample.level, sample.level)
            // Each reading stands for the time until the next one; a gap (the Mac asleep) counts for nothing.
            let next = index + 1 < kept.count ? kept[index + 1].t : min(now, sample.t + History.everySeconds)
            let seconds = next - sample.t
            guard seconds > 0, seconds < History.gapFrom else { continue }
            let hours = seconds / 3600
            out.hoursSeen += hours
            if !sample.plugged { out.hoursOnBattery += hours }
            if sample.level > 80 { out.hoursAbove80 += hours }
            if sample.temp >= Heat.hotFrom { out.hoursHot += hours } else if sample.temp >= Heat.warmFrom { out.hoursWarm += hours }
            if sample.battery < 0 { out.wattHoursOut += -sample.battery * hours }
        }
        return out
    }

    /// Hours hot today (since midnight), for the temperature tile.
    public static func hoursHot(_ samples: [Sample], since start: Double, now: Double) -> Double {
        figures(samples.filter { $0.t >= start }, now: now, days: 2).hoursHot
    }
}

/// Which stretch of time a graph shows.
public enum GraphSpan: String, CaseIterable, Codable {
    case hour, day, week
    public var seconds: Double {
        switch self {
        case .hour: return 3600
        case .day: return 86400
        case .week: return 7 * 86400
        }
    }
    public var title: String {
        switch self {
        case .hour: return "1 hour"
        case .day: return "1 day"
        case .week: return "1 week"
        }
    }
}

/// Which figure a graph shows.
public enum GraphKind: String, CaseIterable, Codable {
    case level, battery, charger, mac, temperature
    public var title: String {
        switch self {
        case .level: return "Level"
        case .battery: return "Into the battery"
        case .charger: return "From the charger"
        case .mac: return "The Mac uses"
        case .temperature: return "Temperature"
        }
    }
    public func value(_ sample: Sample) -> Double? {
        switch self {
        case .level: return Double(sample.level)
        case .battery: return sample.battery
        case .charger: return sample.charger
        case .mac: return sample.mac
        case .temperature: return sample.temp > 0 ? sample.temp : nil
        }
    }
    public func words(_ value: Double) -> String {
        switch self {
        case .level: return Words.percent(Int(value.rounded()))
        case .battery: return Words.signedWatts(value)
        case .charger, .mac: return Words.watts(value)
        case .temperature: return Words.degrees(value)
        }
    }
}

/// The points of one graph line, cut into pieces where the Mac slept.
public enum GraphLine {
    public struct Point: Equatable { public var t: Double; public var value: Double }

    /// Pieces of line for `kind` over `span` ending at `now`; at most about `width` points per graph.
    public static func pieces(_ samples: [Sample], kind: GraphKind, span: GraphSpan, now: Double, width: Int = 300) -> [[Point]] {
        let start = now - span.seconds
        let kept = samples.filter { $0.t >= start && $0.t <= now }
        let step = max(1, kept.count / max(1, width))
        var pieces: [[Point]] = []
        var piece: [Point] = []
        var lastTime: Double?
        for (index, sample) in kept.enumerated() {
            if let lastTime, sample.t - lastTime >= History.gapFrom {
                if !piece.isEmpty { pieces.append(piece) }
                piece = []
            }
            lastTime = sample.t
            guard index % step == 0 || index == kept.count - 1, let value = kind.value(sample) else { continue }
            piece.append(Point(t: sample.t, value: value))
        }
        if !piece.isEmpty { pieces.append(piece) }
        return pieces
    }

    /// The bottom and top of the graph's scale for these values.
    public static func scale(kind: GraphKind, values: [Double]) -> (low: Double, high: Double) {
        switch kind {
        case .level: return (0, 100)
        case .temperature:
            return (min(15, (values.min() ?? 20) - 2), max(40, (values.max() ?? 30) + 2))
        case .battery:
            let reach = max(20, (values.map { abs($0) }.max() ?? 20) * 1.1)
            return (-reach, reach)
        case .charger, .mac:
            return (0, max(20, (values.max() ?? 20) * 1.1))
        }
    }

    /// The reading nearest to a pointed-at time, if one is within reach.
    public static func nearest(_ samples: [Sample], to time: Double, within: Double = 600) -> Sample? {
        guard let best = samples.min(by: { abs($0.t - time) < abs($1.t - time) }), abs(best.t - time) <= within else { return nil }
        return best
    }
}
