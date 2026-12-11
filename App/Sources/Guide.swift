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
    case symbol(String, Part)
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
            "Its filling is green above 40 %, yellow from 20 to 40 %, red under 20 %.",
            "A bolt inside means it is charging; it glows slowly on and off.",
            "A plug inside means it is at the plug and not charging.",
            "Under 20 % your level stands in red next to it, for example 14%.",
        ])),
        GuidePart(title: "The start screen", symbol: "battery.100percent", part: .pages, picture: "guide-splash", lines: lines([
            "When the app starts, when you plug in or pull out the cable, and once when the level drops under 20 %, a very large battery shows your level for 8 seconds.",
            "Under the figure: today's lowest and highest level, then the power river with its sparks running, as in the panel.",
            "Same colours and signs as the menu bar mark; press Esc or click it to close it sooner.",
            "Four switches in Settings › General: Start screen, Big battery when you plug in, when you unplug, under 20 %.",
        ])),
        GuidePart(title: "The panel", symbol: "rectangle.grid.1x2.fill", part: .pages, picture: "guide-panel", lines: lines([
            "The top line says in a few words how the battery is doing.",
            "The power river shows what Power in gives (a charger or a power bank) and where it goes: Mac uses and Mac battery; small sparks run along it while the panel is open.",
            "Your level inside a battery, the time left, and today's lowest and highest level.",
            "Your level card holds your level, fills up once and sets a full-by time.",
            "Four tiles: health, temperature, cells and Power in; click one to read what it means.",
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
        GuidePart(title: "Click to read what it means", symbol: "info.circle.fill", part: .pages, picture: "guide-explain", lines: lines([
            "Everything with a small i opens a box under it: what the figure means, and what to do.",
            "That works for today's range, the four tiles and the hungriest app.",
            "Warm and hot say what to do; weak Power in says how to fix it.",
            "The hungriest app box lists the three hungriest apps and opens Activity Monitor.",
            "Click Close, or the same place again, to close it.",
        ])),
        GuidePart(title: "Health, cells and temperature", symbol: "heart.fill", part: .health, picture: "guide-health", lines: lines([
            "Health compares the full battery now with the battery when it was new.",
            "Rounds count the charge cycles used, next to the number it was made for.",
            "Once a day the app writes down your health, and gives a forecast.",
            "The cells inside should stand at nearly the same volts; one bar per cell shows each one.",
            "Temperature is warm from 30° and hot from 35°.",
        ])),
        GuidePart(title: "Power in check and hungriest app", symbol: "powerplug.fill", part: .charger, picture: "guide-charger", lines: lines([
            "The Power in tile says how many watts come in from the cable (a charger or a power bank), and whether that is enough.",
            "Slow, under 45 W fills the Mac slowly.",
            "Too weak for the Mac: less power comes in than the Mac uses, so the Mac battery is emptying. Enough for the Mac is fine.",
            "Hungriest app names the app that uses the most energy right now; it changes as you work.",
        ])),
        GuidePart(title: "Graphs and week", symbol: "chart.xyaxis.line", part: .pages, picture: "guide-graphs", lines: lines([
            "The button Graphs and week opens a larger window.",
            "It draws level, power and temperature over an hour, a day or a week.",
            "Move the pointer over a graph to read that moment.",
            "Below are the week in figures and the health history with its forecast.",
            "The small graph in the panel shows one of them, with times every 6 hours under it; you pick it in Settings.",
        ])),
        GuidePart(title: "Notices", symbol: "bell.fill", part: .note, picture: "guide-notices", lines: lines([
            "Seven kinds of notice, each with its own switch in Settings.",
            "Each one comes once, then waits before it comes again.",
            "The Mac asks once whether the app may send notices.",
        ])),
        GuidePart(title: "Truth run", symbol: "arrow.trianglehead.2.clockwise.rotate.90", part: .level, picture: "guide-truthRun", lines: lines([
            "A truth run is one full round, so the battery's own count of what it holds stays honest.",
            "Four steps: charge to 100 %, stay plugged in for an hour, use the Mac on battery down to 10 %, charge to 100 % again.",
            "It is due 14 days after you first use the app, then every 90 days; a notice and the coach line tell you.",
            "You press Start under Your level, or Start now in Settings; Stop ends it at any time.",
            "A notice tells you when to unplug, when to plug in again, and when it is done.",
            "If the battery gets hot, filling waits until it has cooled.",
            "A run not finished after 7 days is given up; when it is done, your level counts again.",
            "Settings shows the last run, with your health before and after.",
        ])),
        GuidePart(title: "Low Power Mode by itself", symbol: "leaf.fill", part: .battery, picture: "guide-lowpower", lines: lines([
            "At 20 % or less on battery the app switches Low Power Mode on.",
            "At the plug it switches it off again, but only if the app switched it on.",
            "If you switch it off yourself, it stays off until you have plugged in.",
            "It needs the small helper: the Mac asks for your Mac password once.",
            "The helper can only switch Low Power Mode, wake the Mac for Full by and set the charger light.",
        ])),
        GuidePart(title: "Charger light", symbol: "light.beacon.max.fill", part: .battery, picture: "guide-lowpower", lines: lines([
            "The light on the MagSafe cable tells your level without opening the panel.",
            "Amber means the Mac is still filling the battery.",
            "Green means your level is reached.",
            "Unplugged, switched off or with the app closed, the Mac decides the light again.",
            "The switch Charger light tells your level sits under With the small helper, and is on at first.",
            "It needs the helper in its new version: press Update helper\u{2026} once and type your Mac password.",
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
            "Settings holds every switch: open at login, your level, the week plan, notices, Low Power Mode, the charger light, the truth run and the small graph.",
            "A change counts at once; Done closes the window.",
        ])),
    ]

    static let signs: [GuideSign] = [
        GuideSign(look: .mark(Mark(fill: 0.7, sign: .none, tint: .green)), name: "Green mark", meaning: "More than 40 % left."),
        GuideSign(look: .mark(Mark(fill: 0.3, sign: .none, tint: .yellow)), name: "Yellow mark", meaning: "20 to 40 % left."),
        GuideSign(look: .mark(Mark(fill: 0.12, sign: .none, tint: .red, number: 12)), name: "Red mark with a figure", meaning: "Under 20 % left: plug in soon. The small figure right of it is your level."),
        GuideSign(look: .mark(Mark(fill: 0.6, sign: .bolt, tint: .green)), name: "Bolt in the mark", meaning: "Watts really go into the battery; the bolt glows slowly on and off."),
        GuideSign(look: .mark(Mark(fill: 0.8, sign: .plug, tint: .green)), name: "Plug in the mark", meaning: "At the plug, but nothing goes into the Mac battery (holding, or Power in is too weak)."),
        GuideSign(look: .dot(.level), name: "Truth run steps", meaning: "Four small bars: a filled bar is a step done or now, a pale bar is a step still to come."),
        GuideSign(look: .dot(.note), name: "Amber cable light", meaning: "The light on the cable: the Mac is still filling."),
        GuideSign(look: .dot(.battery), name: "Green cable light", meaning: "The light on the cable: your level is reached."),
        GuideSign(look: .symbol("info.circle", .pages), name: "Small i", meaning: "Click for what it means and what to do; filled while its box is open."),
        GuideSign(look: .symbol("bolt.fill", .battery), name: "Bolt next to your level", meaning: "Watts really go into the battery."),
        GuideSign(look: .symbol("exclamationmark.triangle.fill", .note), name: "Amber ring around a tile", meaning: "This needs your eye: health under 80 %, cells apart, or Power in too weak. Click the tile for what to do."),
        GuideSign(look: .symbol("exclamationmark.triangle.fill", .harm), name: "Red ring around a tile", meaning: "This harms the battery: it is hot."),
        GuideSign(look: .dot(.levelYellow), name: "Level panel colour", meaning: "The panel around your level: green above 40 %, yellow 20 to 40 %, red under 20 % \u{2014} like the menu bar mark."),
        GuideSign(look: .symbol("ellipsis", .charger), name: "Moving sparks in the river", meaning: "Power flowing; the faster, the more watts."),
        GuideSign(look: .symbol("powerplug.fill", .pages), name: "Grey tile, dotted edge, plug crossed out", meaning: "Nothing plugged in. Blue always means power really comes in."),
        GuideSign(look: .symbol("exclamationmark.triangle.fill", .note), name: "Grey Power in tile with an amber ring", meaning: "Something is plugged in, but no power comes from it: a power bank empty or off, or a socket off."),
        GuideSign(look: .symbol("square.split.2x1.fill", .cells), name: "Bars in the cells tile", meaning: "One bar per cell, as high as its volts."),
        GuideSign(look: .dot(.charger), name: "Blue", meaning: "Power in: a charger or power bank."),
        GuideSign(look: .dot(.chargerSoft), name: "Pale blue", meaning: "In the river: where the power in goes \u{2014} the Mac and the Mac battery."),
        GuideSign(look: .symbol(RiverView.macBattery, .charger), name: "Battery with a Mac inside", meaning: "The Mac battery: the Mac's own battery, inside the Mac \u{2014} not a power bank."),
        GuideSign(look: .dot(.mac), name: "Purple", meaning: "Mac uses: what the Mac uses, in the graphs and the hungriest app."),
        GuideSign(look: .dot(.battery), name: "Green", meaning: "The Mac battery, and \u{201C}all fine\u{201D}."),
        GuideSign(look: .dot(.level), name: "Grey", meaning: "Your level: hold, fill up once, full by."),
        GuideSign(look: .dot(.health), name: "Pink", meaning: "Health."),
        GuideSign(look: .dot(.heat), name: "Copper", meaning: "Temperature."),
        GuideSign(look: .dot(.cells), name: "Olive", meaning: "The cells."),
        GuideSign(look: .dot(.others), name: "Indigo", meaning: "Other batteries."),
        GuideSign(look: .dot(.note), name: "Amber", meaning: "A note that needs your eye."),
        GuideSign(look: .dot(.harm), name: "Red", meaning: "Something that harms the battery."),
        GuideSign(look: .dot(.pages), name: "Slate", meaning: "Settings and the app's own pages."),
    ]

    static let news: [NewsEntry] = [
        NewsEntry(version: "0.7", date: "11 December 2026", groups: [
            NewsGroup(title: "Changed", items: [
                "New words, because \"Battery\" meant only the Mac's own battery, while a power bank is a battery too, and the app called a power bank a \"Charger\".",
                "The thing at the cable is now called Power in, whether it is a charger or a power bank (the Mac cannot tell them apart). Was: Charger.",
                "The Mac's own battery is now called Mac battery. Was: Battery.",
                "The Mac box in the power river is now called Mac uses. Was: Mac.",
                "New sign for the Mac battery: a battery with a large Mac inside, so it never looks like a power bank.",
                "Plugged in but 0 W comes, the top line now says: \"Something is plugged in, but no power comes. Is the power bank empty or off?\" Was: \"A charger is plugged in … Check the wall socket and the cable.\"",
                "Less power than the Mac uses, the top line now says: \"Less power comes in than the Mac uses. The Mac battery is emptying.\"",
                "The Power in tile: \"60 W Power in\" (was \"60 W at most\"). Its words are now Enough for the Mac, Slow, under 45 W, Too weak for the Mac, No power comes in, or Nothing plugged in (were Charger fine, Small charger, Charger too weak, Not plugged in).",
                "With nothing plugged in, the grey tile says \"Power in · Nothing plugged in\". Was: \"No charger · Not plugged in\".",
                "Click the Power in tile with 0 W: it tells you what to check for a power bank and for a charger.",
                "The notice \"Charger too weak\" is now \"Power in too weak\".",
                "Graphs and week: Power in, Mac uses, Mac battery in (+) and out (−). Was: Charger in, Mac's use, Battery in and out. In Settings the small graph choices read Power in and Into the Mac battery.",
                "Same as before: \"on battery\", and the Charger light switch (the light on Apple's MagSafe cable).",
            ]),
        ]),
        NewsEntry(version: "0.6.6", date: "11 December 2026", groups: [
            NewsGroup(title: "Fixed", items: [
                "A charger that gives no power is now really shown: after 20 seconds of 0 W the top line, the grey Charger tile with its amber ring and the notice appear. In 0.6.5 they never came, because the check looked at the battery over the last 10 minutes, and those minutes still held the time the charger did give power.",
                "Plugging in or waking the Mac still does not flash it: a few seconds of 0 W do not count.",
            ]),
        ]),
        NewsEntry(version: "0.6.5", date: "11 December 2026", groups: [
            NewsGroup(title: "Fixed", items: [
                "When a charger is plugged in but gives no power (0 W, for example the wall socket is off or the cable is loose), the app no longer says \"At the plug. All fine.\" and \"Charger fine\".",
                "The power river then runs from the battery to the Mac, as it really does, on the panel and on the big battery screen. Before, it ran from the charger with 0 W.",
                "The top line says: \"A charger is plugged in, but no power comes in. Check the wall socket and the cable.\"",
                "The Charger tile turns grey with a crossed-out plug, shows 0 W and \"No power comes in\", with an amber ring. Click it for what to check.",
                "Time left on battery shows again in this case.",
                "You get one notice about it, instead of the general \"Plugged in, but not charging\". Under 10 % the top line turns red.",
                "It only counts once the battery has really been emptying for a while, so plugging in or waking the Mac does not flash it.",
            ]),
        ]),
        NewsEntry(version: "0.6.4", date: "11 December 2026", groups: [
            NewsGroup(title: "Changed", items: [
                "With no charger plugged in, the Charger tile is no longer blue: it turns grey, gets a dotted edge and a crossed-out plug, and says \"No charger\". Before, it stayed blue with a plug, as if a charger were in.",
                "Blue in the panel now always means a charger is really plugged in.",
                "Signs in this app has a new line for the grey charger tile.",
            ]),
        ]),
        NewsEntry(version: "0.6.3", date: "11 December 2026", groups: [
            NewsGroup(title: "New", items: [
                "The small graph in the panel now shows times under the line, every 6 hours (for example 18:00, 00:00, 06:00, 12:00), so you see when the level went up or down.",
                "A faint line runs up from each time through the graph, the same as in Graphs and week.",
            ]),
        ]),
        NewsEntry(version: "0.6.2", date: "8 December 2026", groups: [
            NewsGroup(title: "New", items: [
                "The big battery screen also shows when you pull out the charger: the river then runs from the battery to the Mac, with the watts it now uses.",
                "New switch in Settings › General: Big battery when you unplug (on). Not again within 30 seconds, so a loose cable does not flash it.",
                "Esc closes the big battery screen at once. Esc is only caught while the screen shows; then it works as before in every app.",
            ]),
            NewsGroup(title: "Changed", items: [
                "The big battery screen stays 8 seconds, was 3.5, so the charger's watts have time to show after you plug in.",
                "Its last line now reads \"Closes by itself. Press Esc or click to close now.\"",
            ]),
        ]),
        NewsEntry(version: "0.6.1", date: "8 December 2026", groups: [
            NewsGroup(title: "Fixed", items: [
                "The big battery screen now comes the moment you plug in the charger. Before, it waited for the app's next look at the battery, which came every 15 seconds, so it could take up to 15 seconds.",
                "The same goes for the menu bar mark and the panel: they change as soon as the charger goes in or out.",
            ]),
        ]),
        NewsEntry(version: "0.6", date: "8 December 2026", groups: [
            NewsGroup(title: "New", items: [
                "The big battery screen now shows the power river under your level: charger, Mac and battery with their watts, and the sparks of current running along the streams, the same as on top of the panel.",
                "The river is live while the screen shows: the app reads the battery every 2 seconds instead of every 15, so the watts settle right after you plug in.",
                "The big battery screen also shows once when the level drops under 20 % on battery. It shows again only after the level has been back at 20 % or more.",
                "New switch in Settings › General: Big battery under 20 % (on).",
            ]),
            NewsGroup(title: "Changed", items: [
                "No sparks with Reduce motion switched on in the Mac's settings; the river then stands still.",
            ]),
        ]),
        NewsEntry(version: "0.5.4", date: "8 December 2026", groups: [
            NewsGroup(title: "New", items: [
                "How it works starts with a line, \"Course: learn it with a practice screen\", that opens this app's course in the browser: a practice screen where you try every part without touching your own battery.",
            ]),
        ]),
        NewsEntry(version: "0.5.3", date: "8 December 2026", groups: [
            NewsGroup(title: "Changed", items: [
                "The battery in the menu bar is taller: 12 points high, was 8.8. It grows mostly upward (2.4 points up, 0.8 down), so it looks less flat. It stays 22 points wide.",
                "The bolt and the plug inside it are a fifth larger to match, and the small red figure under 20 % sits in the middle of the taller battery.",
            ]),
        ]),
        NewsEntry(version: "0.5.2", date: "8 December 2026", groups: [
            NewsGroup(title: "Changed", items: [
                "Under 20 % the red figure in the menu bar now stands to the right of the battery, and smaller: 9.5 points, was 12 points on the left.",
            ]),
        ]),
        NewsEntry(version: "0.5.1", date: "8 December 2026", groups: [
            NewsGroup(title: "Changed", items: [
                "The Mac and Battery boxes in the power river are now a washed-out blue, the charger's own blue made paler, and so are the streams into them. Before: Mac purple, Battery green. The Charger box stays full blue.",
                "Your level now sits in its own panel, coloured by how full the battery is: green above 40 %, yellow from 20 to 40 %, red under 20 % \u{2014} the same rule as the menu bar mark. The battery figure inside takes the same colour. Before: no panel, the figure green, amber only at 20 % or lower off the charger.",
                "The Hold at panel (80 \u{00B7} 85 \u{00B7} 90 \u{00B7} 95 \u{00B7} Off, Fill up once, Full by\u{2026}) is now grey instead of coral, and so is everything about your level elsewhere: the truth run row, the Settings cards and the dashed line in the level graph.",
            ]),
        ]),
        NewsEntry(version: "0.5", date: "8 December 2026", groups: [
            NewsGroup(title: "New", items: [
                "The big battery screen now also shows each time you plug in the charger, so you see your level at a glance. At most once in 30 seconds, so a loose cable does not flash it again and again.",
                "Under the big figure: today's lowest and highest level since midnight, for example Today 21 to 80 %.",
                "A new switch in Settings › General: Big battery when you plug in, on at first.",
            ]),
        ]),
        NewsEntry(version: "0.4", date: "8 December 2026", groups: [
            NewsGroup(title: "New", items: [
                "Under 20 % your level stands as a red figure next to the battery in the menu bar, for example 14%. From 20 % up it is gone again, so the bar stays calm.",
                "A start screen: when the app starts (also at login), a very large battery shows your level in the middle of the screen for 3.5 seconds, with the figure, its colour, the bolt or plug, and the coach line. It does not take the keyboard; click it to close it sooner.",
                "A new switch in Settings › General: Start screen, on at first.",
            ]),
        ]),
        NewsEntry(version: "0.3", date: "8 December 2026", groups: [
            NewsGroup(title: "Changed", items: [
                "The battery in the menu bar is a fifth smaller: 22 \u{00D7} 15 points, was 27 \u{00D7} 18.",
                "Its filling now tells the level by colour: green above 40 %, yellow from 20 to 40 %, red under 20 %. Before, it was plain most of the time, green only while the Mac held your level and amber when low or hot.",
                "The outline and the sign inside stay black by day and white by night, so the colour is only about the level.",
                "While the battery really charges, the bolt glows slowly on and off, one breath in about 2.4 seconds. With Reduce motion on, it stays still.",
                "A hot battery no longer colours the menu bar mark; it still shows a red ring on the Temperature tile and sends the Battery hot notice.",
            ]),
        ]),
        NewsEntry(version: "0.2.1", date: "8 December 2026", groups: [
            NewsGroup(title: "Changed", items: [
                "The battery around your level is smaller: the figure is 20 points instead of 26, with a thinner outline.",
                "Health now shows the Mac's own figure, the same as System Settings › Battery (for example 83 % instead of 79 %), so you never see two different numbers for the same thing. It is asked once an hour.",
                "A tile that needs your eye keeps its own colour and gets an amber ring and a warning sign: health under 80 %, cells apart, or the charger too weak. A hot battery gets a red ring.",
                "Your level turns amber at 20 % or lower off the charger, the same rule as the mark in the menu bar.",
            ]),
            NewsGroup(title: "Fixed", items: [
                "The bolt no longer lies: on a charger that is too weak the Mac says \u{201C}charging\u{201D} while the battery empties. Now the bolt only shows when watts really go into the battery, next to your level and in the menu bar mark; otherwise the mark shows the plug.",
            ]),
        ]),
        NewsEntry(version: "0.2", date: "8 December 2026", groups: [
            NewsGroup(title: "New", items: [
                "Truth run: one full round, now and then, so the battery's own count of what it holds stays honest.",
                "It has four steps: charge to 100 %, stay plugged in for an hour, use the Mac on battery down to 10 %, charge to 100 % again; then your level counts again.",
                "While it runs, the panel shows four small bars, the step you are on, and a Stop button.",
                "The coach line says in plain words what to do now, for example unplug now, or plug in now.",
                "A new notice, Truth run needs you, tells you when to unplug (step 3), when to plug in again (step 4), and when it is done.",
                "It is due 14 days after you first use the app, then every 90 days; the coach line and a Start button in the panel remind you.",
                "Settings has a new card, Truth run: what it is, the last one with your health before and after, and Start now or Stop.",
                "Charger light: the light on the MagSafe cable is amber while the Mac fills the battery, and green once your level is reached.",
                "A hot battery shows the light amber, so you notice it at the plug.",
                "A new switch, Charger light tells your level, is on at first.",
                "The panel moves: small sparks of current run along the power river, faster with more watts, and the plug wiggles now and then. Only while the panel is open, and not when Reduce motion is on.",
                "Your level now sits inside a battery that fills as high as the level, with a bolt while charging.",
                "Click to read what it means: today's range, health, temperature, cells, charger and the hungriest app each open a small box with what it means and what to do. A small i shows where.",
                "Temperature says more: Warm, still fine, or Hot, give it air.",
                "The cells tile draws one bar per cell, as high as its volts.",
                "The hungriest app box lists the three hungriest apps right now, with a button that opens Activity Monitor.",
            ]),
            NewsGroup(title: "Changed", items: [
                "Time left now sits above today's range, next to your level.",
                "The Settings card Low Power Mode by itself is now called With the small helper; it holds the Low Power Mode switch, the charger light switch and the helper.",
                "The small helper has a new version (2) that can also set the charger light; it still cannot do anything else.",
                "Notices now come in seven kinds, each with its own switch.",
                "How it works has three new parts, Truth run, Charger light and Click to read what it means, and seven new signs in Signs in this app.",
                "Full by is unchanged.",
            ]),
            NewsGroup(title: "Good to know", items: [
                "For the charger light you update the helper once: press Update helper\u{2026} (or Allow\u{2026}) in Settings and type your Mac password. Everything else works without it.",
                "Unplugged, with the switch off, or when you quit the app, the Mac decides the light again.",
                "If the light cannot be set, the app tries again after five minutes.",
                "A truth run not finished after 7 days is given up, a notice says so, and your level counts again.",
                "A truth run only rests its hour once the Mac is plugged in at 100 %, so the hour is never skipped.",
                "If you quit the app during a truth run, the Mac goes back to your level; the run carries on when you open the app again.",
                "While the battery is 35° or warmer, filling in a truth run waits until it is under 33°.",
            ]),
        ]),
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
