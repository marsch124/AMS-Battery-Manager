import Foundation

/// The charger as the Mac names it.
public struct Charger: Equatable {
    public var watts: Int
    /// "USB-C charger", "MagSafe charger" or just "Charger".
    public var name: String
    public init(watts: Int, name: String) { self.watts = watts; self.name = name }
}

/// One look at the battery: everything the Mac says about it at this moment.
public struct Reading: Equatable {
    /// Percent, as the Mac shows it.
    public var level: Int
    public var plugged: Bool
    public var charging: Bool
    public var full: Bool
    /// Volts of the whole battery.
    public var volts: Double
    /// Watts going into the battery (+) or coming out of it (−).
    public var battery: Double
    /// Watts the charger gives, when the Mac says so.
    public var chargerGives: Double?
    /// Watts the Mac uses, when the Mac says so.
    public var macUses: Double?
    /// Degrees Celsius.
    public var temperature: Double?
    /// Charge rounds so far, and how many the battery is made for.
    public var rounds: Int
    public var roundsMadeFor: Int
    /// What the battery held when new, what the Mac counts as full today, and what is in it now (mAh).
    public var whenNew: Double
    public var fullToday: Double
    /// Really filling: the Mac says charging AND watts go into the battery. A Mac on a weak charger can say
    /// "charging" while the battery empties; then the bolt would lie.
    public var filling: Bool { charging && battery >= 0.5 }
    /// The Mac's own "Maximum Capacity" (System Settings › Battery), when known; health uses it first,
    /// so the app never shows a second, different figure for the same thing.
    public var macHealth: Int?
    public var insideNow: Double
    /// Each cell's volts.
    public var cells: [Double]
    public var charger: Charger?
    /// The Mac's own guesses, in minutes.
    public var macSaysToFull: Int?
    public var macSaysToEmpty: Int?
    /// Lowest and highest level today, as the battery itself remembers them.
    public var lowToday: Int?
    public var highToday: Int?

    public init(level: Int = 50, plugged: Bool = false, charging: Bool = false, full: Bool = false, volts: Double = 11.5,
                battery: Double = 0, chargerGives: Double? = nil, macUses: Double? = nil, temperature: Double? = 25,
                rounds: Int = 100, roundsMadeFor: Int = 1000, whenNew: Double = 8000, fullToday: Double = 7600,
                insideNow: Double = 3800, cells: [Double] = [], charger: Charger? = nil, macSaysToFull: Int? = nil,
                macSaysToEmpty: Int? = nil, lowToday: Int? = nil, highToday: Int? = nil) {
        self.level = level; self.plugged = plugged; self.charging = charging; self.full = full; self.volts = volts
        self.battery = battery; self.chargerGives = chargerGives; self.macUses = macUses; self.temperature = temperature
        self.rounds = rounds; self.roundsMadeFor = roundsMadeFor; self.whenNew = whenNew; self.fullToday = fullToday
        self.insideNow = insideNow; self.cells = cells; self.charger = charger; self.macSaysToFull = macSaysToFull
        self.macSaysToEmpty = macSaysToEmpty; self.lowToday = lowToday; self.highToday = highToday
    }

    /// A number from the Mac's list, whatever kind it is stored as. The Mac writes "out of the battery" as a
    /// huge positive number; that is turned back into a minus.
    static func number(_ any: Any?) -> Double? {
        switch any {
        case let value as UInt64: return Double(Int64(bitPattern: value))
        case let value as Int: return Double(value)
        case let value as Double: return value
        case let value as NSNumber: return value.doubleValue
        default: return nil
        }
    }

    /// Reads the Mac's own battery list ("AppleSmartBattery"). Nil when it is not a battery's list.
    public static func parse(_ list: [String: Any]) -> Reading? {
        guard let level = number(list["CurrentCapacity"]), let milliVolts = number(list["Voltage"]) else { return nil }
        var reading = Reading()
        reading.level = Int(level)
        reading.plugged = list["ExternalConnected"] as? Bool ?? false
        reading.charging = list["IsCharging"] as? Bool ?? false
        reading.full = list["FullyCharged"] as? Bool ?? false
        reading.volts = milliVolts / 1000
        let milliAmps = number(list["Amperage"]) ?? number(list["InstantAmperage"]) ?? 0
        reading.battery = milliAmps / 1000 * reading.volts
        // Hundredths of a degree.
        reading.temperature = number(list["Temperature"]).map { $0 / 100 }
        reading.rounds = Int(number(list["CycleCount"]) ?? 0)
        reading.roundsMadeFor = Int(number(list["DesignCycleCount9C"]) ?? 1000)
        reading.whenNew = number(list["DesignCapacity"]) ?? 0
        reading.fullToday = number(list["NominalChargeCapacity"]) ?? number(list["AppleRawMaxCapacity"]) ?? 0
        reading.insideNow = number(list["AppleRawCurrentCapacity"]) ?? reading.fullToday * level / 100
        let data = list["BatteryData"] as? [String: Any] ?? [:]
        reading.cells = (data["CellVoltage"] as? [Any] ?? []).compactMap { number($0) }.filter { $0 > 0 }.map { $0 / 1000 }
        reading.lowToday = number(data["DailyMinSoc"]).map { Int($0) }
        reading.highToday = number(data["DailyMaxSoc"]).map { Int($0) }
        if reading.plugged, let adapter = list["AdapterDetails"] as? [String: Any], let watts = number(adapter["Watts"]), watts > 0 {
            let words = ((adapter["Name"] as? String) ?? (adapter["Description"] as? String) ?? "").lowercased()
            let name = words.contains("magsafe") ? "MagSafe charger" : (words.contains("pd") || words.contains("usb")) ? "USB-C charger" : "Charger"
            reading.charger = Charger(watts: Int(watts), name: name)
        }
        if let telemetry = list["PowerTelemetryData"] as? [String: Any] {
            // Thousandths of a watt.
            reading.chargerGives = number(telemetry["SystemPowerIn"]).map { max(0, $0 / 1000) }
            reading.macUses = number(telemetry["SystemLoad"]).map { max(0, $0 / 1000) }
        }
        // 65535 is the Mac's way of saying "no guess".
        reading.macSaysToFull = number(list["AvgTimeToFull"]).map { Int($0) }.flatMap { $0 > 0 && $0 < 6000 ? $0 : nil }
        reading.macSaysToEmpty = number(list["AvgTimeToEmpty"]).map { Int($0) }.flatMap { $0 > 0 && $0 < 6000 ? $0 : nil }
        return reading
    }

    /// A charger is plugged in, but (almost) no power comes from it (0.6.5): a dead socket, a loose cable,
    /// a monitor or hub that gives nothing. The Mac still says "attached".
    /// Only while the battery really empties (> 1 W out), so a Mac holding its level with a tiny load never counts.
    public var noPower: Bool { plugged && (chargerGives.map { $0 < 1 } ?? false) && battery < -1 }
    /// Plugged in AND power really comes in.
    public var powered: Bool { plugged && !noPower }

    /// Volts of a full battery at rest: every cell about 3.82.
    public var restVolts: Double { cells.isEmpty ? 11.46 : Double(cells.count) * 3.82 }
    /// Watt-hours the battery holds when the Mac calls it full today.
    public var wattHoursFull: Double { fullToday / 1000 * restVolts }
}

/// The power river: what comes from the charger, and where it goes.
public struct Flow: Equatable {
    public var fromCharger: Double
    public var toMac: Double
    /// Into the battery (+) or out of it (−).
    public var toBattery: Double

    public init(_ reading: Reading) {
        toBattery = reading.battery
        if reading.powered {
            let mac = reading.macUses ?? max(0, (reading.chargerGives ?? 0) - reading.battery)
            toMac = mac
            fromCharger = reading.chargerGives ?? max(0, mac + reading.battery)
        } else {
            fromCharger = 0
            toMac = reading.macUses ?? max(0, -reading.battery)
        }
    }

    /// The battery neither fills nor empties (under one watt either way).
    public var batteryRests: Bool { abs(toBattery) < 1 }
}

/// How the app writes its figures.
public enum Words {
    public static func watts(_ value: Double) -> String { "\(Int(value.rounded())) W" }
    /// "+51 W" into the battery, "−18 W" out of it.
    public static func signedWatts(_ value: Double) -> String {
        let whole = Int(value.rounded())
        return whole > 0 ? "+\(whole) W" : whole < 0 ? "\u{2212}\(-whole) W" : "0 W"
    }
    public static func percent(_ value: Int) -> String { "\(value) %" }
    public static func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }
    /// "1:20" for 80 minutes.
    public static func clock(minutes: Int) -> String {
        let m = max(0, minutes)
        return "\(m / 60):" + String(format: "%02d", m % 60)
    }
    /// "1,000".
    public static func count(_ value: Int) -> String {
        let digits = String(abs(value))
        var out = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { out.append(",") }
            out.append(digit)
        }
        return (value < 0 ? "\u{2212}" : "") + out
    }
    /// "07:05" for 425 minutes after midnight.
    public static func timeOfDay(minutes: Int) -> String {
        String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60)
    }
    /// One decimal: "4.16".
    public static func volts(_ value: Double) -> String { String(format: "%.2f V", value) }
    public static func hours(_ value: Double) -> String {
        if value < 0.05 { return "0 h" }
        return value < 10 ? String(format: "%.1f h", value) : "\(Int(value.rounded())) h"
    }
}
