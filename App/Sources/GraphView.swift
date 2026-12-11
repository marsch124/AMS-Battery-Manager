import BatteryCore
import SwiftUI

/// The colour of each graph: the same as its part everywhere else.
extension GraphKind {
    var part: Part {
        switch self {
        case .level, .battery: return .battery
        case .charger: return .charger
        case .mac: return .mac
        case .temperature: return .heat
        }
    }
    var symbol: String {
        switch self {
        case .level: return "battery.75percent"
        case .battery: return "bolt.fill"
        case .charger: return "powerplug.fill"
        case .mac: return "laptopcomputer"
        case .temperature: return "thermometer.medium"
        }
    }
}

/// One graph line, drawn from pieces (a gap where the Mac slept).
struct GraphLineShape: View {
    let pieces: [[GraphLine.Point]]
    let start: Double
    let end: Double
    let low: Double
    let high: Double
    let color: Color
    var lineWidth: CGFloat = 1.8

    var body: some View {
        Canvas { context, size in
            guard end > start, high > low else { return }
            func point(_ p: GraphLine.Point) -> CGPoint {
                CGPoint(x: CGFloat((p.t - start) / (end - start)) * size.width,
                        y: size.height - CGFloat((p.value - low) / (high - low)) * size.height)
            }
            for piece in pieces {
                guard let first = piece.first else { continue }
                var path = Path()
                path.move(to: point(first))
                for p in piece.dropFirst() { path.addLine(to: point(p)) }
                if piece.count == 1 { path.addLine(to: CGPoint(x: point(first).x + 1, y: point(first).y)) }
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// The small graph in the panel: one figure over the last day.
struct SmallGraph: View {
    let samples: [Sample]
    let now: Double
    var kind: GraphKind = .level
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let start = now - GraphSpan.day.seconds
        let pieces = GraphLine.pieces(samples, kind: kind, span: .day, now: now, width: 150)
        let scale = GraphLine.scale(kind: kind, values: pieces.flatMap { $0 }.map(\.value))
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: kind.symbol).font(.caption.weight(.semibold))
                Text("\(kind.title), last day").font(.caption.weight(.semibold))
                Spacer()
                Text("\(kind.words(scale.low)) to \(kind.words(scale.high))").font(.caption).foregroundStyle(.secondary)
            }
            .foregroundStyle(kind.part.words(scheme))
            if pieces.isEmpty {
                Text("The line grows as the readings come in, one a minute.").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            } else {
                ZStack {
                    // A faint line every 6 hours, the same marks as in "Graphs and week".
                    GeometryReader { geo in
                        Path { p in
                            for t in Marks.moments(start: start, end: now, span: .day) {
                                let x = CGFloat((t - start) / (now - start)) * geo.size.width
                                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: geo.size.height))
                            }
                        }
                        .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
                    }
                    GraphLineShape(pieces: pieces, start: start, end: now, low: scale.low, high: scale.high,
                                   color: kind.part.words(scheme))
                }
                .frame(height: 40)
                TimeMarks(start: start, end: now, span: .day)
                    .frame(height: 12)
                    .accessibilityIdentifier("smallGraphTimes")
            }
        }
        .padding(6)
        .background(kind.part.pale(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.title), last day")
        .accessibilityIdentifier("smallGraph")
    }
}

// MARK: The graph window

/// The graph window: a span, three graphs on one time axis, a read-out for the moment you point at, the week in
/// figures and the health history.
struct GraphWindow: View {
    @ObservedObject var model: AppModel
    var close: () -> Void = {}
    @State private var span: GraphSpan
    @State private var pointTime: Double?
    @Environment(\.colorScheme) private var scheme

    /// `startSpan` and `pointAt` (seconds since 1970) let pictures show a fixed state.
    init(model: AppModel, close: @escaping () -> Void = {}, startSpan: GraphSpan = .day, pointAt: Double? = nil) {
        self.model = model
        self.close = close
        _span = State(initialValue: startSpan)
        _pointTime = State(initialValue: pointAt)
    }

    private var start: Double { model.now - span.seconds }
    private var shown: [Sample] { model.history.since(start).filter { $0.t <= model.now } }
    /// The reading at the pointed-at moment, if one is near enough.
    private var pointed: Sample? {
        guard let pointTime else { return nil }
        return GraphLine.nearest(shown, to: pointTime, within: max(600, span.seconds / 150))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            spanPick
            pointRow
            levelGraph
            powerGraph
            temperatureGraph
            TimeMarks(start: start, end: model.now, span: span)
                .frame(height: 14).padding(.leading, 50).padding(.trailing, 6)
            weekCard
            healthCard
            WordButton(title: "Done", symbol: "checkmark", part: .pages, id: "graphDone", action: close)
        }
        .padding(10)
        .frame(width: 560)
    }

    // MARK: Span and read-out

    private var spanPick: some View {
        HStack(spacing: 6) {
            ForEach(GraphSpan.allCases, id: \.self) { each in
                WordButton(title: each.title, symbol: each == .hour ? "clock" : each == .day ? "sun.max" : "calendar",
                           part: .pages, filled: each == span, id: "span" + each.rawValue.capitalized) {
                    span = each
                    pointTime = nil
                }
            }
        }
    }

    private var pointRow: some View {
        HStack(spacing: 8) {
            if let sample = pointed {
                Text(Clock.dayWords(sample.t, now: model.now)).font(.callout.weight(.semibold)).foregroundStyle(.primary)
                figure("Level", GraphKind.level.words(Double(sample.level)), .battery)
                figure("Power in", Words.watts(sample.charger), .charger)
                figure("Mac uses", Words.watts(sample.mac), .mac)
                figure("Mac battery", Words.signedWatts(sample.battery), .battery)
                if sample.temp > 0 { figure("Temp", Words.degrees(sample.temp), .heat) }
            } else if pointTime != nil {
                Text("No reading at that moment: the Mac was asleep.").font(.callout).foregroundStyle(Part.note.words(scheme))
            } else {
                Image(systemName: "cursorarrow.motionlines").foregroundStyle(.secondary)
                Text("Move the pointer over a graph to read that moment.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .background(Part.pages.pale(scheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pointRow")
    }

    private func figure(_ name: String, _ value: String, _ part: Part) -> some View {
        HStack(spacing: 3) {
            Text(name).font(.caption)
            Text(value).font(.callout.weight(.semibold))
        }
        .foregroundStyle(part.words(scheme))
    }

    // MARK: The three graphs

    private var levelGraph: some View {
        let pieces = GraphLine.pieces(shown, kind: .level, span: span, now: model.now)
        // Your level as you set it, also while a fill-up has the Mac's own limit at 100 for a while.
        let holdLine: Double? = model.hold.supported && model.steering.holdOn ? Double(model.steering.level) : nil
        return GraphBlock(title: "Level", symbol: GraphKind.level.symbol, part: .battery, id: "graphLevel",
                          low: 0, high: 100, lowWords: "0 %", highWords: "100 %",
                          start: start, end: model.now, span: span, pointTime: $pointTime, pointed: pointed, empty: pieces.isEmpty) {
            ZStack {
                if let holdLine {
                    HLine(low: 0, high: 100, at: holdLine).stroke(Part.level.words(scheme), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                GraphLineShape(pieces: pieces, start: start, end: model.now, low: 0, high: 100, color: Part.battery.words(scheme))
            }
        } legend: {
            if let holdLine { Key(color: Part.level.words(scheme), words: "Your level \(Int(holdLine)) %", dashed: true) }
        } pointMarks: { sample in
            [(Double(sample.level), Part.battery)]
        }
    }

    private var powerGraph: some View {
        let kinds: [GraphKind] = [.charger, .mac, .battery]
        let all = kinds.map { GraphLine.pieces(shown, kind: $0, span: span, now: model.now) }
        let values = all.flatMap { $0.flatMap { $0 } }.map(\.value)
        let high = max(20, (values.max() ?? 20) * 1.1)
        let low = min(0, (values.min() ?? 0) * 1.1)
        return GraphBlock(title: "Power", symbol: "bolt.fill", part: .charger, id: "graphPower",
                          low: low, high: high, lowWords: Words.signedWatts(low), highWords: Words.watts(high),
                          start: start, end: model.now, span: span, pointTime: $pointTime, pointed: pointed,
                          empty: values.isEmpty) {
            ZStack {
                HLine(low: low, high: high, at: 0).stroke(Color.secondary.opacity(0.6), lineWidth: 0.8)
                ForEach(Array(kinds.enumerated()), id: \.offset) { index, kind in
                    GraphLineShape(pieces: all[index], start: start, end: model.now, low: low, high: high,
                                   color: kind.part.words(scheme))
                }
            }
        } legend: {
            Key(color: Part.charger.words(scheme), words: "Power in")
            Key(color: Part.mac.words(scheme), words: "Mac uses")
            Key(color: Part.battery.words(scheme), words: "Mac battery in (+) and out (\u{2212})")
            Key(color: Color.secondary, words: "Zero")
        } pointMarks: { sample in
            [(sample.charger, .charger), (sample.mac, .mac), (sample.battery, .battery)]
        }
    }

    private var temperatureGraph: some View {
        let pieces = GraphLine.pieces(shown, kind: .temperature, span: span, now: model.now)
        let scale = GraphLine.scale(kind: .temperature, values: pieces.flatMap { $0 }.map(\.value))
        return GraphBlock(title: "Temperature", symbol: GraphKind.temperature.symbol, part: .heat, id: "graphTemperature",
                          low: scale.low, high: scale.high, lowWords: Words.degrees(scale.low), highWords: Words.degrees(scale.high),
                          start: start, end: model.now, span: span, pointTime: $pointTime, pointed: pointed, empty: pieces.isEmpty) {
            ZStack {
                HLine(low: scale.low, high: scale.high, at: Heat.warmFrom)
                    .stroke(Part.note.words(scheme), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                HLine(low: scale.low, high: scale.high, at: Heat.hotFrom)
                    .stroke(Part.harm.words(scheme), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                GraphLineShape(pieces: pieces, start: start, end: model.now, low: scale.low, high: scale.high,
                               color: Part.heat.words(scheme))
            }
        } legend: {
            Key(color: Part.note.words(scheme), words: "Warm from \(Int(Heat.warmFrom))°", dashed: true)
            Key(color: Part.harm.words(scheme), words: "Hot from \(Int(Heat.hotFrom))°", dashed: true)
        } pointMarks: { sample in
            sample.temp > 0 ? [(sample.temp, .heat)] : []
        }
    }

    // MARK: This week in figures

    private var weekCard: some View {
        let week = WeekFigures.figures(model.history.samples, now: model.now)
        let full = model.reading?.wattHoursFull ?? 0
        let batteries = full > 0 ? week.wattHoursOut / full : 0
        let tiles: [(String, String, String, Part)] = [
            ("clock", Words.hours(week.hoursSeen), "Mac awake", .pages),
            ("battery.50percent", Words.hours(week.hoursOnBattery), "On the battery", .battery),
            ("gauge.high", Words.hours(week.hoursAbove80), "Above 80 %", .level),
            ("thermometer.medium", Words.hours(week.hoursWarm), "Warm (\(Int(Heat.warmFrom))°+)", .note),
            ("thermometer.high", Words.hours(week.hoursHot), "Hot (\(Int(Heat.hotFrom))°+)", .harm),
            ("arrow.down.to.line", week.lowest.map { Words.percent($0) } ?? "None", "Lowest level", .battery),
            ("arrow.up.to.line.compact", week.highest.map { Words.percent($0) } ?? "None", "Highest level", .battery),
            ("bolt.fill", "\(Int(week.wattHoursOut.rounded())) Wh", batteries > 0 ? String(format: "Used, %.1f batteries", batteries) : "Taken from the battery", .mac),
        ]
        return VStack(alignment: .leading, spacing: 6) {
            Label("This week in figures", systemImage: "calendar").font(.caption.weight(.semibold))
                .foregroundStyle(Part.pages.words(scheme))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: 4), spacing: 6) {
                ForEach(tiles.indices, id: \.self) { i in
                    HStack(spacing: 5) {
                        Badge(symbol: tiles[i].0, part: tiles[i].3, size: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(tiles[i].1).font(.callout.weight(.semibold)).foregroundStyle(tiles[i].3.words(scheme)).lineLimit(1)
                            Text(tiles[i].2).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(5)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .background(tiles[i].3.pale(scheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .padding(6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weekFigures")
    }

    // MARK: Health history

    private var healthCard: some View {
        let days = model.days
        let percents = days.map(\.percent)
        let low = (percents.min() ?? 80).rounded(.down) - 1
        let high = (percents.max() ?? 100).rounded(.up) + 1
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "heart.text.square.fill").font(.caption.weight(.semibold))
                Text("Health history").font(.caption.weight(.semibold))
                Spacer()
                if let last = days.last {
                    Text("Full capacity now \(Int(last.percent.rounded())) % of new").font(.caption)
                }
            }
            .foregroundStyle(Part.health.words(scheme))
            if days.count < 2 {
                Text("Only \(days.count) day\(days.count == 1 ? "" : "s") kept so far. The line starts with the second day.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .trailing) {
                        Text("\(Int(high)) %"); Spacer(); Text("\(Int(low)) %")
                    }
                    .font(.caption2).foregroundStyle(.secondary).frame(width: 36, height: 44)
                    HealthLine(values: percents, low: low, high: high, color: Part.health.words(scheme))
                        .frame(height: 44)
                }
                Text("Full capacity in % of new, over the last \(days.count) days kept.").font(.caption2).foregroundStyle(.secondary)
                Text(Health.words(Health.forecast(days))).font(.caption).foregroundStyle(.primary)
            }
            Label("This list is also kept in iCloud Drive, in the folder \u{201C}AMS Battery Manager\u{201D}.", systemImage: "icloud")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Part.health.pale(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("healthHistory")
    }
}

// MARK: Pieces of the window

/// The health line: one value a day, evenly spaced.
private struct HealthLine: View {
    let values: [Double]
    let low: Double
    let high: Double
    let color: Color
    var body: some View {
        Canvas { context, size in
            guard values.count > 1, high > low else { return }
            var path = Path()
            for (i, v) in values.enumerated() {
                let point = CGPoint(x: CGFloat(i) / CGFloat(values.count - 1) * size.width,
                                    y: size.height - CGFloat((v - low) / (high - low)) * size.height)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }
}

/// One horizontal line across a plot, at a value.
private struct HLine: Shape {
    let low: Double
    let high: Double
    let at: Double
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard high > low, at >= low, at <= high else { return path }
        let y = rect.height - CGFloat((at - low) / (high - low)) * rect.height
        path.move(to: CGPoint(x: 0, y: y))
        path.addLine(to: CGPoint(x: rect.width, y: y))
        return path
    }
}

/// A small legend entry: a short line in the figure's colour, then its words.
private struct Key: View {
    let color: Color
    let words: String
    var dashed = false
    var body: some View {
        HStack(spacing: 3) {
            Path { p in p.move(to: CGPoint(x: 0, y: 1)); p.addLine(to: CGPoint(x: 12, y: 1)) }
                .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: dashed ? [3, 2] : []))
                .frame(width: 12, height: 2)
            Text(words).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// Where the time marks stand under the last graph: round hours for a day, days for a week, quarters for an hour.
private enum Marks {
    static func moments(start: Double, end: Double, span: GraphSpan) -> [Double] {
        let zone = Double(TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: end)))
        let step: Double = span == .hour ? 900 : span == .day ? 6 * 3600 : 86400
        var t = ((start + zone) / step).rounded(.up) * step - zone
        var out: [Double] = []
        while t <= end { out.append(t); t += step }
        return out
    }
    private static let weekday: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEE"; return f
    }()
    static func words(_ t: Double, span: GraphSpan) -> String {
        span == .week ? weekday.string(from: Date(timeIntervalSince1970: t)) : Clock.words(t)
    }
}

private struct TimeMarks: View {
    let start: Double
    let end: Double
    let span: GraphSpan
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(Marks.moments(start: start, end: end, span: span), id: \.self) { t in
                    let x = CGFloat((t - start) / (end - start)) * geo.size.width
                    Text(Marks.words(t, span: span)).font(.caption2).foregroundStyle(.secondary).fixedSize()
                        .position(x: min(max(x, 14), geo.size.width - 14), y: 7)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One graph with its title, scale words, grid, pointer line and legend. The content draws the lines.
private struct GraphBlock<Content: View, Legend: View>: View {
    let title: String
    let symbol: String
    let part: Part
    let id: String
    let low: Double
    let high: Double
    let lowWords: String
    let highWords: String
    let start: Double
    let end: Double
    let span: GraphSpan
    @Binding var pointTime: Double?
    let pointed: Sample?
    let empty: Bool
    let content: Content
    let legend: Legend
    let pointMarks: (Sample) -> [(Double, Part)]
    @Environment(\.colorScheme) private var scheme

    init(title: String, symbol: String, part: Part, id: String, low: Double, high: Double, lowWords: String, highWords: String,
         start: Double, end: Double, span: GraphSpan, pointTime: Binding<Double?>, pointed: Sample?, empty: Bool,
         @ViewBuilder content: () -> Content, @ViewBuilder legend: () -> Legend,
         pointMarks: @escaping (Sample) -> [(Double, Part)]) {
        self.title = title; self.symbol = symbol; self.part = part; self.id = id
        self.low = low; self.high = high; self.lowWords = lowWords; self.highWords = highWords
        self.start = start; self.end = end; self.span = span
        _pointTime = pointTime; self.pointed = pointed; self.empty = empty
        self.content = content(); self.legend = legend(); self.pointMarks = pointMarks
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: symbol).font(.caption.weight(.semibold))
                    Text(title).font(.caption.weight(.semibold))
                }
                .foregroundStyle(part.words(scheme))
                Spacer(minLength: 4)
                legend
            }
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(highWords); Spacer(minLength: 0); Text(lowWords)
                }
                .font(.caption2).foregroundStyle(.secondary).frame(width: 40, height: 64)
                plot
            }
        }
        .padding(6)
        .background(part.pale(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }

    private var plot: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.04))
                Path { p in
                    for t in Marks.moments(start: start, end: end, span: span) {
                        let x = CGFloat((t - start) / (end - start)) * geo.size.width
                        p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: geo.size.height))
                    }
                }
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                content
                if empty {
                    Text("The line grows as the readings come in, one a minute.").font(.caption).foregroundStyle(.secondary)
                }
                if let sample = pointed {
                    let x = CGFloat((sample.t - start) / (end - start)) * geo.size.width
                    Path { p in p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: geo.size.height)) }
                        .stroke(Color.primary.opacity(0.5), lineWidth: 1)
                    ForEach(Array(pointMarks(sample).enumerated()), id: \.offset) { _, mark in
                        if high > low, mark.0 >= low, mark.0 <= high {
                            Circle().fill(mark.1.words(scheme)).frame(width: 6, height: 6)
                                .position(x: x, y: geo.size.height - CGFloat((mark.0 - low) / (high - low)) * geo.size.height)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let place):
                    pointTime = start + Double(min(max(place.x / geo.size.width, 0), 1)) * (end - start)
                case .ended:
                    pointTime = nil
                }
            }
        }
        .frame(height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
