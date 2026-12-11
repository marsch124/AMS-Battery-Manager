import Foundation

/// The coach line: one plain piece of advice on top of the panel, picked from the live figures.
public struct Coach: Equatable {
    /// How loud the line is: all fine (green), worth a look (amber), harmful (red).
    public enum Tone: String, Equatable { case fine, note, harm }
    public var tone: Tone
    public var text: String

    public init(tone: Tone, text: String) { self.tone = tone; self.text = text }

    /// `clock`: writes a moment as "07:00".
    /// `truth`: the truth run on now; `truthDue`: a truth run is due.
    public static func line(reading: Reading, hold: Hold, phase: Steering.Phase, charger: ChargerCheck.Verdict,
                            left: TimeLeft.Answer, clock: (Double) -> String,
                            truth: TruthRun? = nil, truthDue: Bool = false) -> Coach {
        let degrees = reading.temperature.map { Words.degrees($0) } ?? ""
        let heat = Heat.level(reading.temperature)
        if heat == .hot {
            if phase == .heatPause {
                return Coach(tone: .harm, text: "Hot (\(degrees)). Filling up waits until the battery has cooled.")
            }
            return Coach(tone: .harm, text: reading.charging ? "Hot (\(degrees)) while charging. Give the Mac air, or unplug for a while."
                                                              : "The battery is hot (\(degrees)). Give the Mac some air.")
        }
        if case .truthRun = phase, let run = truth {
            let waiting = (run.stage == .drain && reading.plugged) || (run.stage == .refill && !reading.plugged)
                || (run.stage == .fill && !reading.plugged)
            return Coach(tone: waiting ? .note : .fine, text: run.words(reading, clock: clock))
        }
        if !reading.plugged, reading.level <= 10 { return Coach(tone: .harm, text: "Nearly empty. Plug in now.") }
        if !reading.plugged, reading.level <= LowPowerRule.level { return Coach(tone: .note, text: "Getting low. Plug in when you can.") }
        if charger == .noPower { return Coach(tone: reading.level <= 10 ? .harm : .note, text: "A charger is plugged in, but no power comes in. Check the wall socket and the cable.") }
        if charger == .tooWeak { return Coach(tone: .note, text: "This charger gives less than the Mac uses. The battery is emptying.") }
        switch phase {
        case .heatPause:
            return Coach(tone: .note, text: "Filling up waits until the battery has cooled (\(degrees)).")
        case .fillOnce:
            return Coach(tone: .fine, text: reading.full || reading.level >= 100 ? "Full. Your level counts again once you unplug."
                                                                                  : "Filling up to 100 % once. Your level counts again once you unplug.")
        case .fullByFilling(let deadline):
            return Coach(tone: .fine, text: "Filling up, to be full by \(clock(deadline)).")
        case .fullByWaiting(let deadline, let start):
            return Coach(tone: .fine, text: "Holding at \(hold.limit) % until \(clock(start)), then filling up for \(clock(deadline)).")
        case .off, .holding, .truthRun:
            break
        }
        if reading.plugged {
            if hold.holding(reading) {
                if truthDue { return Coach(tone: .note, text: "Holding at \(hold.limit) %. A truth run is due: start it under Your level.") }
                return Coach(tone: .fine, text: "Holding at \(hold.limit) %. All fine.")
            }
            if phase == .off || hold.limit >= 100 {
                if !hold.supported { return Coach(tone: .fine, text: "Charging to 100 %. This Mac has no charge limit to hold a level.") }
                if reading.level >= 95 { return Coach(tone: .note, text: "Full and at the plug. Holding a level is kinder to the battery.") }
            }
            if heat == .warm, reading.charging {
                return Coach(tone: .note, text: "A little warm (\(degrees)) while charging. Fine, but cooler is kinder.")
            }
            if reading.charging {
                let words = TimeLeft.words(left)
                return Coach(tone: .fine, text: "Charging" + (words.isEmpty ? "." : ": " + words + "."))
            }
            return Coach(tone: .fine, text: "At the plug. All fine.")
        }
        if heat == .warm { return Coach(tone: .note, text: "A little warm (\(degrees)). Fine, but cooler is kinder.") }
        let words = TimeLeft.words(left)
        return Coach(tone: .fine, text: "On battery" + (words.isEmpty ? "." : ", about " + words + "."))
    }
}

/// The mark in the menu bar: a small battery whose colour tells the level.
public struct Mark: Equatable {
    /// What is drawn inside the battery besides its filling.
    public enum Sign: String, Equatable { case none, bolt, plug }
    /// The colour tells the level (0.3, his ask): green above 40 %, yellow from 20 to 40 %, red under 20 %.
    public enum Tint: String, Equatable { case green, yellow, red }

    /// Above this the mark is green.
    public static let greenAbove = 40
    /// Under this the mark is red.
    public static let redUnder = 20

    /// 0 to 1.
    public var fill: Double
    public var sign: Sign
    public var tint: Tint
    /// The level as a figure next to the mark (0.4, his ask): only under 20 %, else nil.
    public var number: Int?

    public init(fill: Double, sign: Sign, tint: Tint, number: Int? = nil) {
        self.fill = fill; self.sign = sign; self.tint = tint; self.number = number
    }

    public init(reading: Reading, hold: Hold) {
        fill = Double(max(0, min(100, reading.level))) / 100
        sign = reading.filling ? .bolt : reading.plugged ? .plug : .none
        tint = Self.tint(level: reading.level)
        number = Self.number(level: reading.level)
    }

    /// The figure next to the mark: shown under 20 % (the red range), hidden from 20 % up.
    public static func number(level: Int) -> Int? {
        level < redUnder ? max(0, level) : nil
    }

    /// The colour for a level.
    public static func tint(level: Int) -> Tint {
        if level > greenAbove { return .green }
        if level < redUnder { return .red }
        return .yellow
    }

    /// What hovering over the mark says.
    public static func hover(reading: Reading, flow: Flow, left: TimeLeft.Answer, hold: Hold) -> String {
        var parts = [Words.percent(reading.level)]
        if hold.holding(reading) {
            parts.append("holding at \(hold.limit) %")
        } else if reading.charging {
            parts.append("charging " + Words.signedWatts(flow.toBattery))
        } else if reading.plugged {
            parts.append("at the plug")
        } else {
            parts.append("on battery " + Words.signedWatts(flow.toBattery))
        }
        let words = TimeLeft.words(left)
        if !words.isEmpty { parts.append(words) }
        return parts.joined(separator: " · ")
    }
}

/// When the big battery screen shows (0.4 at start, 0.5 also on plugging in).
public enum SplashRule {
    /// At start: not again within 10 minutes, so an automatic restart does not show it each time.
    public static let startGap: Double = 600
    /// On plugging in: not again within 30 seconds, so a loose cable does not flash it again and again.
    public static let plugGap: Double = 30

    /// True when the charger was just plugged in (unplugged before, plugged now) and the last plug-in screen is long enough ago.
    public static func showOnPlug(wasPlugged: Bool?, plugged: Bool, secondsSinceLast: Double) -> Bool {
        wasPlugged == false && plugged && secondsSinceLast > plugGap
    }

    /// True when the charger was just pulled out (plugged before, unplugged now), at most once in 30 seconds (0.6.2).
    public static func showOnUnplug(wasPlugged: Bool?, plugged: Bool, secondsSinceLast: Double) -> Bool {
        wasPlugged == true && !plugged && secondsSinceLast > plugGap
    }

    /// How long the screen stays (0.6.2: 8 s, was 3.5), so the charger's watts have time to come in.
    public static let showFor: Double = 8

    /// Under this level the big battery screen shows once (0.6).
    public static let lowLine = 20
    /// ... and not again within 10 minutes, so a level wobbling between 20 and 19 % does not flash it again and again.
    public static let lowGap: Double = 600

    /// True when the level just dropped under 20 % on battery: it was 20 % or more, now it is less. Shows again only
    /// after the level has been back at 20 % or more.
    public static func showOnLow(wasLevel: Int?, level: Int, plugged: Bool, secondsSinceLast: Double = .infinity) -> Bool {
        guard let wasLevel, !plugged, secondsSinceLast > lowGap else { return false }
        return wasLevel >= lowLine && level < lowLine
    }
}
