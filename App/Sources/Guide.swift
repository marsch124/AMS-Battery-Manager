import BatteryCore
import Foundation

/// The texts of "How it works" and "What's new". Short lines, one sentence each.

struct GuideLine: Identifiable {
    let id = UUID()
    /// A number 1 to 6 matches a numbered circle on the part's picture.
    var number: Int?
    let text: String
}

struct GuidePart: Identifiable {
    var id: String { title }
    let title: String
    let symbol: String
    let part: Part
    /// The name of the picture in the app: "<name>-day" and "<name>-night". Missing files show nothing.
    var picture: String?
    let lines: [GuideLine]
}

/// What a sign looks like next to its words.
enum SignLook {
    case mark(Mark)
    case dot(Part)
}

struct GuideSign: Identifiable {
    let id = UUID()
    let look: SignLook
    let name: String
    let meaning: String
}

struct NewsGroup: Identifiable {
    var id: String { title }
    let title: String
    let items: [String]
}

struct NewsEntry: Identifiable {
    var id: String { version }
    let version: String
    let date: String
    let groups: [NewsGroup]
}

enum Guide {
    private static func lines(_ texts: [String], numbered: Bool = false) -> [GuideLine] {
        texts.enumerated().map { GuideLine(number: numbered ? $0.offset + 1 : nil, text: $0.element) }
    }

    static let parts: [GuidePart] = [
        GuidePart(title: "The mark in the menu bar", symbol: "battery.75percent", part: .battery, picture: "guide-mark", lines: lines([
            "A small battery shows how full the Mac is.",
            "A bolt inside means it is charging.",
            "A plug inside means it is at the plug and not charging.",
            "The mark turns green while the Mac holds your level, and amber when the battery is low or hot.",
            "In every other case it stays plain, black by day and white by night.",
        ])),
        GuidePart(title: "The panel", symbol: "rectangle.grid.1x2.fill", part: .pages, picture: "guide-panel", lines: lines([
            "The top line says in a few words how the battery is doing.",
            "The power river shows what the charger gives and where it goes: the Mac and the battery.",
            "Your level now, and the time left worked out from your own last ten minutes.",
            "Your level card holds your level, fills up once and sets a full-by time.",
            "Four tiles: health, temperature, cells and the charger.",
            "A small graph, the hungriest app, your other batteries, and the buttons for graphs and Settings.",
        ], numbered: true)),
        GuidePart(title: "Your level: hold, fill up once, full by", symbol: "lock.fill", part: .level, picture: "guide-level", lines: lines([
            "Hold my level keeps the battery at 80, 85, 90 or 95 % with the Mac's own charge limit.",
            "The Mac keeps holding it while it sleeps or while the app is closed.",
            "Fill up once charges to 100 % this time; it ends when you pull the plug, or after 12 hours.",
            "Full by makes the battery full at a time you set, once or on days of the week.",
            "While the Mac sleeps, Full by needs the helper to wake it.",
        ])),
        GuidePart(title: "Heat guard", symbol: "thermometer.high", part: .heat, picture: "guide-heat", lines: lines([
            "Heat guard looks after a fill-up (Fill up once or Full by).",
            "At 35° or warmer it pauses the fill-up and goes back to your level.",
            "It carries on once the battery is under 33°.",
            "It cannot stop charging below your level.",
        ])),
        GuidePart(title: "Health, cells and temperature", symbol: "heart.fill", part: .health, picture: "guide-health", lines: lines([
            "Health compares the full battery now with the battery when it was new.",
            "Rounds count the charge cycles used, next to the number it was made for.",
            "Once a day the app writes down your health, and gives a forecast.",
            "The cells inside should stand at nearly the same volts.",
            "Temperature is warm from 30° and hot from 35°.",
        ])),
        GuidePart(title: "Charger check and hungriest app", symbol: "powerplug.fill", part: .charger, picture: "guide-charger", lines: lines([
            "The charger tile says how many watts the charger can give, and whether that is enough.",
            "A small charger fills the Mac slowly.",
            "A charger that gives less than the Mac uses leaves the battery emptying.",
            "Hungriest app names the app that uses the most energy right now.",
        ])),
        GuidePart(title: "Graphs and week", symbol: "chart.xyaxis.line", part: .pages, picture: "guide-graphs", lines: lines([
            "The button Graphs and week opens a larger window.",
            "It draws level, power and temperature over an hour, a day or a week.",
            "Move the pointer over a graph to read that moment.",
            "Below are the week in figures and the health history with its forecast.",
            "The small graph in the panel shows one of them; you pick it in Settings.",
        ])),
        GuidePart(title: "Notices", symbol: "bell.fill", part: .note, picture: "guide-notices", lines: lines([
            "Six kinds of notice, each with its own switch in Settings.",
            "Each one comes once, then waits before it comes again.",
            "The Mac asks once whether the app may send notices.",
        ])),
        GuidePart(title: "Low Power Mode by itself", symbol: "leaf.fill", part: .battery, picture: "guide-lowpower", lines: lines([
            "At 20 % or less on battery the app switches Low Power Mode on.",
            "At the plug it switches it off again, but only if the app switched it on.",
            "If you switch it off yourself, it stays off until you have plugged in.",
            "It needs the small helper: the Mac asks for your Mac password once.",
            "The helper can only switch Low Power Mode and wake the Mac for Full by.",
        ])),
        GuidePart(title: "Other batteries", symbol: "headphones", part: .others, picture: "guide-others", lines: lines([
            "Headphones, keyboards, mice and trackpads that report their battery show in the panel.",
            "At 15 % a notice tells you, if that notice is on.",
        ])),
        GuidePart(title: "The right-click menu", symbol: "cursorarrow.click.2", part: .pages, picture: nil, lines: lines([
            "Right-click the mark for a short menu.",
            "Hold my level switches your level on and off; a tick means it is on.",
            "Fill up once starts or stops a fill-up.",
            "Graphs and Settings open their windows, and Quit leaves the app.",
        ])),
        GuidePart(title: "Settings", symbol: "gearshape.fill", part: .pages, picture: "guide-settings", lines: lines([
            "Settings holds every switch: open at login, your level, the week plan, notices, Low Power Mode and the small graph.",
            "A change counts at once; Done closes the window.",
        ])),
    ]

    static let signs: [GuideSign] = [
        GuideSign(look: .mark(Mark(fill: 0.6, sign: .none, tint: .plain)), name: "Plain mark",
                  meaning: "The fill is your level. Plain means nothing needs you."),
        GuideSign(look: .mark(Mark(fill: 0.6, sign: .bolt, tint: .plain)), name: "Bolt in the mark", meaning: "The battery is charging."),
        GuideSign(look: .mark(Mark(fill: 0.8, sign: .plug, tint: .plain)), name: "Plug in the mark", meaning: "At the plug, but not charging."),
        GuideSign(look: .mark(Mark(fill: 0.8, sign: .plug, tint: .green)), name: "Green mark", meaning: "The Mac holds your level."),
        GuideSign(look: .mark(Mark(fill: 0.15, sign: .none, tint: .amber)), name: "Amber mark", meaning: "The battery is low or hot."),
        GuideSign(look: .dot(.charger), name: "Blue", meaning: "The charger."),
        GuideSign(look: .dot(.mac), name: "Purple", meaning: "What the Mac uses."),
        GuideSign(look: .dot(.battery), name: "Green", meaning: "The battery, and \u{201C}all fine\u{201D}."),
        GuideSign(look: .dot(.level), name: "Coral", meaning: "Your level: hold, fill up once, full by."),
        GuideSign(look: .dot(.health), name: "Pink", meaning: "Health."),
        GuideSign(look: .dot(.heat), name: "Copper", meaning: "Temperature."),
        GuideSign(look: .dot(.cells), name: "Olive", meaning: "The cells."),
        GuideSign(look: .dot(.others), name: "Indigo", meaning: "Other batteries."),
        GuideSign(look: .dot(.note), name: "Amber", meaning: "A note that needs your eye."),
        GuideSign(look: .dot(.harm), name: "Red", meaning: "Something that harms the battery."),
        GuideSign(look: .dot(.pages), name: "Slate", meaning: "Settings and the app's own pages."),
    ]

    static let news: [NewsEntry] = [
        NewsEntry(version: "0.1", date: "8 December 2026", groups: [
            NewsGroup(title: "New", items: [
                "A small battery in the menu bar shows your level.",
                "The mark gets colour only when it matters: green while the Mac holds your level, amber when the battery is low or hot.",
                "A bolt in the mark means charging; a plug means at the plug and not charging.",
                "Click the mark to open the panel.",
                "The panel starts with one line from the coach about how the battery is doing.",
                "The power river shows what the charger gives and where it goes: the Mac and the battery.",
                "Time left is worked out from your own last ten minutes; the Mac's own guess is used only until enough readings are in.",
                "The charger check says whether the charger is big enough for this Mac.",
                "The hungriest app names the app that uses the most energy right now.",
                "The health tile shows your battery's health in per cent and its rounds.",
                "The health history writes down your health once a day and gives a forecast.",
                "The three cells inside the battery are shown in volts, with a word on whether they are even.",
                "The temperature watch shows the battery's temperature and when it is warm or hot.",
                "The week in figures sums up your last seven days.",
                "The window Graphs and week draws level, power and temperature over an hour, a day or a week; point at a graph to read that moment.",
                "Hold my level keeps the battery at 80, 85, 90 or 95 % with the Mac's own charge limit.",
                "The Mac keeps holding your level while it sleeps or while the app is closed.",
                "Fill up once charges to 100 % one time; it ends when you pull the plug, or after 12 hours.",
                "Heat guard pauses a fill-up while the battery is 35° or warmer, and carries on under 33°.",
                "Full by makes the battery full at a time you set, once.",
                "A week plan sets a full-by time for each day of the week.",
                "The coach line says in plain words what to do, or that all is fine.",
                "Notices come for a low battery, your level reached, charging stopped, a charger too weak, a hot battery and another battery running low.",
                "Each notice has its own switch.",
                "Low Power Mode by itself switches it on at 20 % on battery, and off again at the plug.",
                "Other batteries (headphones, keyboards, mice) show in the panel.",
                "A right-click on the mark opens a short menu: Hold my level, Fill up once, Graphs, Settings and Quit.",
                "Open at login brings the app back with the Mac.",
                "A small graph in the panel shows the one you pick in Settings.",
                "Settings, How it works and What's new live in one window.",
            ]),
        ]),
    ]
}
