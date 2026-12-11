import BatteryCore
import SwiftUI

/// The panel under the menu bar mark: the coach line, the power river, the level, your hold level,
/// four tiles, the hungriest app and the other batteries, and a small graph.
struct PanelView: View {
    @ObservedObject var model: AppModel
    var openSettings: () -> Void = {}
    var openGraph: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    /// The "Full by" time being set (minutes after midnight); nil while the small editor is closed.
    @State private var fullByDraft: Int?
    /// What is being explained under its block; nil when no explanation is open.
    @State private var explain: Topic?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Topic { case today, health, heat, cells, charger, apps }

    init(model: AppModel, openSettings: @escaping () -> Void = {}, openGraph: @escaping () -> Void = {}, startExplain: Topic? = nil) {
        self.model = model; self.openSettings = openSettings; self.openGraph = openGraph
        _explain = State(initialValue: startExplain)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            coachLine
            if let reading = model.reading {
                RiverView(flow: model.flow, reading: reading, moving: model.panelOpen && !reduceMotion)
                levelRow(reading)
                if explain == .today { explanation(.today, reading) }
                holdCard(reading)
                tiles(reading)
                if let topic = explain, [.health, .heat, .cells, .charger].contains(topic) { explanation(topic, reading) }
                rows
                if explain == .apps { explanation(.apps, reading) }
                SmallGraph(samples: model.history.samples, now: model.now, kind: model.smallGraph)
            }
            footer
        }
        .padding(8)
        .frame(width: 316)
        // No keyboard ring around the first button: the panel is used with the pointer.
        .focusEffectDisabled()
        .accessibilityIdentifier("panel")
    }

    private var header: some View {
        HStack(spacing: 6) {
            AppTile(size: 20)
            Text("AMS Battery Manager").font(.headline)
            Text(AppInfo.version).font(.callout).foregroundStyle(.secondary).accessibilityIdentifier("panelVersion")
            Spacer()
        }
    }

    // MARK: The coach line

    private var coachLine: some View {
        let part = Part.tone(model.coach.tone)
        let symbol = model.coach.tone == .fine ? "checkmark.seal.fill" : model.coach.tone == .note ? "lightbulb.fill" : "exclamationmark.triangle.fill"
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(part.words(scheme))
            Text(model.coach.text).font(.callout.weight(.medium)).foregroundStyle(part.words(scheme))
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("coachLine")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .background(part.pale(scheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: The level

    private func levelRow(_ reading: Reading) -> some View {
        HStack(alignment: .center, spacing: 8) {
            LevelBattery(level: reading.level, charging: reading.filling, scheme: scheme, plugged: reading.plugged)
            VStack(alignment: .leading, spacing: 1) {
            Text(TimeLeft.words(model.left)).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8).accessibilityIdentifier("timeLeft")
            if let low = reading.lowToday, let high = reading.highToday {
                Button { toggle(.today) } label: {
                    HStack(spacing: 3) {
                        Text("Today \(low) to \(high) %").font(.caption).lineLimit(1).fixedSize()
                        Image(systemName: explain == .today ? "info.circle.fill" : "info.circle").font(.caption)
                    }
                    .foregroundStyle(.secondary).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("What this means").accessibilityIdentifier("todayRange")
            }
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Part.forLevel(reading.level).pale(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityIdentifier("levelCard")
    }

    // MARK: Your level: hold, fill up once, full by

    private func holdCard(_ reading: Reading) -> some View {
        let part = Part.level
        return VStack(alignment: .leading, spacing: 5) {
            if model.hold.supported {
                HStack(spacing: 4) {
                    Badge(symbol: "lock.fill", part: part, size: 26)
                    Text("Hold at").font(.callout.weight(.semibold)).foregroundStyle(part.words(scheme)).lineLimit(1).fixedSize()
                    ForEach([80, 85, 90, 95], id: \.self) { level in
                        levelButton("\(level)", chosen: model.steering.holdOn && model.steering.level == level, id: "hold\(level)") {
                            model.setLevel(level)
                        }
                    }
                    levelButton("Off", chosen: !model.steering.holdOn, id: "holdOff") { model.setHold(on: false) }
                }
                HStack(spacing: 4) {
                    WordButton(title: model.fillingOnce ? "Stop filling" : "Fill up once", symbol: "battery.100percent.bolt", part: part,
                               filled: model.fillingOnce, id: "fillOnceButton") { model.toggleFillOnce() }
                    WordButton(title: model.fullByMoment.map { "Full by " + Clock.dayWords($0, now: model.now) } ?? "Full by…", symbol: "clock.fill",
                               part: part, filled: model.fullByMoment != nil, id: "fullByButton") {
                        fullByDraft = fullByDraft == nil ? Self.startDraft(model.fullByMoment) : nil
                    }
                }
                .disabled(!model.steering.holdOn).opacity(model.steering.holdOn ? 1 : 0.45)
                if let draft = fullByDraft { fullByEditor(draft) }
                if model.steering.truth != nil || model.truthDue { truthRow(part) }
                if let trouble = model.limitTrouble {
                    Text(trouble).font(.caption).foregroundStyle(Part.note.words(scheme)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("limitTrouble")
                }
            } else {
                HStack(spacing: 6) {
                    Badge(symbol: "lock.slash.fill", part: part, size: 26)
                    Text("This Mac has no charge limit to hold a level (it needs macOS 26.4 or later).")
                        .font(.callout).foregroundStyle(part.words(scheme)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(part.pale(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityIdentifier("holdCard")
    }

    /// The truth run while it is on (its four steps, the one now in full colour), or a start when one is due.
    private func truthRow(_ part: Part) -> some View {
        HStack(spacing: 5) {
            Badge(symbol: "arrow.trianglehead.2.clockwise.rotate.90", part: part, size: 26)
            if let run = model.steering.truth {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Truth run, step \(run.stage.number) of 4").font(.callout.weight(.semibold)).foregroundStyle(part.words(scheme))
                    HStack(spacing: 3) {
                        ForEach(TruthRun.Stage.allCases, id: \.self) { stage in
                            Capsule().fill(stage.number <= run.stage.number ? part.fill : part.fill.opacity(0.25))
                                .frame(width: 22, height: 5)
                        }
                        Text(run.stage.title).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 4)
                WordButton(title: "Stop", symbol: "stop.fill", part: part, filled: false, id: "truthStop") { model.stopTruthRun() }
                    .frame(width: 80)
            } else {
                Text("A truth run is due").font(.callout.weight(.semibold)).foregroundStyle(part.words(scheme))
                    .help("One full round, so the battery\u{2019}s own count of what it holds stays honest. About a day.")
                Spacer(minLength: 4)
                WordButton(title: "Start", symbol: "play.fill", part: part, filled: true, id: "truthStart") { model.startTruthRun() }
                    .frame(width: 90)
            }
        }
        .accessibilityIdentifier("truthRow")
    }

    private static func startDraft(_ moment: Double?) -> Int {
        guard let moment else { return 7 * 60 }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: moment))
        return (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
    }

    private func levelButton(_ title: String, chosen: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.callout.weight(.semibold)).monospacedDigit()
                .foregroundStyle(chosen ? Color.white : Part.level.words(scheme))
                .frame(maxWidth: .infinity, minHeight: 26)
                .background(chosen ? Part.level.fill : Part.level.pale(scheme), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// The small editor for "Full by": earlier, the time, later, then Cancel and Save.
    private func fullByEditor(_ draft: Int) -> some View {
        let part = Part.level
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text("Full by").font(.callout).foregroundStyle(part.words(scheme))
                stepButton("minus", id: "fullByEarlier") { fullByDraft = (draft - 15 + 1440) % 1440 }
                Text(Words.timeOfDay(minutes: draft)).font(.title3.weight(.bold)).monospacedDigit()
                    .frame(width: 62).accessibilityIdentifier("fullByTime")
                stepButton("plus", id: "fullByLater") { fullByDraft = (draft + 15) % 1440 }
                Spacer(minLength: 0)
                Text("in steps of 15 min").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                WordButton(title: "Cancel", symbol: "xmark", part: part, filled: false, id: "fullByCancel") { fullByDraft = nil }
                if model.fullByMoment != nil {
                    // A time from the week plan is only skipped this once; the plan itself is changed in Settings.
                    WordButton(title: model.steering.fullByOnce != nil ? "Remove" : "Skip this one", symbol: "minus.circle", part: part, filled: false, id: "fullByRemove") {
                        model.setFullByOnce(minutes: nil); fullByDraft = nil
                    }
                }
                WordButton(title: "Save", symbol: "checkmark", part: part, filled: true, id: "fullBySave") {
                    model.setFullByOnce(minutes: draft); fullByDraft = nil
                }
            }
        }
        .padding(.top, 2)
        .accessibilityIdentifier("fullByEditor")
    }

    private func stepButton(_ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: 30, height: 26)
                .background(Part.level.fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(symbol == "minus" ? "Earlier" : "Later")
        .accessibilityIdentifier(id)
    }

    // MARK: The four tiles

    private func tiles(_ reading: Reading) -> some View {
        let percent = Health.percent(reading)
        let heat = Heat.level(reading.temperature)
        let cells = Cells.verdict(reading.cells)
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
            tileButton(.health, Tile(symbol: "heart.fill", part: .health, ring: Self.healthRing(percent), value: Words.percent(percent), label: "Health",
                 detail: "\(Words.count(reading.rounds)) of \(Words.count(reading.roundsMadeFor)) rounds", id: "tileHealth"))
            tileButton(.heat, Tile(symbol: "thermometer.medium", part: .heat, ring: heat == .hot ? .harm : nil, value: reading.temperature.map { Words.degrees($0) } ?? "–", label: "Temperature",
                 detail: heat == .warm ? "Warm, still fine" : heat == .hot ? "Hot, give it air" : Heat.word(heat), id: "tileHeat"))
            tileButton(.cells, Tile(symbol: "square.split.2x1.fill", part: .cells, ring: cells == .even || cells == .unknown ? nil : .note, value: Cells.word(cells), label: "\(reading.cells.count) cells",
                 detail: reading.cells.isEmpty ? "no word" : reading.cells.map { String(format: "%.2f", $0) }.joined(separator: " · ") + " V",
                 id: "tileCells", cells: reading.cells))
            // No charger in (0.6.4): the tile goes grey with a crossed-out plug, so blue always means a charger is really in.
            if let charger = reading.charger, model.chargerVerdict != .noPower {
                tileButton(.charger, Tile(symbol: "powerplug.fill", part: .charger, ring: model.chargerVerdict == .tooWeak ? .note : nil, value: "\(charger.watts) W",
                     label: "Power in", detail: ChargerCheck.word(model.chargerVerdict), id: "tileCharger"))
            } else {
                // Plugged in but nothing comes (0.6.5): grey like no charger, with an amber ring because it needs your eye.
                let dead = model.chargerVerdict == .noPower
                tileButton(.charger, Tile(symbol: "powerplug.fill", part: .charger, ring: dead ? .note : nil, value: dead ? "0 W" : "Power in", label: dead ? "Power in" : "",
                     detail: ChargerCheck.word(model.chargerVerdict), id: "tileCharger", off: true), off: true)
            }
        }
    }

    /// Colour only when it matters: a tile keeps its own colour and gets an amber ring when it needs your eye
    /// (health under 80 %, cells apart, charger too weak), a red ring when it harms (hot).
    static func healthRing(_ percent: Int) -> Part? { percent > 0 && percent < Health.serviceLevel ? .note : nil }

    private func toggle(_ topic: Topic) {
        withAnimation(.easeInOut(duration: 0.15)) { explain = explain == topic ? nil : topic }
    }

    /// A tile that opens its explanation; the small "i" in its corner says so.
    private func tileButton(_ topic: Topic, _ tile: Tile, off: Bool = false) -> some View {
        Button { toggle(topic) } label: {
            tile.overlay(alignment: .topTrailing) {
                Image(systemName: explain == topic ? "info.circle.fill" : "info.circle")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white.opacity(0.85))).padding(4)
            }
        }
        .buttonStyle(.plain).help("What this means")
    }

    // MARK: Explanations: what a figure means, and what to do

    private func explanation(_ topic: Topic, _ reading: Reading) -> some View {
        let (part, title, lines) = Self.explained(topic, reading, model: model)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.callout.weight(.semibold))
                Spacer()
                Button("Close") { toggle(topic) }.buttonStyle(.plain).font(.caption.weight(.semibold))
                    .accessibilityIdentifier("explainClose")
            }
            ForEach(lines, id: \.self) { line in
                Text(line).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
            if topic == .apps {
                ForEach(model.hungryList) { app in
                    HStack {
                        Text(app.name).font(.caption.weight(.semibold))
                        Spacer()
                        Text(String(format: "%.0f", app.energy)).font(.caption.weight(.semibold)).monospacedDigit()
                    }
                }
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                } label: {
                    Label("Open Activity Monitor", systemImage: "arrow.up.forward.app.fill").font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(part.fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous)).foregroundStyle(.white)
                }
                .buttonStyle(.plain).padding(.top, 2).accessibilityIdentifier("openActivityMonitor")
            }
        }
        .foregroundStyle(part.words(scheme))
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(part.pale(scheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityIdentifier("explanation")
    }

    static func explained(_ topic: Topic, _ reading: Reading, model: AppModel) -> (Part, String, [String]) {
        switch topic {
        case .today:
            let low = reading.lowToday ?? reading.level, high = reading.highToday ?? reading.level
            return (.battery, "Today \(low) to \(high) %",
                    ["The lowest and the highest the battery stood today, since midnight.",
                     "Today it went down to \(low) % and up to \(high) %.",
                     "Kindest for the battery: stay roughly between 20 % and your level."])
        case .health:
            let percent = Health.percent(reading)
            return (.health, "Health \(percent) %",
                    ["\(percent) % = the battery still holds \(percent) % of what it held when new.",
                     "\(Words.count(reading.rounds)) of \(Words.count(reading.roundsMadeFor)) rounds = it has been charged from empty to full \(Words.count(reading.rounds)) times, counted in pieces; Apple builds it for \(Words.count(reading.roundsMadeFor)).",
                     Health.words(percent: percent, rounds: reading.rounds, madeFor: reading.roundsMadeFor) + " " + Health.words(Health.forecast(model.days)),
                     "What helps: hold your level at 80 %, and keep the Mac out of heat."])
        case .heat:
            let degrees = reading.temperature.map { Words.degrees($0) } ?? "–"
            switch Heat.level(reading.temperature) {
            case .hot:
                return (.heat, "Hot: \(degrees)",
                        ["From 35° heat wears the battery faster.",
                         "What to do: give the Mac air (a hard surface, not a lap or a bed), keep it out of the sun, close a heavy app.",
                         "While it is this warm, a fill-up pauses by itself (heat guard)."])
            case .warm:
                return (.heat, "Warm: \(degrees)",
                        ["Between 30° and 35°: normal while charging or working hard. Nothing to worry about.",
                         "Good habit: let the Mac stand on a hard surface, out of the sun.",
                         "From 35° it counts as hot, and filling pauses by itself."])
            default:
                return (.heat, "Temperature \(degrees)",
                        ["The battery's own temperature. Under 30° is fine: nothing to do.",
                         "From 30° it counts as warm, from 35° as hot."])
            }
        case .cells:
            let count = reading.cells.count
            return (.cells, "\(count) cells: \(Cells.word(Cells.verdict(reading.cells)))",
                    ["The battery is made of \(count) cells side by side; the bars show each one's volts.",
                     "Healthy cells stand at nearly the same volts. Even = all within a few hundredths.",
                     "If one stays behind for days, the battery is wearing unevenly: a truth run can help, otherwise have it checked."])
        case .charger:
            let most = reading.charger.map { "\($0.watts) W" } ?? "–"
            let name = reading.charger.map { "\($0.name): " } ?? ""
            switch model.chargerVerdict {
            case .tooWeak:
                return (.charger, "Too weak for the Mac",
                        ["\(name)it gives at most \(most), but the Mac uses more than that right now, so the Mac battery slowly empties even while plugged in.",
                         "What to do: use the charger that came with this Mac (or a stronger one or a stronger power bank), plug the cable straight into the Mac, not through a hub or monitor.",
                         "Or close a heavy app (see Hungriest app below)."])
            case .small:
                return (.charger, "Slow, under 45 W",
                        ["\(name)it gives at most \(most). Enough for light work, but charging is slow and heavy work can empty the Mac battery.",
                         "For quick charging, use the charger that came with this Mac."])
            case .fine:
                return (.charger, "Enough for the Mac",
                        ["\(name)it gives at most \(most): enough for this Mac. Nothing to do."])
            case .noPower:
                return (.charger, "No power comes in",
                        ["Something is plugged in (a charger or a power bank), but 0 W comes from it. The Mac battery runs the Mac.",
                         "A power bank: it may be empty or switched off. Charge it, or switch it on.",
                         "A charger: check it is in the wall socket and the socket is on, push the cable in firmly at both ends, or try another cable.",
                         "A monitor or hub may give no power at all: plug straight into the Mac."])
            case .none:
                return (.charger, "Not plugged in", ["Nothing is plugged in: the Mac battery runs the Mac.", "Plug in a charger or a power bank to see what it gives and whether it is enough."])
            }
        case .apps:
            return (.mac, "Hungriest apps",
                    ["The apps using the most energy right now; the name in the row is the first one.",
                     "It changes as you work: it is looked at again every 20 seconds while this panel is open.",
                     "The figures are the Mac's own energy figure (as in Activity Monitor, Energy)."])
        }
    }

    // MARK: Rows

    private var rows: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { toggle(.apps) } label: {
                row(symbol: "flame.fill", part: .mac, name: "Hungriest app", value: model.hungriest ?? "Nothing stands out", id: "rowHungriest",
                    info: explain == .apps ? "info.circle.fill" : "info.circle")
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("What this means, and the next ones")
            if model.lowPowerOn {
                row(symbol: "leaf.fill", part: .battery, name: "Low Power Mode", value: "On", id: "rowLowPower")
            }
            ForEach(model.others) { battery in
                row(symbol: Self.symbol(battery.kind), part: .others, name: battery.name, value: battery.words,
                    low: battery.lowest <= NoticeRules.otherLowLevel, id: "rowOther")
            }
        }
    }

    static func symbol(_ kind: OtherBattery.Kind) -> String {
        switch kind {
        case .headphones: return "headphones"
        case .keyboard: return "keyboard.fill"
        case .mouse: return "computermouse.fill"
        case .trackpad: return "rectangle.and.hand.point.up.left.fill"
        case .other: return "dot.radiowaves.left.and.right"
        }
    }

    private func row(symbol: String, part: Part, name: String, value: String, low: Bool = false, id: String, info: String? = nil) -> some View {
        HStack(spacing: 7) {
            Badge(symbol: symbol, part: part, size: 26)
            Text(name).font(.callout).lineLimit(1)
            if let info { Image(systemName: info).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 4)
            Text(value).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1)
                .foregroundStyle(low ? Part.note.words(scheme) : part.words(scheme))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            WordButton(title: "Graphs and week", symbol: "chart.xyaxis.line", part: .pages, filled: true, id: "graphsButton", action: openGraph)
            WordButton(title: "Settings", symbol: "gearshape.fill", part: .pages, filled: false, id: "settingsButton", action: openSettings)
        }
    }
}

/// A full-colour tile: a large symbol, the figure, and what it is.
struct Tile: View {
    let symbol: String
    let part: Part
    /// An amber or red ring around the tile when it needs your eye; nil = none.
    var ring: Part? = nil
    let value: String
    let label: String
    let detail: String
    let id: String
    /// For the cells tile: each cell's volts, drawn as a bar instead of the symbol.
    var cells: [Double]? = nil
    /// Grey, with the symbol crossed out: the thing is not there (no charger plugged in).
    var off = false

    var body: some View {
        HStack(spacing: 6) {
            if let cells, !cells.isEmpty {
                CellBars(volts: cells).frame(width: 30, height: 28)
            } else {
                Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).frame(width: 30)
                    .overlay {
                        if off {
                            Path { p in p.move(to: CGPoint(x: 3, y: 3)); p.addLine(to: CGPoint(x: 27, y: 25)) }
                                .stroke(style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        }
                    }
                    .frame(height: 28)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    if !label.isEmpty { Text(label).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.6) }
                }
                HStack(spacing: 3) {
                    if ring != nil { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10, weight: .bold)) }
                    Text(detail).font(.caption).opacity(0.9).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white))
        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 5)
        .background(off ? AnyShapeStyle(Color.primary.opacity(0.08)) : AnyShapeStyle(part.fill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            if let ring {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ring.night, lineWidth: 3)
            } else if off {
                // Dotted outline (his pick, 11 Dec): the place where the charger would be.
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 4]))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}

/// The Mac's own battery: a battery outline with a small laptop inside (0.7).
struct MacBatterySign: View {
    var size: CGFloat = 20
    var body: some View {
        // His ask: the Mac inside much larger. Drawn battery (body + tip) so the Mac sits clear inside it.
        HStack(spacing: 1.5) {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(lineWidth: size * 0.1)
                Image(systemName: "laptopcomputer").font(.system(size: size * 0.66, weight: .bold))
            }
            .frame(width: size * 1.6, height: size * 1.05)
            RoundedRectangle(cornerRadius: 1.5).frame(width: size * 0.13, height: size * 0.38)
        }
        .accessibilityLabel("Mac battery")
    }
}

/// The power river: what the charger gives, and where it goes — the Mac and the battery. On battery it runs
/// from the battery to the Mac.
struct RiverView: View {
    let flow: Flow
    let reading: Reading
    /// The current runs along the streams and the plug wiggles; only while the panel is open.
    var moving = false

    var body: some View {
        HStack(spacing: 0) {
            if reading.powered {
                box("Power in", Words.watts(flow.fromCharger), symbol: "powerplug.fill", part: .charger, id: "riverCharger",
                    wiggle: moving && flow.fromCharger >= 0.5)
                    .frame(width: 112)
                Streams(toMac: flow.toMac, toBattery: max(0, flow.toBattery), moving: moving).frame(width: 40, height: 90)
                VStack(spacing: 6) {
                    box("Mac uses", Words.watts(flow.toMac), symbol: "laptopcomputer", part: .chargerSoft, id: "riverMac")
                    box("Mac battery", flow.batteryRests ? "resting" : Words.signedWatts(flow.toBattery),
                        symbol: Self.macBattery, part: .chargerSoft, id: "riverBattery")
                }
            } else {
                box("Mac battery", Words.signedWatts(flow.toBattery), symbol: Self.macBattery, part: .chargerSoft, id: "riverBattery")
                Streams(toMac: flow.toMac, toBattery: 0, single: true, moving: moving).frame(width: 40, height: 42)
                box("Mac uses", Words.watts(flow.toMac), symbol: "laptopcomputer", part: .chargerSoft, id: "riverMac")
            }
        }
        .accessibilityIdentifier("river")
    }

    /// The Mac's own battery (0.7): a battery with a small Mac inside, so it never reads as a power bank.
    static let macBattery = "macBattery"

    private func box(_ name: String, _ figure: String, symbol: String, part: Part, id: String, wiggle: Bool = false) -> some View {
        HStack(spacing: 6) {
            Group {
                if symbol == Self.macBattery {
                    MacBatterySign().frame(width: 38, height: 26)
                } else {
                    Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).frame(width: 30)
                        .symbolEffect(.wiggle.byLayer, options: .repeat(.periodic(delay: 2.0)), isActive: wiggle)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.caption.weight(.medium))
                Text(figure).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 42)
        .background(part.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    /// The streams between the boxes: the more watts, the wider.
    private struct Streams: View {
        let toMac: Double
        let toBattery: Double
        var single = false
        var moving = false

        private func width(_ watts: Double) -> CGFloat { watts < 0.5 ? 0 : min(12, max(2.5, CGFloat(watts) / 8)) }

        var body: some View {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !moving)) { timeline in
                river(timeline.date.timeIntervalSinceReferenceDate)
            }
            .accessibilityHidden(true)
        }

        /// The streams, with small sparks of current running along them: the more watts, the faster.
        private func river(_ time: Double) -> some View {
            Canvas { context, size in
                let left = CGPoint(x: 0, y: size.height / 2)
                func stream(to y: CGFloat, watts: Double, part: Part) {
                    let w = width(watts)
                    guard w > 0 else { return }
                    var path = Path()
                    path.move(to: left)
                    path.addCurve(to: CGPoint(x: size.width, y: y), control1: CGPoint(x: size.width * 0.55, y: left.y),
                                  control2: CGPoint(x: size.width * 0.45, y: y))
                    context.stroke(path, with: .color(part.fill), style: StrokeStyle(lineWidth: w, lineCap: .butt))
                    // The current: short bright dashes moving from left to right.
                    let speed = 18 + min(watts, 100) * 0.9
                    let phase = moving ? -CGFloat((time * speed).truncatingRemainder(dividingBy: 14)) : 0
                    context.stroke(path, with: .color(.white.opacity(0.75)),
                                   style: StrokeStyle(lineWidth: max(1.2, w * 0.45), lineCap: .round, dash: [3, 11], dashPhase: phase))
                }
                if single {
                    stream(to: size.height / 2, watts: toMac, part: .chargerSoft)
                } else {
                    stream(to: 21, watts: toMac, part: .chargerSoft)
                    stream(to: size.height - 21, watts: toBattery, part: .chargerSoft)
                }
            }
        }
    }
}

/// The level inside a battery: the outline, a fill as high as the level, the figure and, while charging, a bolt.
struct LevelBattery: View {
    let level: Int
    let charging: Bool
    let scheme: ColorScheme

    var plugged = false
    /// How full: green above 40 %, yellow 20 to 40 %, red under 20 % — the same rule as the mark in the menu bar.
    static func part(level: Int, plugged: Bool) -> Part { .forLevel(level) }

    var body: some View {
        let part = Self.part(level: level, plugged: plugged)
        HStack(spacing: 1.5) {
            HStack(spacing: 2) {
                Text(Words.percent(level)).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).fixedSize()
                if charging { Image(systemName: "bolt.fill").font(.system(size: 12, weight: .bold)) }
            }
            .foregroundStyle(part.words(scheme))
            .padding(.horizontal, 7).padding(.vertical, 1)
            .fixedSize()
            .background {
                GeometryReader { box in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(part.fill.opacity(scheme == .dark ? 0.45 : 0.25))
                        .frame(width: max(0, (box.size.width - 5) * CGFloat(min(100, max(0, level))) / 100))
                        .padding(2.5)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(part.fill, lineWidth: 2))
            RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(part.fill).frame(width: 3.5, height: 10)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("levelNow")
    }
}

/// The cells of the battery as bars side by side, each as high as its volts (3.0 V empty, 4.35 V full).
struct CellBars: View {
    let volts: [Double]

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(volts.enumerated()), id: \.offset) { _, volt in
                let share = min(1, max(0.08, (volt - 3.0) / 1.35))
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 2).strokeBorder(.white, lineWidth: 1.5)
                    RoundedRectangle(cornerRadius: 1).fill(.white).frame(height: 24 * share).padding(2.5)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
