# AMS Battery Manager 0.2 (build 2) — written specification

Status: first version, 8 December 2026. Every figure below is taken from the code (file names are given where it helps a later reader check). All example values are invented. The in-app guide ("How it works") is deliberately short; this document is the place for every detail.

Contents: 1 Purpose · 2 The menu bar mark · 3 The panel · 4 The power river · 5 Time left · 6 Your level · 7 How the level is held · 8 Health, forecast, cells, temperature · 9 Charger check · 10 Hungriest app · 11 Other batteries · 12 Graphs and week window · 13 Readings kept · 14 Notices · 15 Low Power Mode by itself · 16 The helper · 17 Open at login and the keeper · 18 Settings · 19 Colours and signs · 20 Check flags · 21 Tests · 22 Known limits and what is not proven

---

## 1. Purpose

AMS Battery Manager is a small Mac menu bar app (no Dock icon, no main window) that shows everything the MacBook says about its battery, live, and helps keep the battery healthy. It does five jobs:

1. Shows the battery: one mark in the menu bar and a panel under it (power river, level, time left, health, temperature, cells, charger, hungriest app, other batteries, a small graph).
2. Holds the level you choose (80, 85, 90 or 95 %) by setting the Mac's own charge limit, so the Mac keeps holding it while asleep or while the app is closed.
3. Fills the battery to 100 % only when you ask: once ("Fill up once") or so that it is full by a time ("Full by", once or as a week plan), with a heat guard.
4. Keeps readings and shows them as graphs, a week in figures and a health history with a forecast.
5. Sends notices and (with a small helper) switches Low Power Mode by itself.

It runs on macOS 15 or later (deployment target in `project.yml`). Holding a level needs a Mac whose own charge limit answers (see section 7). Version 0.2, build 2. Bundle id `com.schabbauer.AMSBatteryManager`. The app is signed with an Apple Development certificate, not sandboxed, hardened runtime off.

Code layout: `Core/` (Swift package `BatteryCore`: every rule, with tests) · `App/Sources/` (screens and the parts that touch the Mac) · `App/Resources/Guide/` (the pictures of "How it works") · `Shared/HelperProtocol.swift` (what app and helper agree on) · `Helper/main.swift` (the helper) · `Tools/install.sh` (puts a Release build into `~/Applications`) · `Tools/make-guide-pictures.py` (makes the guide pictures, section 18). The helper's start order is not a file in the app or the repository; the app writes it from fixed text (section 16).

---

## 2. The menu bar mark

A small battery drawn by the app (picture 22 × 18 points since 0.5.3, body 12 pt tall, grown 2.4 pt up and 0.8 pt down from 0.3's 22 × 15 with an 8.8 pt body; before 0.3 27 × 18 — drawn on the old grid, scaled to 0.8; signs 20 % larger since 0.5.3): an outline with rounded corners, a small nub on the right, a filling inside, and an optional sign in the middle.

**Filling.** The level in per cent, drawn in steps of five points (the level is rounded to the nearest 5 before drawing; a redraw happens only when the step, sign or tint changes, because every redraw of a menu bar item costs the Mac a little). A very low level still shows a sliver (minimum width 2.2 points).

**Sign** (cut out of the filling so it reads on full and on empty):

| Sign | When |
|---|---|
| Bolt | really filling (`Reading.filling`: charging and at least 0.5 W in). Since 0.3 the bolt breathes: its shade goes from 100 % to 25 % and back once every 2.4 s (cosine), in 8 steps, so a new picture only about 16 times per breath (`pulseTimer` 0.12 s, tolerance 0.04, stopped when the bolt goes; never with Reduce motion, checked at each redraw) |
| Plug | plugged in but not charging |
| none | not plugged in |

**Tint** (0.3, his ask; `Mark.tint(level:)`): the filling's colour tells the level, plugged in or not, hot or not.

1. **Green**: level above 40 % (`Mark.greenAbove`).
2. **Yellow**: 20 to 40 %.
3. **Red**: under 20 % (`Mark.redUnder`).

Outline (1.4 on the old grid) and nub in plain ink at 60 % (black by day, white by night); the sign (bolt, plug) in plain ink, so the colour is only about the level. Colours: green day (0.07, 0.52, 0.27) / night (0.35, 0.85, 0.52); yellow day (0.78, 0.60, 0.0) / night (1.0, 0.85, 0.20); red day (0.84, 0.12, 0.12) / night (1.0, 0.38, 0.35).

Before 0.3: plain most of the time, green while the Mac held your level, amber when low (≤ 20 % unplugged) or hot (≥ 35°). Hot no longer colours the mark (the Temperature tile's red ring and the Battery hot notice remain).

**Figure** (0.4, his ask; `Mark.number(level:)`): under 20 % the level stands right of the battery as "14%" (0.5.2: system font 9.5, semibold, monospaced digits, the mark's red, 2 points gap; until 0.5.1 left of it at 12 pt); the image grows by the figure's width. From 20 % up there is no figure. While a figure shows, every percent redraws the mark (otherwise only steps of 5).

**Start screen** (0.4, `SplashView`, `SplashController`): 0.8 s after a live start (not for checks), if Settings › General › Start screen is on (`splashAtStart`, default on) and a reading exists. A borderless, non-activating floating panel in the middle of the main screen (8 % above centre), 460 pt wide, material background, corner 22: app name + version, a 340 × 150 battery (outline 7, filling in the mark's colour, bolt or plug in the middle; the bolt breathes 1.2 s each way unless Reduce motion), the level at 64 pt bold rounded in the same colour, the coach line, "Closes by itself. Click to close now." Fades in 0.25 s, out 0.4 s after 3.5 s or on a click. Does not take the keyboard; the first click counts (`acceptsFirstMouse`). Not again within 10 minutes (`splashLastShown`), so a restart by the keeper does not show it each time; if no reading yet, one more try after 2 s. Diary line "Start screen shown". Guide picture `guide-splash` from the `splash-charging` sample.

**0.5:** also on plugging in (`SplashRule.showOnPlug`: unplugged before, plugged now — not on the first reading — and more than 30 s since the last plug-in screen; switch Settings › General › Big battery when you plug in, `splashOnPlug`, default on; the 10-minute start gap does not apply). Under the figure a green line "Today 21 to 80 %" (`Reading.lowToday` / `highToday`, since midnight), hidden when unknown. Diary line says why (start / plugged in). Test `CoachTests.testSplashOnPlug`.

**0.6:** the power river (`RiverView`, the panel's own) under the today line, moving unless Reduce motion (`splashRiver`). The splash is a `LiveSplash` that observes `AppModel`, so figures update; while it shows, `AppModel.splashOpen` makes the clock read every 2 s (as with the panel open). Also shown when the level drops under 20 % on battery (`SplashRule.showOnLow`: previous level ≥ 20, now < 20, unplugged, not on the first reading; switch Settings › General › Big battery under 20 %, `splashOnLow`, default on; re-arms only when the level is back at 20 % or more, and not within 10 minutes of the last one (`lowGap`, against a 20/19 wobble). Live today low/high are kept around the level). Diary line "under 20 %". Test `CoachTests.testSplashOnLow`.

**0.6.1:** `AppModel.watchPowerSource` adds an `IOPSNotificationCreateRunLoopSource` on the main run loop; each power-source change calls `tick()` at once (at most one per 0.5 s), so plug-in/unplug is seen within a moment instead of at the next 15 s tick.

**0.6.2:** shown for `SplashRule.showFor` = 8 s (was 3.5). Also on unplugging (`SplashRule.showOnUnplug`: plugged before, unplugged now, not the first reading, > 30 s since the last unplug screen; switch Settings › General › Big battery when you unplug, `splashOnUnplug`, default on; checked before the plug-in rule in `plugChanged`). Esc closes it: while it shows, a Carbon hot key on Escape (no modifiers, `RegisterEventHotKey`, signature "AMSB") is registered and removed again in `close()` — no Accessibility permission needed; Esc in other apps is swallowed only while the screen shows. Last line "Closes by itself. Press Esc or click to close now." Test `CoachTests.testSplashOnUnplug`.

**Hover text** (tooltip, also the accessibility label "Battery …"): parts joined with " · ":
- the level, "58 %";
- then one of: "holding at 80 %" (when the Mac is holding) · "charging +52 W" · "at the plug" · "on battery −17 W";
- then, if there is a time-left answer, its words: "full in 0:41", "at 80 % in 0:41" or "2:10 left".

Example: `58 % · charging +52 W · full in 0:41`. The words follow every reading but are written to the mark at most every 5 seconds.

**Left click**: opens or closes the panel (a transient popover under the mark; a click anywhere else closes it). The panel opens without taking the keyboard from the app you work in; when it closes the keyboard goes back to that app unless one of this app's own windows is open.

**Right click or control-click**: a short menu, in this order:

1. "Hold my level (80 %)" — the number is your chosen level; a tick means Hold is on; clicking switches Hold on or off.
2. "Fill up once" — a tick means a fill-up is running; clicking starts it or ends it.
3. — line —
4. "Graphs…" — opens the graph window.
5. "Settings…" — opens Settings.
6. — line —
7. "Quit AMS Battery Manager".

If the panel is open, a right click closes it first.

**Keeping the mark in sight.** The item has the autosave name `batteryManager`. On the very first start its saved place is set to 280 (an ordering number from the right edge; Apple's own battery mark sits near 283), so it does not land behind the notch. Every 5 seconds the app checks whether the mark is visible; if it has been out of sight for 10 seconds and its saved place is beyond 1000 (far left, behind the notch or in a menu bar organiser's hidden part), the item is removed, its place reset to 280 and the item made again (a diary line records it).

---

## 3. The panel

Width 316 points; grows and shrinks with its content. From top to bottom (when the Mac has a battery to read; otherwise only the header, the coach line "This Mac has no battery to read." and the footer are shown):

1. **Header**: the app tile, "AMS Battery Manager", the version number (0.2).
2. **Coach line**: one line of advice with a symbol (tick-seal = fine, green; lightbulb = note, amber; triangle = harmful, red). Rules in section 3.1.
3. **Power river**: section 4.
4. **Level panel** (0.5.1): a card (padding 6, corner 10) whose pale background follows how full the battery is — green above 40 %, yellow 20–40 %, red under 20 % (`Part.forLevel`, the menu bar mark's rule); inside, the level battery in the same colour, the time-left words next to it (empty when there is no answer), and on the right "Today 41 to 80 %" — the lowest and highest level today as the battery itself remembers them (`DailyMinSoc`, `DailyMaxSoc`); hidden when the Mac does not report them.
5. **Your level card** (grey, 0.5.1; coral before): section 6.
   - If the Mac has a charge limit: a lock badge, "Hold at", the buttons 80 · 85 · 90 · 95 · Off (the chosen one is filled grey; none is chosen when Hold is Off; there is no 100 button, "Off" means 100). Under it two buttons side by side: "Fill up once" (becomes "Stop filling" and filled while a fill-up runs) and "Full by…" (becomes "Full by 07:00", "Full by tomorrow 07:00" or "Full by Thu 07:00" while a full-by moment counts, whether one-off or from the week plan). Both are greyed (45 % opacity, disabled) while Hold is Off. Pressing "Full by…" opens a small editor: "−" and "+" move the time in steps of 15 minutes (wrapping at midnight), starting at 07:00 or at the current full-by time; buttons Cancel, "Remove" (only when a full-by moment exists and it is a one-off time) or "Skip this one" (only when the moment that counts comes from the week plan) and Save (filled). If the Mac refused a level, one amber line under the buttons says why (`limitTrouble`).
   - If it has none: a crossed lock and "This Mac has no charge limit to hold a level (it needs macOS 26.4 or later)."
6. **Four tiles** (two by two; hover text on each):
   - **Health** (pink): "92 %", label "Health", detail "312 of 1,000 rounds". Source: section 8. Hover: the health sentence plus the forecast sentence.
   - **Temperature** (copper): "29°" (or "–" without a reading), label "Temperature", detail "Fine", "Warm" or "Hot" ("No word" without a reading).
   - **Cells** (olive): the verdict word ("Even", "A little apart", "Cell 2 behind", "No word"), label "3 cells", detail the voltages "4.11 · 4.11 · 4.10 V" ("no word" if the Mac gives none).
   - **Charger** (blue): the charger's watts "96 W" with the label "at most" (**0.6.4:** with no charger the tile is "off": grey fill primary 8 %, secondary-colour words and i, a dotted edge (1.5 pt, dash 3/4, secondary 70 %), the plug crossed out by a drawn line, value "No charger", no label — was blue with "–" and "Charger"). **0.6.5 no power:** `Reading.noPower` = plugged AND `chargerGives` (SystemPowerIn) known and < 1 W; `powered` = plugged and not noPower. Then `ChargerCheck.verdict` = `.noPower` ("No power comes in"), checked before too weak; coach line (amber) "A charger is plugged in, but no power comes in. Check the wall socket and the cable."; `Flow` and `RiverView` use `powered` (river battery → Mac); `TimeLeft.answer` uses `powered` (time left on battery); the tile is "off" with value "0 W", label "Charger" and an amber ring; its explanation says what to check. Also needs battery < −1 W (so holding with a tiny load never counts) and, for the verdict (fixed in 0.6.6), 0 W lasting `ChargerCheck.noPowerAfter` = 20 s in a row (`AppModel.noPowerSince`; the first reading of a run counts at once) — 0.6.5 used the 10-min battery average, which still held minutes of real charging, so it never fired. Under 10 % the line is red. Notice once (shares `weakTold`): same words as the line; the "stopped charging" notice is skipped for it. Steering, splash triggers and the menu bar mark still go by `plugged`. Picture state `noPower`. Test `CoachTests.testChargerGivesNoPower`., detail the charger verdict ("Charger fine", "Small charger", "Charger too weak", "Not plugged in"). The charger's name ("USB-C charger") is only in the tile's hover text.
7. **Rows**: "Hungriest app" with the app's name or "Nothing stands out" (purple, flame); "Low Power Mode — On" (only while Low Power Mode is on; green, leaf symbol); one row per other battery (indigo; the value turns amber at 15 % or lower).
8. **Small graph**: one figure over the last day; which one is picked in Settings (default Level). Title "<name>, last day" and the scale words ("0 % to 100 %"); until readings exist it says "The line grows as the readings come in, one a minute." **0.6.3:** under the line a row of times every 6 hours on the local clock (`Marks.moments(span: .day)`, `TimeMarks`, identifier `smallGraphTimes`), and a faint vertical line (primary 12 %, 0.5 pt) at each of those times through the graph, the same marks as the Day span in the graph window.
9. **Footer**: two buttons side by side: "Graphs and week" (slate, filled) and "Settings" (slate, pale).

While the panel is open the app reads every 2 seconds (the river is live); closed, every 15 seconds. Opening the panel reads at once and looks at the apps at once.

### 3.1 The coach line

`Coach.line` — the first rule that applies wins. Wording is exact; "(36°)" stands for the real figure.

1. Battery hot (35° or more):
   - a heat pause is running: red "Hot (36°). Filling up waits until the battery has cooled.";
   - else if charging: red "Hot (36°) while charging. Give the Mac air, or unplug for a while.";
   - else red "The battery is hot (36°). Give the Mac some air."
2. Not plugged in, level 10 % or lower: red "Nearly empty. Plug in now."
3. Not plugged in, level 20 % or lower: amber "Getting low. Plug in when you can."
4. Power in too weak: amber "Less power comes in than the Mac uses. The Mac battery is emptying." (0.7; was "This charger gives less than the Mac uses. The battery is emptying.")
5. By phase (section 6):
   - heat pause: amber "Filling up waits until the battery has cooled (34°)."
   - fill up once: green "Filling up to 100 % once. Your level counts again once you unplug." — or, when the Mac says full or level is 100: "Full. Your level counts again once you unplug."
   - full by, filling: green "Filling up, to be full by 07:00."
   - full by, waiting: green "Holding at 80 % until 05:50, then filling up for 07:00." (start time, then deadline).
6. Plugged in:
   - the Mac is holding: green "Holding at 80 %. All fine."
   - if Hold is Off or the limit is 100: level 95 % or more gives amber "Full and at the plug. Holding a level is kinder to the battery."; otherwise, if this Mac has no charge limit, green "Charging to 100 %. This Mac has no charge limit to hold a level."
   - warm (30° to under 35°) and charging: amber "A little warm (31°) while charging. Fine, but cooler is kinder."
   - charging: green "Charging: full in 0:41." (or "Charging." with no time).
   - otherwise green "At the plug. All fine."
7. Not plugged in: warm gives amber "A little warm (31°). Fine, but cooler is kinder."; otherwise green "On battery, about 2:10 left." (or "On battery.").

Before the first reading the line says "Reading the battery…".

---


### 3.1 Panel additions in 0.2

- **Moving river.** While the panel is open (`panelOpen`) and Reduce motion is off, each stream carries short white dashes (dash 3, gap 11, width 45 % of the stream, at least 1.2 pt) moving left to right at 18 + 0.9 × watts points per second (watts capped at 100), drawn at most 30 times a second. The plug symbol in the Charger box wiggles (every 2 s) while the charger gives 0.5 W or more. Closed panel: everything stands still.
- **Level battery.** The level figure (26 pt bold rounded, green) sits inside a battery outline (green, 2.5 pt) with a nub; a pale green fill inside is as wide as the level; a bolt follows the figure while charging. Time left and "Today low to high %" stand on two lines to its right.
- **Click to explain.** "Today … %", the four tiles and the Hungriest app row are buttons with a small `info.circle` (filled while open). A click opens one box (one at a time) in that part's colour: under the level row (today), under the tiles, or under the rows (apps); title, one-sentence lines, "Close"; the same click again closes it. Today = lowest/highest since midnight, kind range 20 %–your level. Health = what % and rounds mean, health words and forecast, what helps. Temperature by level (fine < 30°; warm 30–35°: normal, hard surface, out of the sun; hot ≥ 35°: give it air, close a heavy app, a fill pauses). Cells = count, even, what to do if one stays behind. Charger by verdict (too weak: the Mac's own or a stronger charger, straight into the Mac, close a heavy app; small; fine; not plugged in). Apps = what it is, looked at every 20 s while open, the Mac's energy figure, the three hungriest apps (`Hungriest.top`: summed by app, at least 2, most first) and "Open Activity Monitor".
- **Temperature tile** detail: "Fine", "Warm, still fine", "Hot, give it air".
- **Cells tile**: one outlined white bar per cell instead of the symbol, filled to (volts − 3.0) / 1.35 (at least 8 %).

### 3.2 Changes in 0.2.1

- **Level battery** smaller: figure 20 pt (was 26), outline 2 pt, corner 6, nub 3.5 × 10. Amber (note) when the level is at or under 20 % and not plugged in; otherwise green. (Since 0.3 the menu bar mark has its own level colours.)
- **Honest bolt.** `Reading.filling` = the Mac says charging AND at least 0.5 W goes into the battery. The bolt next to the level and the bolt in the menu bar mark use it; plugged in but not filling shows the plug in the mark. (A weak charger lets the Mac say "charging" while the battery empties.)
- **Health = the Mac's own figure.** Once an hour `system_profiler SPPowerDataType -json` › `sppower_battery_health_maximum_capacity` ("83 %") is read in the background (`MacHealth.parse`) and put into `Reading.macHealth`; `Health.percent` uses it first, else full ÷ when new. Health days store it as `mac` (older days have none). So the panel matches System Settings › Battery.
- **Rings.** A tile keeps its own colour; when it needs your eye it gets a 3 pt amber ring and a warning sign before its detail line (health under 80 %, cells apart or one behind, charger too weak); a hot battery gets a red ring.
- **Check flag** `--panel-now <folder>` draws the panel from the real battery, day and night (after 6 s, so the Mac's health figure is in).

## 4. The power river

Three figures, in watts, worked out from one reading (`Flow`):

- `toBattery` = the battery's watts, signed: plus into the battery, minus out of it. It is the battery's current in amps (`Amperage`, or `InstantAmperage` if missing) × the battery's volts. The Mac writes "out of the battery" as a huge positive number; the app turns it back into a minus.
- `chargerGives` = the Mac's own figure for power in (`PowerTelemetryData.SystemPowerIn`, thousandths of a watt, never below 0), if the Mac gives it.
- `macUses` = the Mac's own system load (`PowerTelemetryData.SystemLoad`), if the Mac gives it.

The rule:

- **Plugged in**: Mac = `macUses`, or, if the Mac does not say, max(0, `chargerGives` − battery). Charger = `chargerGives`, or, if the Mac does not say, max(0, Mac + battery).
- **Not plugged in**: Charger = 0. Mac = `macUses`, or, if not said, max(0, −battery).
- The battery "rests" when it is under 1 W either way.

Drawing (0.7 words in section 4.1: Charger box = Power in, Mac = Mac uses, Battery = Mac battery): plugged in, a Charger box (blue) on the left, two streams, and on the right a Mac box above a Battery box, both pale blue (`Part.chargerSoft`, 0.5.1; purple and green before), and the streams pale blue too. The Battery box says "resting" when it rests, otherwise "+52 W" or "−18 W"; its symbol shows a bolt only when more than 1 W goes in. Not plugged in: a Battery box (shows "−17 W") on the left, one stream, a Mac box on the right. Stream width = watts ÷ 8, at least 2.5 and at most 12 points, and none under 0.5 W. Only a flow into the battery is drawn as a stream to the Battery box (a battery that is emptying while plugged in shows its minus figure but no stream).

Each reading kept for the graphs stores these worked-out figures (rounded to 0.1 W).

### 4.1 The 0.7 words

Why: "Battery" meant the Mac's own battery, but a power bank is a battery too, and everything at the cable was called "Charger". The Mac cannot tell a charger from a power bank, so the words say what is meant. Words only; no rule changes. Old notes in this spec keep the words of their version.

| Before | 0.7 |
|---|---|
| Charger (the thing at the cable: river box, tile label, graph legend, graph read-out) | Power in (a charger or a power bank) |
| Battery (the Mac's own; river box, legend, read-out) | Mac battery; the river box has a new sign (`MacBatterySign`): a drawn battery body (1.6 × 1.05 of 20 pt, stroke 2 pt, corner 5.6) with a tip, and a large laptop symbol (13 pt bold) inside — his ask "make the Mac icon much larger" |
| River box "Mac" | Mac uses |
| "Charger fine" | "Enough for the Mac" |
| "Small charger" | "Slow, under 45 W" |
| "Charger too weak" | "Too weak for the Mac" |
| "No power comes in" | unchanged |
| "Not plugged in" | "Nothing plugged in" |
| Tile with nothing plugged in: value "No charger" | value "Power in", no label, detail "Nothing plugged in" |
| Tile plugged in: "96 W" label "at most" | "96 W" label "Power in" |
| Tile with 0 W: label "Charger" | label "Power in" |
| Top line, plugged in but 0 W: "A charger is plugged in, but no power comes in. Check the wall socket and the cable." | "Something is plugged in, but no power comes. Is the power bank empty or off?" |
| Top line, too weak: "This charger gives less than the Mac uses. The battery is emptying." | "Less power comes in than the Mac uses. The Mac battery is emptying." |
| Notice title "Charger too weak" | "Power in too weak", words as the two lines above |
| Graph kind "From the charger" | "Power in" |
| Graph kind "Into the battery" | "Into the Mac battery" |
| Graph kind "The Mac uses" | unchanged |
| Graph legend: Charger in, Mac's use, Battery in (+) and out (−) | Power in, Mac uses, Mac battery in (+) and out (−) |

Unchanged on purpose: general phrases such as "on battery"; the MagSafe setting "Charger light" (it is the light on Apple's cable). Signs in this app: "Blue" = "Power in: a charger or power bank"; "Pale blue" = where the power in goes (the Mac and the Mac battery); new line "Battery with a small Mac" = "The Mac's own battery, inside the Mac — not a power bank." (`.symbol("battery.0percent", .chargerSoft)`); the grey tile lines say "Nothing plugged in" and "Something is plugged in, but no power comes from it: a power bank empty or off, or a socket off".


---

## 5. Time left

Worked out from the app's own readings of the last ten minutes instead of the Mac's guess (`TimeLeft`).

**Steady battery watts.** The average of the kept readings' battery watts, looking back from now over at most 600 seconds, stopping at the first reading of the other kind (plugged vs not plugged). It needs at least 120 seconds between the newest and oldest of them; otherwise there is no steady figure.

**Answer** (`TimeLeft.answer`; `target` is where charging stops: your hold level, or 100 when there is no limit or a fill-up runs):

*Plugged in*
- Only when the Mac says it is charging and the level is below the target; otherwise no answer (so no time is shown while holding).
- Steady figure above 1 W: minutes = `FillTime.minutes(level → target)` at the steady watts.
- Otherwise, if the Mac gives its own "time to full" (`AvgTimeToFull`; 0 and anything of 6000 minutes or more count as "no guess") and the target is 100: that.
- Otherwise, if the battery's watts right now are above 1 W: minutes at those watts.
- Otherwise no answer.

*Not plugged in*
- Watts out = −(steady figure, or the battery watts now). If above 0.5 W: minutes = (charge inside now in Ah × resting volts) ÷ watts out × 60.
- Otherwise the Mac's own "time to empty" (`AvgTimeToEmpty`, same limits), else no answer.

**Fill time** (`FillTime.minutes`): the points from the level up to 80 % count once, the points above 80 % count 2.5 times (the top charges slower). Exception (`measuredNow`): when the watts used were measured just now (the steady figure or the battery's watts right now, as in the answers above) and the level is already 80 % or more, the points above 80 % count once, because measured watts above 80 % are already the slow ones; they are not counted slow a second time. Below 80 % the part above 80 % still counts 2.5 times. The "Full by" start time (section 6.4) uses typical watts, not measured ones, so it keeps the 2.5. Minutes = (quick + slow × 2.5) ÷ 100 × watt-hours of a full battery ÷ watts × 60, rounded. Watt-hours of a full battery = (the Mac's full capacity today in mAh ÷ 1000) × resting volts; resting volts = number of cells × 3.82, or 11.46 when the Mac reports no cells.

**Words**: "full in 1:20" (target 100), "at 90 % in 0:35" (a hold level), "1:20 left". Hours:minutes, minutes with two digits.

Note: the Mac's own guess is still used as a fallback (see section 22).

---

## 6. Your level: hold, the levels, fill up once, full by, heat guard

What you ask for is kept as one record (`Steering`) in the app's settings. Defaults: Hold on, level 80, heat guard on, nothing else. Each reading (every 15 s, or 2 s with the panel open) the rule `Steering.decide` works out what the Mac's charge limit should be and which phase the app is in.

### 6.1 Hold and the levels

- Levels the app offers: 80, 85, 90, 95; "Off" means the Mac charges to 100 %. (The Mac itself lists 80, 85, 90, 95, 100.)
- Your level is stored as 80 to 95. A request is snapped to the nearest offered level (a tie goes to the higher one) and never above 95.
- Pressing a level in the panel or Settings switches Hold on and sets that level. "Hold my level" (Settings, right-click menu) switches Hold on or off.
- Hold Off: the limit wanted is 100, any fill-up is forgotten and the heat pause is cleared.

### 6.2 Phases

| Phase | Limit wanted | Meaning |
|---|---|---|
| Off | 100 | Hold is off |
| Holding | your level | the normal state |
| Fill up once | 100 | a one-time fill is running |
| Full by, waiting | your level | the fill begins at a start time |
| Full by, filling | 100 | filling to be full at the deadline |
| Heat pause | your level | a fill is called off while hot |

### 6.3 Fill up once

- Started by the button (or the right-click menu): records the time. Pressing again ends it.
- The app notes whether it has seen the charger since the fill began (at every reading while plugged in). **It ends** when (a) the plug is pulled after the charger was seen, or (b) 12 hours have passed since it began, at the latest (`fillOnceGivesUp`; this applies also when the Mac stayed plugged in all that time), or (c) you press "Stop filling", or (d) Hold is switched off. Then your level counts again.
- While it runs the limit wanted is 100, and your level counts again afterwards.
- If you press it while unplugged it waits for a charger; if none ever comes, it is given up after 12 hours.

### 6.4 Full by (once, and the week plan)

- **Once.** In the panel's editor you pick a time (15-minute steps). The moment is the next time the clock shows that time, but at least 30 minutes from now; if the time is sooner than 30 minutes ahead it is taken for tomorrow. It replaces an earlier one-off time and clears the "done" mark.
- **Week plan** (Settings › "Full by, week plan"): for each weekday (in the calendar's own order of days) a time or Off, edited with "−15 min"/"+15 min" (wrapping at midnight), Cancel, Remove (only when a time exists) and Save. The default for a new day is 07:00.
- **Which moment counts** (`deadline`): the one-off time first (while it is not over), then the next weekly moment. A moment counts from long before until 3 hours after it (`staysFull`); after that your level counts again. A one-off time that is more than 3 hours past is forgotten. The weekly search looks from yesterday to seven days ahead. Week-plan times are set by the clock (the day's hour and minute on that day's own calendar), not by counting 24-hour steps, so they are right also on the days summer time begins or ends.
- **Remove / Skip semantics.** "Remove" in the panel's editor (shown for a one-off time) deletes it. If the moment that counts comes from the week plan, the button says "Skip this one" and only skips that one occurrence (it is marked done); the plan itself stays. The plan is changed only in Settings. In the week plan's own editor the button is "Remove" (it clears that weekday).
- **The start time.** `start = deadline − (minutes to fill) − 10 minutes`. The minutes to fill are worked out each reading from the current level to 100 with the fill-time rule of section 5, at typical watts: 60 % of the charger's rating, but at least 10 W and at most 85 W; 50 W when the charger is not known (for example while unplugged). The 10 minutes are a safety margin (`margin`). Example (invented): level 80 %, a 96 W charger (57.6 W typical), full capacity 7.91 Ah, 3 cells (11.46 V): 90.6 Wh; 20 points above 80 count 2.5 times, so 50 point-equivalents → 45.3 Wh ÷ 57.6 W ≈ 47 minutes; for a deadline of 07:00 the start is 07:00 − 47 min − 10 min = 06:03. Because the level and the charger are read each time, the start time moves with them.
- **Waiting**: before the start time, and only while the fill for that moment has not begun, the limit wanted is your level, and the coach line says "Holding at 80 % until 06:03, then filling up for 07:00."
- **Filling**: from the start time until 3 hours after the moment the limit wanted is 100. **Once a fill has begun it stays begun** (`Steering.fillStartedFor` remembers the moment): the start time is worked out from the level, and a level that climbs faster than expected, or a start time that moves later, must not call the fill off again. It stays begun until the plug is pulled or the moment plus the stays-full time (3 hours) has passed.
- **When it ends**: if the plug is pulled after the charger has been seen during the fill, that full-by moment is marked done (a one-off time is deleted) and does not begin again; or 3 hours after the moment, when your level counts again. Switching Hold off forgets the begun fill.
- **Waking a sleeping Mac**: a sleeping Mac cannot begin a fill. With the helper added, the app asks it to wake the Mac at start time + 10 seconds (section 16). Without the helper, a full-by fill only begins if the Mac is awake at the start time, and otherwise begins at the first reading after it wakes.

### 6.5 Heat guard

- On by default (Settings › Your level › "Heat guard").
- While a fill-up (fill up once or full by, filling) is running, a battery of 35° or more pauses it: the limit goes back to your level and the phase becomes "Heat pause".
- The fill carries on once the battery is under 33°. Between 33° and 35° a running pause stays paused (the rule needs both thresholds).
- Without a temperature reading, or with the guard off, no pause happens.
- It can only pause a fill-up. The app cannot stop charging below your chosen level (the Mac charges until the limit; the app has no other way to stop charging).
- The coach line and the notice "Battery hot" react to heat whether or not the guard is on.

### 6.6 When the level is changed in System Settings

The app reads the Mac's limit every 6 seconds with the panel open, every 30 seconds otherwise, and asks for the wanted limit when the two differ (never more often than every 20 seconds).

The app remembers the level the Mac **confirmed** after its last set that met no trouble (`confirmed`, kept between starts in the app's preferences as `limitConfirmed`). Only against this can a change made in System Settings be told from the app's own doing: if the Mac says another level than the one it confirmed, and the app was simply holding (phase Holding or Off) and the confirmed level is the one wanted now, the app follows. The new level becomes your level (a level of 100 switches Hold off) and a diary line records it. During a fill-up or a heat pause an outside change is not adopted and is overwritten at the next ask.

A set that met trouble (the Mac did not take the level, or still says another one) is not assumed: the remembered level is cleared and the next try waits five minutes (`limitRetryAfter`). Pressing a level, Hold, Fill up once or a full-by time asks again at once.

**First start.** If the app has no saved settings and nothing confirmed yet, and the Mac's limit is already set below 100 % in System Settings, that level is taken as "your level" (and as confirmed) instead of being overwritten; a diary line says so. Otherwise Hold is on at 80 % by default and the app sets the Mac's limit to 80 % without asking.

**After the app was closed.** The remembered level is read back from the preferences, so a change made in System Settings while the app was closed is adopted at the next start (when the app is then simply holding), not overwritten.

**Quitting during a fill-up.** A fill to 100 % needs the app to end it, so quitting during "Fill up once" or "Full by, filling" puts the Mac's limit back to your level (the fill carries on when the app is opened again, because the fill is still on record). Quitting at any other time leaves the limit as it is.

### 6.7 Truth run (0.2)

One full round now and then, so the battery's own count of what it holds stays honest (`TruthRun`, `Steering.truth`). Grey, like the rest of "Your level".

**Four stages**, each with a number and a title:
1. `fill` "Charge to 100 %" — done when the reading says full or the level is 100 % or more.
2. `rest` "Stay plugged in for an hour" — done after 3600 seconds, or at once if the charger is pulled early (the next step then begins anyway).
3. `drain` "Use it on battery down to 10 %" — done when the level is 10 % or lower.
4. `refill` "Charge to 100 % again" — done when the battery is at the top **and** the Mac is plugged in. The run then ends and counts as finished.

**Charge limit.** While a run is on it comes before everything else (also before Fill up once, Full by and Hold): the decision is a limit of 100 and the phase "truth run, step N of 4". Starting a run clears a Fill up once that was on. When the run ends (finished, given up or stopped) the normal rules apply again and your level counts again. The run works even when Hold my level is off.

**Heat.** If Heat guard is on, in stages 1 and 4 a battery at 35° or more (`Heat.hotFrom`) pauses the fill (phase "heat pause", limit back to your level, at most 95); it carries on under 33° (`Heat.cooledBelow`). The stage itself does not change meanwhile. Stages 2 and 3 are never paused for heat.

**Due rule** (`TruthRun.due`): never done → due 14 days after the app first ran (`firstSeen`, set at the first reading, kept in the plan); done before → due 90 days after the last finish. It is "due" only while no run is on. When due, the coach line adds "A truth run is due: start it under Your level." (while holding), the panel's level card shows the row "A truth run is due" with a filled Start button, and Settings shows "A truth run is due." Nothing starts by itself.

**Giving up.** A run not finished 7 days after it started (`givesUp`) is dropped at the next reading: no result is kept, the diary says "Truth run given up after a week". Stop (panel or Settings) ends it at once with the diary line "Truth run stopped by hand"; no result is kept either.

**Result.** At the finish the app keeps `truthLast` = the time, the health in per cent when it started (`healthBefore`) and the health at the end. Settings shows "Last one: <day>" and "Health 90 % before, 91 % after."; the notice says the same.

**The panel.** While a run is on, the level card shows the row (arrow icon, grey): "Truth run, step N of 4", four capsules 22 × 5 points (a step done or now at full colour, the others at 25 %), the stage title, and a "Stop" button. The coach line on top says what to do: step 1 "charging to 100 %." or "plug in and charge to 100 %."; step 2 "full. Stay plugged in until <time>."; step 3 "unplug now and use the Mac on battery down to 10 %." or "… (now 54 %)."; step 4 "charging to 100 % again." or "plug in now and charge to 100 %.". The tone is "note" when the Mac is not where the step needs it (step 1 or 4 unplugged, step 3 plugged), else "fine".

**Notices.** "Truth run needs you" (section 14): at the start of step 3 ("unplug now", or "keep using the Mac on battery" when it is already unplugged), at the start of step 4, when the run is done, and when it is given up after a week. Step 1 moves on only at 100 % while plugged in, so the hour of rest is never skipped. The diary writes every step and the finish.

**Quit.** A truth run counts as a fill that needs the app to end it. On Quit (while Hold is on and the Mac's limit is not at your level) the app puts the charge limit back to your level and the diary says so; the run itself is kept and carries on when the app is opened again. If it was not finished within 7 days it is then given up.

**Check flags.** `--sample truthRun` (step 3 of 4, 3 hours in) and `--sample truthDue` (last run 120 days ago) show the two panel looks.

### 6.8 Charger light (0.2)

The light on the MagSafe cable tells your level. It uses the Mac's own controller (SMC) key `ACLC`; reading works for any app (`ChargerLight.readNow`, `Shared/SMC.swift`), writing needs the helper, version 2 (section 16).

**Codes** (a one-byte value): **0** the Mac decides, **1** off, **3** green, **4** amber. Only these four are in the helper's whitelist; the app itself sends 0, 3 and 4 (code 1 is allowed but unused).

**What the app wants** (`ChargerLight.code`), at every reading:
- not plugged in → 0;
- plugged and the battery hot (35° or more) → 4;
- plugged and your level reached → 3. "Reached" = the Mac is holding your level, or the battery is full, or plugged and not charging at your level or within the slack under the limit;
- plugged and charging → 4;
- anything else (plugged, not charging, not at your level) → 0.

**When it sends** (`keepLight`): only while the switch is on, the helper is added and is version 2 (not "an older one"), no send is under way, and the retry time has passed. It sends only when the wanted code differs from the one last sent. A new plug-in forgets the code last sent, so it is sent again (the Mac may have changed the light itself on the plug-in). If the helper answers failure, nothing is remembered and the next try is after 5 minutes (300 seconds). Each send is written to the diary ("Charger light 4: set").

**Giving it back.** Code 0 is sent, and the Mac decides again: when the switch is turned off (if the last code sent was not 0), when you unplug (the wanted code is then 0), and on Quit (the app waits up to 2 seconds for the helper's answer; sent only when the last code sent was not 0). The switch turned on again forgets the last code and sends at once. If the app is stopped without Quit (a crash), the light stays as last set until the Mac changes it on the next plug-in or the app runs again.

**Switch.** Settings › With the small helper › "Charger light tells your level", **on by default** (setting `chargerLight`). With the helper missing or old it does nothing; every other feature works.

---

## 7. How the level is held

The level is held by the Mac itself: the app sets the Mac's own charge limit, the same setting as System Settings › Battery › Charging (macOS 26.4 and later; the app does not test the macOS version, it asks the Mac whether the limit exists). The Mac keeps holding the limit while it sleeps and while the app is closed or not running; the app does not stop the Mac charging by any other means.

**This is not a public interface.** The app reaches the setting through Apple's private PowerUI framework (class `PowerUISmartChargeClient`, loaded from `/System/Library/PrivateFrameworks/PowerUI.framework`). Apple does not document it and may change or remove it in any macOS update; the app may then stop being able to read or set the level. The app is built defensively:

- It needs these five methods to exist before it uses the door at all: `isMCLSupported`, `getMCLLimitWithError:`, `setMCLLimit:error:`, `isMCLCurrentlyEnabled:`, `availableChargeLimitsWithError:`. Otherwise (or if the framework cannot be loaded) the Mac counts as having no limit; the panel and Settings then say "This Mac has no charge limit to hold a level" and the app keeps showing everything else.
- Reading: supported, then enabled? then the limit; a limit outside 50 to 100 or any error counts as unsupported. A disabled limit reads as 100.
- Setting: the wanted level is snapped to the nearest of the levels the Mac lists; it is written with `setMCLLimit:`, then `enableMCL:` (below 100) or `disableMCL:` (100); then the limit is read back (only an error the Mac names counts for the switching on or off; whether the limit really stands is judged from the read-back). If the Mac does not show the level asked for, one short amber line says so ("The Mac did not take 80 %…", "The Mac still says 95 % after asking for 80 %.").
- All calls run one at a time on a background queue, so a slow answer never freezes the menu bar.
- Only 80, 85, 90, 95 and 100 are offered. No password and no helper are needed.

---

## 8. Health, forecast, cells, temperature levels

**Health %** = what the Mac counts as a full charge today (`NominalChargeCapacity`, else `AppleRawMaxCapacity`, in mAh) ÷ what it held when new (`DesignCapacity`) × 100, rounded, never above 100.

**Rounds** = `CycleCount`, next to the number it was made for (`DesignCycleCount9C`, 1000 if missing), written "312 of 1,000 rounds".

**Verdict and words** (one plain line, shown as the Health tile's hover text):

| Health | Words |
|---|---|
| 90 % or more | "Like new." |
| 80 % to 89 % | "Good for its age." |
| 70 % to 79 % | "Getting tired: it runs shorter than it used to." |
| under 70 % | "Worn: time to think about a new battery." |

If rounds are at or above the number it was made for, " It has done more rounds than it was made for." is added. 80 % is Apple's service level.

**Health history.** Once a reading is kept, the app records today's entry: date (this Mac's own local day, "2026-12-08"), full capacity, capacity when new, rounds. The newest reading of a day replaces that day's entry. The list is kept in date order and is never trimmed.

**Forecast** (`Health.forecast`; its words appear in the Health tile's hover text and in the history card):
- Last entry under 80 %: "Already under 80 %, where Apple advises a new battery."
- Fewer than **14 days** spanned (first entry to last, counted inclusive) or fewer than **5 entries** (days the Mac was off leave none): "A forecast needs N more day(s) of readings." where N = the largest of 1, 14 − days spanned, 5 − entries.
- Otherwise a straight line is fitted through all kept days. If its fall is smaller than 1 % in ten years (slope above −1/3650 % per day), "Holding steady: no fall in the days kept."
- Otherwise the line is followed from the last entry until it reaches 80 %: under 60 days "At this pace it reaches 80 % in about N week(s)." (at least 1); 60 to 729 days "… about N months." (days ÷ 30); beyond that "… about N years." (days ÷ 365).

**Cells.** The Mac lists each cell's volts (`BatteryData.CellVoltage`, millivolts; zeros dropped). Spread = highest − lowest.
- Fewer than 2 cells: "No word".
- Spread 0.03 V or less: "Even".
- Over 0.03 V and under 0.08 V: "A little apart".
- 0.08 V or more: "Cell N behind" (N = the lowest cell's place, counting from 1).

**Temperature.** `Temperature` is in hundredths of a degree Celsius. Levels: under 30° "Fine"; 30° to under 35° "Warm"; 35° or more "Hot". (Apple: above 35° can harm a battery for good; battery makers call 30° and more warm.) Without a reading: "No word".

---

## 9. Charger check

`ChargerCheck.verdict`:
- Not plugged in: "Not plugged in".
- Plugged in, not full, and the steady battery watts (section 5) are below −2 W (the battery empties although plugged in): "Too weak for the Mac" (0.7; was "Charger too weak").
- Otherwise, power in rated under 45 W: "Slow, under 45 W" (was "Small charger").
- Otherwise "Enough for the Mac" (was "Charger fine").
- "No power comes in" and "Not plugged in" keep their words.

The charger's rating comes from `AdapterDetails.Watts` (shown on the tile as "at most"). Its name is "MagSafe charger" if the Mac's name for it contains "magsafe", "USB-C charger" if it contains "pd" or "usb", else "Charger".

---

## 10. Hungriest app

- **How often**: every 120 seconds while the panel is closed; every 20 seconds while it is open, and once at the moment it opens. Only one look runs at a time; it runs off the main thread, and `top` is stopped after 20 seconds if it hangs.
- **How it is found**: the app runs `/usr/bin/top -l 2 -s 1 -n 20 -o power -stats pid,power` (two samples one second apart, the 20 programs using the most energy, by the Mac's own "power" figure). Only the last block of top's output counts (the first is always zero). Each program's path is read from the Mac (`proc_pidpath`).
- **Name**: the first part of the path ending in ".app", without ".app"; otherwise the program's own name, with a few plain names ("mds", "mdworker" → "Spotlight"; "backupd" → "Time Machine"; "photoanalysisd", "photolibraryd", "mediaanalysisd" → "Photos"; "bird", "fileproviderd" → "iCloud Drive"; "cloudd" → "iCloud"; "softwareupdated" → "Software Update"; "corespotlightd" → "Spotlight"; "suggestd" → "Siri suggestions").
- **Pick**: energy figures are summed per name; `kernel_task`, `AMS Battery Manager`, `top`, `launchd` and `WindowServer` are left out; the largest sum wins if it is 15 or more; otherwise "Nothing stands out".

---

## 11. Other batteries

- **How often**: at the first reading, then every 300 seconds, with `/usr/sbin/system_profiler SPBluetoothDataType -json`. Like the hungriest-app look, the tool is stopped after 20 seconds if it hangs, so a look never stays "in progress" for good.
- **Which**: Bluetooth devices connected now that report a level (a level remembered from a device that is away is no news and is not listed). Headphones may report main, left, right and case; the lowest counts. A level of 0 is ignored for left, right and case. Kind from the device's minor type: headphones/headset, keyboard, mouse, trackpad, other.
- **Words**: "71 %"; when the parts differ, "L 82 · R 80 · Case 64".
- **Panel**: one indigo row each, sorted by name, with the kind's symbol; the value turns amber at 15 % or lower.

---

## 12. Graphs and week window

Opened by "Graphs and week" or the right-click menu "Graphs…". Window "Graphs and week", 560 points wide, closed by Done (slate) or Escape. It is rebuilt fresh each time it opens and follows the live data.

**Span.** Three slate buttons: "1 hour", "1 day" (default), "1 week" (the chosen one filled). They set the time the three graphs cover, ending now.

**Three graphs on one time axis**, each with a scale at the left, a grid at the time marks and a legend:
- **Level** (green): 0 to 100 %. While the Mac's limit is set below 100, a dashed grey line marks it, legend "Your level 80 %". It is the level you set (`steering.level`), not the Mac's current limit, so it stays also during a fill-up (when the Mac's own limit is 100); it is missing only while Hold is off or this Mac has no limit.
- **Power** (blue): three lines — Power in (blue), Mac uses (purple), Mac battery in (+) and out (−) (green) (0.7 legend; was Charger in, Mac's use, Battery in (+) and out (−)) — and a grey zero line. Scale: bottom = the lowest value × 1.1 but never above 0; top = the highest value × 1.1 but never under 20 W.
- **Temperature** (copper): scale from min(15°, lowest − 2) to max(40°, highest + 2), with dashed amber line at 30° ("Warm from 30°") and dashed red line at 35° ("Hot from 35°").

**Time marks** under the last graph: for 1 hour every 15 minutes; for 1 day every 6 hours (on the local clock, "06:00"); for 1 week every day at midnight with its weekday name ("Mon").

**Pieces and thinning.** Readings further than 7 minutes apart count as a gap (the Mac slept or was off): the line is cut there. A graph draws at most about 300 points (the panel's small graph about 150); more readings are thinned by taking every n-th.

**Point at.** Moving the pointer over any graph shows a vertical line in all three, a dot on each line, and a read-out row above: the day and time ("Thu 14:30", or just the time today, "tomorrow …" ahead), Level, Power in, Mac uses, Mac battery and Temp. (0.7 words; before: Charger, Mac, Battery) The nearest reading within reach is used; reach = 10 minutes, or 1/150 of the span when larger (a week: about 67 minutes). When there is none: "No reading at that moment: the Mac was asleep." Before pointing: "Move the pointer over a graph to read that moment."

**This week in figures** (the last 7 days; eight tiles). Each reading stands for the time until the next; a gap of 7 minutes or more counts for nothing, so the figures only cover time the app had readings:
- "Mac awake": hours with readings.
- "On the battery": hours not plugged in.
- "Above 80 %": hours with a level above 80.
- "Warm (30°+)": hours from 30° to under 35°.
- "Hot (35°+)": hours at 35° or more.
- "Lowest level" / "Highest level": the lowest and highest level seen (both green).
- "Used, 2.3 batteries": watt-hours taken out of the battery (sum of minus watts × hours), and how many full batteries that is (against the Mac's current full capacity). Shown as "Taken from the battery" with no batteries figure when the capacity is not known.

Hours are written "3.4 h" below 10, "12 h" from 10, and "0 h" for under 3 minutes (not "0.0 h").

**Health history card** (pink): "Full capacity now 92 % of new"; with two or more days a line chart of the capacity in % of new (one point per kept day, evenly spaced, the scale one point beyond the lowest and highest value), "over the last N days kept", and the forecast sentence (section 8). With fewer than two days: "Only 1 day kept so far. The line starts with the second day." A line says the list is also kept in iCloud Drive in the folder "AMS Battery Manager".

---

## 13. Readings kept

All on this Mac, in the user's own folders; none of it leaves the Mac except the health list's copy in iCloud Drive.

| What | Where | How long, how thinned |
|---|---|---|
| Readings (level, battery watts, charger watts, Mac watts, temperature, plugged) | `~/Library/Application Support/AMS Battery Manager/readings.json` | One reading about a minute (a new one is added when at least 59 seconds have passed). The last 26 hours are kept as they are; older ones are thinned to one per five minutes (the first of each five-minute slot); anything older than 8 days goes; readings "from the future" (the Mac's clock was set back) are dropped. Written at most every 5 minutes and when the app quits. |
| Health history | `~/Library/Application Support/AMS Battery Manager/health-history.json` | One entry a day, never trimmed. Written whenever today's entry changes. |
| Health history, copy | `~/Library/Mobile Documents/com~apple~CloudDocs/AMS Battery Manager/Health history – <this Mac's name>.json` | Written on the first change of a new day, or when the file is missing (so not at every small change). At start the Mac's own list and the iCloud list are joined day by day (this Mac's entry wins for a day both have). The app does not check that iCloud Drive is on. |
| Diary | `~/Library/Logs/AMS Battery Manager/diary.log` | Times, levels and what the app did (start, phase changes, charge-limit changes, notices, helper actions, keeper). The newest 300 lines. Nothing personal. |
| Your settings | the app's preferences (UserDefaults) | `steering` (Hold, level, fill once, full by, week plan, heat guard, heat pause), `noticesOn`, `noticeMemory`, `autoLowPower`, `weSwitchedLowPower`, `limitConfirmed`, `smallGraph`, `askedForNotes`, `wantsOpenAtLogin`, and the menu bar place. |
| Helper's log and wake note | `/Library/Logs/AMS Battery Manager/helper.log` (newest 300 lines, readable by anyone on the Mac) and `/Library/Application Support/AMS Battery Manager/wake.txt` | Stay after the helper is removed (tiny). |

Quitting writes the readings and leaves the charge limit as it is, except during a fill-up, when it goes back to your level (section 6.6).

---

## 14. Notices

Delivered as macOS notifications (banner and sound, shown even while the panel or Settings is in front), each with its own switch in Settings (all seven on by default). The Mac is asked once whether the app may send notices (at the first start with at least one kind on, or when a switch is turned on). Each notice is also written to the diary. A kind that is switched off still counts as "told" internally, so switching it on later does not announce an old event.

Memory (`NoticeMemory`) makes each notice come once. A new plug-in or unplug resets the "once" for "reached", "weak charger" and "stopped" (and "low" on plug-in).

| Kind | Title | When | How often |
|---|---|---|---|
| Low | "Battery low" — "20 % left. Plug in when you can." | Not plugged in and level 20 % or lower. | Once; re-armed when you plug in or the level is 25 % or more. |
| Reached | "Your level is reached" — "Holding at 80 %." or "The battery is full." | Plugged in and the Mac is holding your level; or, with no limit (target 100), the Mac says it is full. | Once per plug-in. |
| Stopped | "Charging has stopped" — "Plugged in, but not charging, at 55 %." (adds " The battery is hot; the Mac waits for it to cool." when hot) | Plugged in, not charging, not full, not holding, charger not "too weak", and the level is under (the smaller of your limit and 80) − 7, that is under 73 % for every level from 80 up; and this has lasted 180 seconds without a break. (With no limit the Mac's own optimised charging may wait at 80 % on purpose, so only a stop under 73 % counts.) | Once per plug-in. |
| Power in too weak | "Power in too weak" — "Less power comes in than the Mac uses. The Mac battery is emptying." (0.7; before: title "Charger too weak", words "This charger (45 W) gives less than the Mac uses. The battery is emptying.") | The charger check says "too weak". | Once per plug-in. |
| Hot | "Battery hot" — "The battery has been at 36° for five minutes. Give the Mac air" + ", or unplug for a while." when charging | 35° or more continuously for 300 seconds. | Then not again for 6 hours. |
| Truth run needs you | "Truth run needs you" (kind `.truthStep`) — "Step 3 of 4: unplug now and use the Mac on battery down to 10 %." · "Step 4 of 4: plug in now and charge to 100 % again." · "Truth run done. Health 90 % before, 91 % now. Your level counts again." | When the run moves to step 3 (already unplugged: "Step 3 of 4: keep using the Mac on battery down to 10 %."), to step 4, when it finishes, and when it is given up after a week ("Truth run given up: not finished within a week. Your level counts again; start a new one whenever you like."). Not for steps 1 and 2, a start or a stop. Collected in the same tick the step changed. | Once per event. Settings words: "During a truth run: when to unplug, when to plug in again, and when it is done." |
| Another battery is low | "Another battery is low" — "AirPods Pro: L 12 · R 10 · Case 64." | An other battery at 15 % or lower. | Again only after 20 hours; the memory is cleared when it is back at 30 % or more. |

Settings words next to the switches: Low "When the battery falls to 20 % and the Mac is not plugged in."; Reached "When the Mac has charged to your level and holds it."; Stopped "When the Mac is plugged in but stops charging well below your level."; Power in too weak "When less power comes in than the Mac uses." (0.7); Hot "When the battery has been at 35° or more for five minutes."; Other "When headphones, a keyboard or a mouse fall to 15 %."

---

## 15. Low Power Mode by itself

Switch in Settings, **off by default**. It acts only while the helper is added (section 16).

Rule (`LowPowerRule.step`), run at every reading; the app remembers in its settings whether it switched Low Power Mode on itself (`weSwitchedLowPower`):

1. If the app switched it on and the Mac is now plugged in: forget that and switch it off. The app does **not** ask whether the Mac says Low Power Mode is on at that moment: at the plug the Mac may say "off" while the setting for battery power is still on.
2. Otherwise, if the switch is on, the Mac is not plugged in, the level is **20 % or lower**, Low Power Mode is off and the app has not already switched it on in this stretch on battery: remember that the app switched it on and switch it on.

So the app only switches off what it switched on; if you switch it off yourself while on battery, it does not switch it on a second time until you have plugged in. If you switch it on yourself, the app never switches it off. "Low Power Mode is on" for the switching-on step is read from the Mac (`ProcessInfo.isLowPowerModeEnabled`).

What the app switched is remembered (written to its settings) **only after the helper really did it**. If the helper's answer is a failure, nothing is remembered and the same try is made again after five minutes (`lowPowerRetryAfter`), for switching on and for switching off alike; only one try runs at a time. The helper runs `pmset -b <word> 1|0` (battery power only), where the word is the one the Mac itself lists (section 16). The panel shows a "Low Power Mode — On" row (green) while it is on.

---

## 16. The helper

A small separate program that runs with the Mac's deepest rights, so it does as little as possible. It exists for three jobs: Low Power Mode (section 15), waking the Mac for a full-by fill (section 6.4) and the charger light (section 16.1).

**What it can do — only what `HelperProtocol` lists:**
1. `version` — its own version ("2"). The app asks it at start; a different answer means an older helper (section 18).
2. `setLowPowerOnBattery(on)` — first reads `pmset -g custom` to find which word the Mac itself lists in the "Battery Power:" block (`lowpowermode`, or `powermode` on Macs that list that word, with 0 normal, 1 low, 2 high), then runs `/usr/bin/pmset -b <word> 1` or `0`. It **believes the change only when the Mac lists the new state** afterwards (`pmset -g custom` again); otherwise it answers failure. On a Mac that lists `powermode`, switching off when the state is not Low (that is, High Power or normal) changes nothing and answers success: **High Power is never touched**.
3. `lowPowerOnBattery` — reads `pmset -g custom` and finds the "lowpowermode" line (or the "powermode" line) in the "Battery Power:" block.
4. `scheduleWake(date)` — `pmset schedule wake "MM/dd/yy HH:mm:ss"` in the Mac's local time, only between 1 minute and 8 days ahead. It remembers the one wake it made (in `wake.txt`) and cancels that earlier one first, so only one exists.
5. `cancelWake` — `pmset schedule cancel wake "<the remembered time>"`. Wakes made by anything else are never touched.
6. `setChargerLight(code)` — version 2. Writes one byte to the SMC key `ACLC`, only if the code is in the whitelist `HelperInfo.lightCodes` = 0, 1, 3, 4 (section 16.1). Any other code is refused ("that light code is not allowed"); a Mac without the key answers "this Mac has no charger light key". It reads the key back and answers success only if the Mac holds the code.

No text from the app ever reaches a command: the commands are fixed, the only variable parts are a 0 or 1 and a date the helper formats itself and checks against a strict pattern. `pmset` runs without a shell, with a fixed environment, and is stopped after 10 seconds. The app uses the helper for turning Low Power Mode on or off and for scheduling or cancelling the wake. (Reading Low Power Mode is in the protocol but the app does not call it; the helper's version is asked at start.)

**How it is added.** Settings › "With the small helper" › "Allow…" (a helper of version 1 shows "Helper: an older one" with "Update helper…"; the same password dialog and steps). The Mac asks for the Mac password once in its own dialog ("AMS Battery Manager wants to add its small helper, so it can switch Low Power Mode by itself and wake the Mac for Full by."), naming both jobs; the app never sees the password. One administrator script then runs, in order: make `/Library/PrivilegedHelperTools` (root, 755) · make a fresh folder in it with a random name, which only the administrator can touch · copy the helper from the app into that folder (root, 755) · **check that copy** with `codesign` against the helper's requirement (if it fails the folder is deleted and nothing else happens), so it cannot be swapped between the check and the copy · stop an older helper · **move** the checked copy to `/Library/PrivilegedHelperTools/com.schabbauer.AMSBatteryManager.helper` · write the start order to `/Library/LaunchDaemons/com.schabbauer.AMSBatteryManager.helper.plist` (root, 644) · tell the Mac to start it whenever the app asks. **The start order is written from fixed text in the code** (`HelperInstaller.orderText`) and never copied from a file inside the app: the plist file is no longer in the app bundle or in the repository, because any program could change a file inside the app before the password is typed. The start order lists the label, the helper's path, a Mach service of the same name, the app as associated bundle, and no run-at-load: the helper starts when the app connects. The same steps update it later. Cancel in the dialog changes nothing. `--helper-script` prints exactly what would run.

**How it checks who calls it.** Both ends check the other with the Mac's own code-signing check:
- The helper only accepts a caller whose signature says: identifier `com.schabbauer.AMSBatteryManager`, anchored in Apple's certificate chain, with the maker's team id in the certificate. Every other caller is turned away by the Mac before it can speak.
- The app only talks to a helper whose signature says: identifier `com.schabbauer.AMSBatteryManager.helper`, same chain and team id.
- The install script refuses a copy that does not match (it checks the copy it is about to move into place, not the file inside the app).

**How it is removed.** Settings › "Remove helper" (shown while it is added). The app first asks the helper to cancel its wake, then one more password dialog runs: stop the helper, delete its file and its start order. The helper's log and wake note stay.

**Helper log**: every action is written to `/Library/Logs/AMS Battery Manager/helper.log`, newest 300 lines.

**While not added**: Low Power Mode by itself and the wake do nothing; every other feature works. The app shows "Helper: not added" with "Allow…", and the line "The Mac asks for your Mac password once. The helper can only switch Low Power Mode, wake the Mac for "Full by" and set the charger light."

**Wake rule** (`keepWake`): while the phase is "full by, waiting" and the start time is more than 90 seconds away, and no wake near it (within 120 seconds) was scheduled yet, schedule a wake at start + 10 seconds. When the phase is no longer "waiting", cancel the wake.

### 16.1 Helper version 2 and the charger light

The helper's version is "2" (it was "1" in 0.1). The app asks it at start; a different answer shows "Helper: an older one" with "Update helper…" in Settings, and the charger light waits until it is updated (Low Power Mode and the wake keep working with the older helper). The update is one password dialog, the same steps as adding. In the helper, `ChargerLightWriter.set(code)` accepts only the codes in `HelperInfo.lightCodes` (0, 1, 3, 4), needs the key `ACLC` to exist on this Mac, writes one byte, reads it back and answers success only if the Mac holds it. Every call is written to the helper log (done, failed, or refused with the reason). Nothing from the app reaches the SMC except the whitelisted code.

---

## 17. Open at login and the keeper

**Open at login** (Settings › General). At the very first start from an Applications folder it switches itself on (so your level is looked after from the first day) and a diary line says so; started elsewhere (a build folder) it stays unset. After that it follows the switch. If the Mac has dropped the login item, the app registers it again at start; if the Mac waits for your yes, the diary says "waits for your yes in System Settings, Login Items".

**The keeper.** On 17 Nov 2026 a Mac restarted with "Open at login" on and its own login list could not find the app (the same housekeeping as in the other AMS menu apps); to be safe the app also keeps a start order of its own: `~/Library/LaunchAgents/com.schabbauer.AMSBatteryManager.keeper.plist` with run-at-load, "keep alive only after an unsuccessful exit", interactive, and the login session. So the Mac opens the app at login and again after an unexpected stop, but not after Quit or a polite stop (the app then exits cleanly).
- A copy opened by hand or by the login list, while "Open at login" is on, in an Applications folder, hands over: it writes the start order, tells the Mac to start the keeper's copy, waits up to 3 seconds for it to run, and quits. If the keeper does not answer in 3 seconds, it carries on by itself and the diary says so.
- Only one copy in the menu bar: the copy that started first stays (compared by start time, then process number); the keeper's copy gives an earlier copy 3 seconds to make way.
- A copy opened with `--plain` never hands over (for checks). Switching Open at login off removes the start order file.
- A polite stop (SIGTERM, the Mac shutting down, an update) ends the app cleanly, like Quit.
- `Tools/install.sh` swaps a Release build into `~/Applications`: polite stop, wait up to 5 seconds, stop the keeper, replace the app, open it, then report "running under the keeper" or "running (not under the keeper: Open at login is off)". The charge limit is not touched (the Mac keeps holding it), and neither is the helper.

---

## 18. Settings

One window "Settings" (520 points wide) with three tabs: **Settings**, **How it works**, **What's new**. Switches act at once; "Done" (and Escape) only closes the window. The footer shows "AMS Battery Manager 0.2.1 (3)". Cards, top to bottom, with defaults:

| Card | Control | Default |
|---|---|---|
| General | Open at login | on from the first start in an Applications folder |
| Your level | Hold my level (switch) | on |
| | Level: 80 · 85 · 90 · 95 % | 80 (greyed while Hold is off) |
| | Heat guard (switch; "Pauses a fill-up while the battery is 35° or warmer and carries on under 33°.") | on |
| | (no limit on this Mac: the Hold switch and levels are replaced by a line saying so) | |
| Full by, week plan | one row per weekday: "Full by 07:00" or "Off", "Change" opens the editor (−15 min, time, +15 min, Cancel, Remove, Save) | all Off |
| Truth run (grey, after the week plan) | what it is; "Last one: none yet" or the day with "Health 90 % before, 91 % after."; "On now: step 3 of 4, …" or "A truth run is due."; Start now / Stop | — |
| Notices | seven switches: Battery low · Your level is reached · Charging has stopped · Power in too weak · Battery hot · Truth run needs you · Another battery is low | all on |
| With the small helper (was "Low Power Mode by itself"; shield-tick icon) | Low Power Mode by itself, switch ("Switch Low Power Mode on at 20 % on battery, and off again at the plug.") | off |
| | Charger light tells your level, switch ("The light on the MagSafe cable: amber while filling, green once your level is reached. Unplugged, or with this off, the Mac decides again.") | on |
| | Helper: added / an older one / not added, with "Remove helper" and, for an older one, "Update helper…" (same password dialog and steps as "Allow…"), or "Allow…" | not added |
| Small graph in the panel | Level · Into the Mac battery · Power in · The Mac uses · Temperature (0.7 words; before: Into the battery, From the charger) | Level |
| Health history | a line saying where it is kept (this Mac, and once a day iCloud Drive) | — |

**How it works** has fourteen parts, 13 of them with a picture (all but the right-click menu; the new truth run part names `guide-truthRun` and the charger light part reuses `guide-lowpower`; a missing picture shows nothing), each a picture of the real screen (day and night, invented values) and a few one-sentence lines (numbered circles on the panel's picture). The pictures are made by `Tools/make-guide-pictures.py` from the app's own `--snapshots` pictures and kept in `App/Resources/Guide/` (`guide-<name>-day.png` and `-night.png`). The parts are: the mark · the panel · your level · heat guard · health, cells and temperature · charger check and hungriest app · graphs and week · notices · truth run · Low Power Mode by itself · charger light · other batteries · the right-click menu · Settings; then the card "Signs in this app" (section 19). The parts "The panel" and "Graphs and week" are slate, and so are the numbered circles in the pictures (blue means only the charger). A click on a picture shows it bigger. **What's new** lists every version, newest first (0.2 and 0.1, both 8 December 2026).

---

## 19. Colours and signs

Each part of the app has one colour, in the whole app. No teal anywhere.

| Colour | Means |
|---|---|
| Blue | Power in only: a charger or a power bank (0.7; was "the charger") |
| Purple | what the Mac uses (and the hungriest app) |
| Green | the Mac battery, and "all fine" (also the Low Power Mode row and the "Lowest level" and "Highest level" figures) |
| Grey | your level: hold, fill up once, full by (coral until 0.5) |
| Pale blue | the Mac uses and Mac battery boxes and streams in the power river (0.7 names) |
| Green / yellow / red | the level panel: above 40 %, 20–40 %, under 20 % |
| Pink | health |
| Copper | temperature (and the heat guard switch) |
| Olive | the cells |
| Indigo | other batteries |
| Amber | a note that needs your eye |
| Red | harmful |
| Slate | Settings and the app's own pages: the "Graphs and week" and "Settings" buttons, the graph window's span buttons and Done, the guide parts "The panel" and "Graphs and week", the "Small graph in the panel" card, the numbered circles in the guide pictures |

Each colour has a full tone (behind white words and icons), a darker tone for words by day and a lighter one by night, and a pale background (14 % by day, 22 % by night).

**Signs in the menu bar mark:** filling green = above 40 %; yellow = 20 to 40 %; red = under 20 %; bolt inside = really charging, glows slowly on and off; plug inside = at the plug and not charging. Guide picture `guide-mark` shows holding, charging, on battery (34 %, sample changed from 46 % in 0.3) and low.

**Signs of 0.2:** the truth run row in the panel shows four small bars (22 × 5 points, grey): a bar at full colour = that step is done or is the one now, a pale bar (25 %) = a step still to come. The charger cable light: amber = the Mac is filling, green = your level is reached. In "Signs in this app" they are "Truth run steps", "Amber cable light" and "Green cable light".

**Signs in the panel:** a tick-seal on the coach line = fine; a lightbulb = a note; a triangle = harmful; a filled button = chosen or main; a pale button = other; "Today 41 to 80 %" = lowest and highest level today; the amber value of an other battery = 15 % or lower; "resting" on the Battery box = under 1 W either way; "+" and "−" before watts = into / out of the battery.

---

## 20. Check flags for testing

Run the app's executable with one of these; each prints or writes and quits (none changes the Mac except `--limit N` and `--open-at-login`):

| Flag | What it does |
|---|---|
| `--read` | Prints what the app reads: level, plugged, charging; the river; the charge limit, your level, hold; time left; health, rounds and forecast; temperature and cells; charger and its verdict; the coach line; the mark (fill, sign, tint); counts kept; helper and Low Power Mode state. Changes nothing, saves nothing. |
| `--limit` | Prints the Mac's charge limit ("supported", the level). |
| `--limit 80` | Asks the Mac for that level and prints what it answered, with any trouble. This really changes the charge limit. |
| `--snapshots <folder>` | Writes pictures with invented values, day and night: `panel-<kind>-<day|night>.png` for holding, charging, onBattery, low, hot, fillOnce, fullBy; `graph-…`, `settings-<tab>-…`, `menubar-<kind>-…`. |
| `--hungriest` | Prints the hungriest app now, or "nothing stands out". |
| `--others` | Prints the other batteries the Mac knows ("kind: words"). |
| `--right-menu-items` | Prints the titles of the right-click menu. |
| `--helper-script` | Prints what would run with the Mac's deepest rights when the helper is allowed. |
| `--open-at-login on|off|status` | Switches Open at login (and the keeper's file) and prints the state; any other word only looks. |
| `--plain` | A normal start that never hands itself over to the keeper. |
| `--keeper` | Used by the keeper's own start order. |

For photographing the real windows a running copy listens to distributed notifications named `com.schabbauer.AMSBatteryManager.openSettings` (the object may be `guide` or `news` to pick a tab), `.openGraph`, `.showRightMenu` (shows the menu for 4 seconds) and `.togglePanel`.

---

## 21. Tests

`swift test --package-path Core` runs 81 rule tests on every push (GitHub workflow "Tests", macOS 15 runner). They cover the rules only, in `Core/Tests/BatteryCoreTests/`:

| File | Tests | Covers |
|---|---|---|
| `ReadingTests.swift` | 9 | reading the Mac's list; a discharge current written as a huge unsigned number turns negative; a list without the needed keys is nil; charger names; derived figures (resting volts, watt-hours); the river when plugged (the Mac's own figures, and worked out without them) and on battery; the words (watts, signed watts, clock, count, volts, hours). |
| `HealthTests.swift` | 16 | health % and verdict borders; health words; recording a day replaces the same day and keeps order; the forecast (needs days, steady, below, reaches) and its words; cells verdicts; heat borders; charger check; hungriest app name, pick, and top-output parsing (last block); other-battery parsing (headphones, keyboard) and words. |
| `SteeringTests.swift` | 19 | nearest level; when the Mac counts as holding; Hold off means 100; plain holding; fill up once ends when the cable is pulled, and is given up after 12 hours; full by once waits, fills and is done; a fill that has begun stays begun; the week plan picks the right next weekday; heat guard pauses at 35° and resumes under 33°; fill time counts points above 80 % at 2.5; measured watts above 80 % are not counted slow a second time; steady battery needs 2 minutes of same-kind readings; time-left answers (to a hold level, to 100, on battery) and words; the Low Power rule, and Low Power off again at the plug. |
| `HistoryTests.swift` | 10 | one reading a minute; thinning after 26 hours and dropping after 8 days; week figures (above 80, hot, on battery, warm counted apart, sleep gaps count nothing); graph lines cut at a gap, thinned to the width, missing temperature skipped; graph scale; nearest reading; graph words. |
| `CoachTests.swift` | 15 | coach lines (hot, nearly empty and low, weak charger, heat pause, fill up once, full by waiting and filling, holding, full at the plug with Hold off, no charge limit, warm while charging, charging, at the plug, on battery); mark tint and sign; mark hover text. |
| `NoticesTests.swift` | 12 | low (once, re-arms); reached (holding, and full with no limit); stopped (3 minutes, once); weak charger once; hot (5 minutes, quiet for 6 hours); switched-off kinds send nothing; other batteries (again after 20 hours and after charging); one copy; keeper rules; menu bar place repair; notice titles. |

Not covered by tests: anything that touches the Mac (the private charge-limit door, the helper, notifications, iCloud, login item, the screens).

---

## 22. Known limits and what is not proven yet

**Proven** (on the owner's MacBook Pro, M1 Max, macOS 26): the live reading of the battery, and a real change of the charge limit from 95 % to 80 % through the app's own code.

**Not proven yet:**
- The helper from end to end. Adding it needs the owner's Mac password once. On this macOS `pmset -g custom` lists `powermode` rather than `lowpowermode`; the helper now uses the word the Mac lists and believes a change only when the Mac lists the new state, but this has not been run on a real Mac yet. The new install order (copy, check the copy, move) and "Update helper…" are likewise not run yet.
- "Full by" waking a sleeping Mac.
- Notices on screen.
- The copy of the health list in iCloud Drive.
- Heat guard on a really hot battery.
- The hungriest-app and other-batteries readings have flags (`--hungriest`, `--others`) but no recorded proof in this document.

**Limits of the design:**
- Heat guard can only pause a fill-up. The app cannot stop charging below the chosen level; the Mac does that.
- The charge limit uses a private Apple framework (section 7): it may stop working after any macOS update. The app is not sandboxed and is installed directly into `~/Applications` (`Tools/install.sh`): no TestFlight, no App Store. The hardened runtime is off.
- If the app is closed and the limit is changed in System Settings, the app adopts it at the next start only when it was simply holding and the change differs from the level it had confirmed (section 6.6); a set that met trouble is tried again after five minutes.
- On the very first start a level already set in System Settings (below 100 %) is taken as your level; otherwise the app sets the limit to 80 % by itself. It switches Open at login on without asking.
- Time left falls back to the Mac's own guess when there are fewer than two minutes of readings, and to the battery's watts right now when nothing steadier exists.
- The "Mac awake" and other week figures count only time the app had readings (not time the app was closed).
- A fill-up that the helper cannot wake the Mac for begins only when the Mac is awake.
- If the helper fails to switch Low Power Mode on or off, the app does not count it as done and tries again after five minutes.
- When macOS notifications are denied for the app, the app shows no sign of it: notices are written to the diary but nothing appears on screen.
- The charger tile shows the charger's watts and verdict; its name is only in the hover text.
- The health list is never trimmed and only grows by one entry a day.
- Other batteries list only Bluetooth devices connected now.

## 23. Course line (0.5.4, build 10, 8 Dec 2026)

The first line of How it works (id `guide-course`, slate words) says "Course: learn it with a practice screen" and opens the course, https://claude.ai/artifact/BTVTH5Q28BonrpULUD3GHY, in the browser. Nothing else changed.
