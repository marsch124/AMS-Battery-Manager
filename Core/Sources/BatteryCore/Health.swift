import Foundation

/// How well the battery is, compared with a new one.
public enum Health {
    public enum Verdict: String, Equatable { case likeNew, good, tired, worn }

    /// Percent of what it held when new.
    public static func percent(_ reading: Reading) -> Int {
        if let mac = reading.macHealth, mac > 0 { return min(100, mac) }
        guard reading.whenNew > 0 else { return 0 }
        return min(100, Int((reading.fullToday / reading.whenNew * 100).rounded()))
    }

    /// Apple calls a battery under 80 % due for service.
    public static let serviceLevel = 80

    public static func verdict(percent: Int) -> Verdict {
        percent >= 90 ? .likeNew : percent >= serviceLevel ? .good : percent >= 70 ? .tired : .worn
    }

    /// One plain line.
    public static func words(percent: Int, rounds: Int, madeFor: Int) -> String {
        let over = rounds >= madeFor ? " It has done more rounds than it was made for." : ""
        switch verdict(percent: percent) {
        case .likeNew: return "Like new." + over
        case .good: return "Good for its age." + over
        case .tired: return "Getting tired: it runs shorter than it used to." + over
        case .worn: return "Worn: time to think about a new battery." + over
        }
    }

    /// One day's entry in the health history.
    public struct Day: Codable, Equatable {
        /// "2026-12-08".
        public var day: String
        /// What the Mac counts as full (mAh) and what it was when new.
        public var full: Double
        public var whenNew: Double
        public var rounds: Int
        /// The Mac's own figure that day, when known (older entries have none).
        public var mac: Int?
        public init(day: String, full: Double, whenNew: Double, rounds: Int, mac: Int? = nil) {
            self.day = day; self.full = full; self.whenNew = whenNew; self.rounds = rounds; self.mac = mac
        }
        public var percent: Double {
            if let mac, mac > 0 { return Double(mac) }
            return whenNew > 0 ? full / whenNew * 100 : 0
        }
    }

    /// Adds today's entry, or replaces it (the newest reading of a day counts). Days stay in order.
    public static func record(_ days: inout [Day], today: Day) {
        if let index = days.firstIndex(where: { $0.day == today.day }) { days[index] = today } else { days.append(today) }
        days.sort { $0.day < $1.day }
    }

    public enum Forecast: Equatable {
        /// Too few days to say anything: how many more are needed.
        case needsDays(Int)
        /// Not falling at all in the days kept.
        case steady
        /// Already under the service level.
        case below
        /// Days from the last entry until the service level is reached.
        case reaches(days: Int)
    }

    /// At least this many days of entries before the app dares a forecast.
    public static let daysForForecast = 14

    static func dayNumber(_ day: String) -> Double? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        return (date.timeIntervalSince1970 / 86400).rounded()
    }

    /// A straight line through the kept days: when does it cross the service level?
    public static func forecast(_ days: [Day]) -> Forecast {
        let points = days.compactMap { day in dayNumber(day.day).map { (x: $0, y: day.percent) } }
        guard let first = points.first, let last = points.last else { return .needsDays(daysForForecast) }
        if last.y < Double(serviceLevel) { return .below }
        let span = Int(last.x - first.x) + 1
        // Days the Mac was off leave no entry: five entries at the least, spread over two weeks.
        guard span >= daysForForecast, points.count >= 5 else {
            return .needsDays(max(1, daysForForecast - span, 5 - points.count))
        }
        let n = Double(points.count)
        let meanX = points.map(\.x).reduce(0, +) / n, meanY = points.map(\.y).reduce(0, +) / n
        let spread = points.map { ($0.x - meanX) * ($0.x - meanX) }.reduce(0, +)
        guard spread > 0 else { return .steady }
        let slope = points.map { ($0.x - meanX) * ($0.y - meanY) }.reduce(0, +) / spread
        // Less than one percent in ten years is no fall worth a date.
        guard slope < -1.0 / 3650 else { return .steady }
        let lineNow = meanY + slope * (last.x - meanX)
        return .reaches(days: max(0, Int(((Double(serviceLevel) - lineNow) / slope).rounded())))
    }

    public static func words(_ forecast: Forecast) -> String {
        switch forecast {
        case .needsDays(let days): return "A forecast needs \(days) more day\(days == 1 ? "" : "s") of readings."
        case .steady: return "Holding steady: no fall in the days kept."
        case .below: return "Already under 80 %, where Apple advises a new battery."
        case .reaches(let days):
            if days < 60 { return "At this pace it reaches 80 % in about \(max(1, days / 7)) week\(days / 7 <= 1 ? "" : "s")." }
            if days < 730 { return "At this pace it reaches 80 % in about \(days / 30) months." }
            return "At this pace it reaches 80 % in about \(days / 365) years."
        }
    }
}

/// The cells inside the battery: are they level with each other?
public enum Cells {
    public enum Verdict: Equatable { case unknown, even, apart, behind(cell: Int) }
    /// Volts between the fullest and the emptiest cell.
    public static func spread(_ cells: [Double]) -> Double {
        guard let low = cells.min(), let high = cells.max() else { return 0 }
        return high - low
    }
    public static let evenWithin = 0.03
    public static let behindFrom = 0.08

    public static func verdict(_ cells: [Double]) -> Verdict {
        guard cells.count >= 2, let low = cells.min() else { return .unknown }
        let gap = spread(cells)
        if gap <= evenWithin { return .even }
        if gap < behindFrom { return .apart }
        return .behind(cell: (cells.firstIndex(of: low) ?? 0) + 1)
    }
    public static func word(_ verdict: Verdict) -> String {
        switch verdict {
        case .unknown: return "No word"
        case .even: return "Even"
        case .apart: return "A little apart"
        case .behind(let cell): return "Cell \(cell) behind"
        }
    }
}

/// How warm the battery is. Apple: above 35° can harm it for good; battery makers call 30° and more "warm".
public enum Heat {
    public enum Level: Equatable { case unknown, fine, warm, hot }
    public static let warmFrom = 30.0
    public static let hotFrom = 35.0
    /// After a heat pause, charging to full carries on below this.
    public static let cooledBelow = 33.0

    public static func level(_ degrees: Double?) -> Level {
        guard let degrees else { return .unknown }
        return degrees >= hotFrom ? .hot : degrees >= warmFrom ? .warm : .fine
    }
    public static func word(_ level: Level) -> String {
        switch level {
        case .unknown: return "No word"
        case .fine: return "Fine"
        case .warm: return "Warm"
        case .hot: return "Hot"
        }
    }
}

/// Is the charger up to the job?
public enum ChargerCheck {
    public enum Verdict: Equatable { case none, noPower, fine, small, tooWeak }
    /// A charger this small fills a big MacBook only slowly.
    public static let smallUnder = 45

    /// `steadyBattery`: watts into the battery (+) or out of it (−), averaged over the last minutes.
    /// 0 W must last this long before it counts (no flash on plug-in or wake).
    public static let noPowerAfter = 20.0

    /// `noPowerFor`: seconds in a row that readings said "no power"; nil = not known, counts at once.
    public static func verdict(_ reading: Reading, steadyBattery: Double?, noPowerFor: Double? = nil) -> Verdict {
        guard reading.plugged else { return .none }
        // Not on one reading alone: 0 W must have lasted 20 seconds. (0.6.5 used the 10-minute battery average,
        // which still held the minutes the charger did give power, so it never said so.)
        if reading.noPower { return (noPowerFor ?? .infinity) >= noPowerAfter ? .noPower : .fine }
        // Plugged in, and the battery still empties: the charger gives less than the Mac uses.
        if let steadyBattery, steadyBattery < -2, !reading.full { return .tooWeak }
        if let charger = reading.charger, charger.watts < smallUnder { return .small }
        return .fine
    }
    public static func word(_ verdict: Verdict) -> String {
        switch verdict {
        case .none: return "Nothing plugged in"
        case .noPower: return "No power comes in"
        case .fine: return "Enough for the Mac"
        case .small: return "Slow, under 45 W"
        case .tooWeak: return "Too weak for the Mac"
        }
    }
}

/// The app that uses the most energy right now.
public enum Hungriest {
    /// Below this energy figure (the Mac's own "energy impact") nothing stands out.
    public static let atLeast = 15.0
    public static let skipped: Set<String> = ["kernel_task", "AMS Battery Manager", "top", "launchd", "WindowServer"]
    public static let plain: [String: String] = [
        "mds": "Spotlight", "mds_stores": "Spotlight", "mdworker": "Spotlight", "mdworker_shared": "Spotlight",
        "backupd": "Time Machine", "photoanalysisd": "Photos", "photolibraryd": "Photos", "mediaanalysisd": "Photos",
        "bird": "iCloud Drive", "cloudd": "iCloud", "fileproviderd": "iCloud Drive", "softwareupdated": "Software Update",
        "corespotlightd": "Spotlight", "suggestd": "Siri suggestions",
    ]

    /// The app's name for one program path: the first "….app" in the path, otherwise the last part.
    public static func appName(path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        let last = parts.last ?? path
        return plain[last] ?? last
    }

    /// The hungriest of these (name, energy figure), summed by app; nil when nothing stands out.
    public static func pick(_ rows: [(name: String, energy: Double)]) -> String? {
        var sums: [String: Double] = [:]
        for row in rows where !row.name.isEmpty && !skipped.contains(row.name) { sums[row.name, default: 0] += row.energy }
        guard let top = sums.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }),
              top.value >= atLeast else { return nil }
        return top.key
    }

    /// The hungriest apps, most first, summed by app: at most `count`, each using at least `least`.
    public static func top(_ rows: [(name: String, energy: Double)], count: Int = 3, least: Double = 2) -> [(name: String, energy: Double)] {
        var sums: [String: Double] = [:]
        for row in rows where !row.name.isEmpty && !skipped.contains(row.name) { sums[row.name, default: 0] += row.energy }
        return sums.filter { $0.value >= least }
            .sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
            .prefix(count).map { (name: $0.key, energy: $0.value) }
    }

    /// Reads the lines of `top -stats pid,power`: the last block counts (the first block of top is always zero).
    public static func parse(top text: String) -> [(pid: Int32, energy: Double)] {
        var blocks: [[(pid: Int32, energy: Double)]] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ", omittingEmptySubsequences: true)
            if words.first == "PID" { blocks.append([]); continue }
            guard !blocks.isEmpty, words.count >= 2, let pid = Int32(words[0]),
                  let energy = Double(words[1].replacingOccurrences(of: ",", with: ".")) else { continue }
            blocks[blocks.count - 1].append((pid, energy))
        }
        return blocks.last ?? []
    }
}

/// Another battery near the Mac: headphones, a keyboard, a mouse.
public struct OtherBattery: Equatable, Identifiable {
    public enum Kind: String, Equatable { case headphones, keyboard, mouse, trackpad, other }
    public var name: String
    public var kind: Kind
    /// For headphones: left, right and case each have their own; the lowest counts.
    public var parts: [(label: String, percent: Int)]
    public var id: String { name }
    public init(name: String, kind: Kind, parts: [(label: String, percent: Int)]) { self.name = name; self.kind = kind; self.parts = parts }
    public static func == (a: OtherBattery, b: OtherBattery) -> Bool {
        a.name == b.name && a.kind == b.kind && a.parts.map(\.label) == b.parts.map(\.label) && a.parts.map(\.percent) == b.parts.map(\.percent)
    }
    public var lowest: Int { parts.map(\.percent).min() ?? 0 }
    /// "80 %" or, when the parts differ, "L 80 · R 78 · Case 60".
    public var words: String {
        let values = Set(parts.map(\.percent))
        if parts.count <= 1 || values.count == 1 { return Words.percent(lowest) }
        return parts.map { "\($0.label) \($0.percent)" }.joined(separator: " · ")
    }

    static func percent(_ any: Any?) -> Int? {
        if let text = any as? String { return Int(text.filter(\.isNumber)) }
        return Reading.number(any).map { Int($0) }
    }

    /// Reads the Mac's own Bluetooth list (`system_profiler SPBluetoothDataType -json`): only devices that say a level.
    public static func parse(bluetooth json: [String: Any]) -> [OtherBattery] {
        var found: [OtherBattery] = []
        for section in json["SPBluetoothDataType"] as? [[String: Any]] ?? [] {
            // Only devices connected now: a level remembered from last week is no news.
            for key in ["device_connected"] {
                for entry in section[key] as? [[String: Any]] ?? [] {
                    for (name, value) in entry {
                        guard let facts = value as? [String: Any] else { continue }
                        var parts: [(String, Int)] = []
                        for (label, fact) in [("", "device_batteryLevelMain"), ("L", "device_batteryLevelLeft"),
                                              ("R", "device_batteryLevelRight"), ("Case", "device_batteryLevelCase")] {
                            if let level = percent(facts[fact]), level > 0 || fact == "device_batteryLevelMain" { parts.append((label, level)) }
                        }
                        guard !parts.isEmpty else { continue }
                        let type = (facts["device_minorType"] as? String ?? "").lowercased()
                        let kind: Kind = type.contains("headphone") || type.contains("headset") ? .headphones
                            : type.contains("keyboard") ? .keyboard : type.contains("mouse") ? .mouse
                            : type.contains("trackpad") ? .trackpad : .other
                        found.append(OtherBattery(name: name, kind: kind, parts: parts.map { (label: $0.0, percent: $0.1) }))
                    }
                }
            }
        }
        return found.sorted { $0.name < $1.name }
    }
}

/// The Mac's own battery health from `system_profiler SPPowerDataType -json`.
public enum MacHealth {
    /// "83 %" under sppower_battery_health_info › sppower_battery_health_maximum_capacity; nil when missing.
    public static func parse(_ json: [String: Any]) -> Int? {
        for item in json["SPPowerDataType"] as? [[String: Any]] ?? [] {
            if let info = item["sppower_battery_health_info"] as? [String: Any],
               let text = info["sppower_battery_health_maximum_capacity"] as? String,
               let value = Int(text.filter(\.isNumber)), value > 0, value <= 100 { return value }
        }
        return nil
    }
}
