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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            coachLine
            if let reading = model.reading {
                RiverView(flow: model.flow, reading: reading)
                levelRow(reading)
                holdCard(reading)
                tiles(reading)
                rows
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
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(Words.percent(reading.level)).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Part.battery.words(scheme)).accessibilityIdentifier("levelNow")
            Text(TimeLeft.words(model.left)).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                .accessibilityIdentifier("timeLeft")
            Spacer(minLength: 0)
            if let low = reading.lowToday, let high = reading.highToday {
                Text("Today \(low) to \(high) %").font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("todayRange")
            }
        }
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
            Tile(symbol: "heart.fill", part: .health, value: Words.percent(percent), label: "Health",
                 detail: "\(Words.count(reading.rounds)) of \(Words.count(reading.roundsMadeFor)) rounds", id: "tileHealth")
                .help(Health.words(percent: percent, rounds: reading.rounds, madeFor: reading.roundsMadeFor) + " " + Health.words(Health.forecast(model.days)))
            Tile(symbol: "thermometer.medium", part: .heat, value: reading.temperature.map { Words.degrees($0) } ?? "–", label: "Temperature",
                 detail: Heat.word(heat), id: "tileHeat")
                .help("The battery's own temperature. From 30° it counts as warm, from 35° as hot.")
            Tile(symbol: "square.split.2x1.fill", part: .cells, value: Cells.word(cells), label: "\(reading.cells.count) cells",
                 detail: reading.cells.isEmpty ? "no word" : reading.cells.map { String(format: "%.2f", $0) }.joined(separator: " · ") + " V", id: "tileCells")
                .help("The cells inside the battery should stand at nearly the same volts.")
            Tile(symbol: "powerplug.fill", part: .charger, value: reading.charger.map { "\($0.watts) W" } ?? "–",
                 label: reading.charger == nil ? "Charger" : "at most", detail: ChargerCheck.word(model.chargerVerdict), id: "tileCharger")
                .help((reading.charger.map { "\($0.name): " } ?? "") + "what the charger can give at most, and whether that is enough for this Mac.")
        }
    }

    // MARK: Rows

    private var rows: some View {
        VStack(alignment: .leading, spacing: 4) {
            row(symbol: "flame.fill", part: .mac, name: "Hungriest app", value: model.hungriest ?? "Nothing stands out", id: "rowHungriest")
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

    private func row(symbol: String, part: Part, name: String, value: String, low: Bool = false, id: String) -> some View {
        HStack(spacing: 7) {
            Badge(symbol: symbol, part: part, size: 26)
            Text(name).font(.callout).lineLimit(1)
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
    let value: String
    let label: String
    let detail: String
    let id: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).frame(width: 30)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Text(label).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                }
                Text(detail).font(.caption).opacity(0.9).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(part.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}

/// The power river: what the charger gives, and where it goes — the Mac and the battery. On battery it runs
/// from the battery to the Mac.
struct RiverView: View {
    let flow: Flow
    let reading: Reading

    var body: some View {
        HStack(spacing: 0) {
            if reading.plugged {
                box("Charger", Words.watts(flow.fromCharger), symbol: "powerplug.fill", part: .charger, id: "riverCharger")
                    .frame(width: 112)
                Streams(toMac: flow.toMac, toBattery: max(0, flow.toBattery)).frame(width: 40, height: 90)
                VStack(spacing: 6) {
                    box("Mac", Words.watts(flow.toMac), symbol: "laptopcomputer", part: .mac, id: "riverMac")
                    box("Battery", flow.batteryRests ? "resting" : Words.signedWatts(flow.toBattery),
                        symbol: flow.toBattery >= 1 ? "battery.100percent.bolt" : "battery.75percent", part: .battery, id: "riverBattery")
                }
            } else {
                box("Battery", Words.signedWatts(flow.toBattery), symbol: "battery.75percent", part: .battery, id: "riverBattery")
                Streams(toMac: flow.toMac, toBattery: 0, single: true).frame(width: 40, height: 42)
                box("Mac", Words.watts(flow.toMac), symbol: "laptopcomputer", part: .mac, id: "riverMac")
            }
        }
        .accessibilityIdentifier("river")
    }

    private func box(_ name: String, _ figure: String, symbol: String, part: Part, id: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).frame(width: 30)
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

        private func width(_ watts: Double) -> CGFloat { watts < 0.5 ? 0 : min(12, max(2.5, CGFloat(watts) / 8)) }

        var body: some View {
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
                }
                if single {
                    stream(to: size.height / 2, watts: toMac, part: .battery)
                } else {
                    stream(to: 21, watts: toMac, part: .mac)
                    stream(to: size.height - 21, watts: toBattery, part: .battery)
                }
            }
            .accessibilityHidden(true)
        }
    }
}
