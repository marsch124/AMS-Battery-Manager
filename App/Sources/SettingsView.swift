import AppKit
import BatteryCore
import SwiftUI

/// Settings, How it works and What's new in one window. Switches act at once; Done only closes.
struct SettingsView: View {
    enum Tab: String, CaseIterable { case settings, guide, news }
    @ObservedObject var model: AppModel
    var close: () -> Void = {}
    /// False lays the whole tab out at full height (for pictures).
    var scrolls = true
    var startTab: Tab = .settings

    @Environment(\.colorScheme) private var scheme
    @State private var tab: Tab = .settings
    @State private var started = false
    @State private var openAtLogin = UserDefaults.standard.bool(forKey: LoginItem.wantedKey)
    @State private var splashOn = SplashController.wanted
    @State private var splashPlugOn = SplashController.wantedOnPlug
    @State private var splashUnplugOn = SplashController.wantedOnUnplug
    @State private var splashLowOn = SplashController.wantedOnLow
    /// The weekday being edited (1 = Sunday … 7 = Saturday) and its draft time in minutes.
    @State private var editingDay: Int?
    @State private var draft = 7 * 60
    @State private var enlarged: NSImage?

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 8) {
                tabs
                content
                footer
            }
            .padding(10)
            if let enlarged { enlargedView(enlarged) }
        }
        .frame(width: 520)
        .focusEffectDisabled()
        .onAppear {
            guard !started else { return }
            started = true
            tab = startTab
        }
    }

    // MARK: Tabs and foot

    private var tabs: some View {
        HStack(spacing: 6) {
            tabButton(.settings, "Settings", "gearshape.fill", id: "tabSettings")
            tabButton(.guide, "How it works", "questionmark.circle.fill", id: "tabGuide")
            tabButton(.news, "What\u{2019}s new", "sparkles", id: "tabNews")
        }
    }

    private func tabButton(_ value: Tab, _ title: String, _ symbol: String, id: String) -> some View {
        WordButton(title: title, symbol: symbol, part: .pages, filled: tab == value, id: id) { tab = value }
            .accessibilityAddTraits(tab == value ? .isSelected : [])
    }

    @ViewBuilder private var content: some View {
        if scrolls {
            ScrollView {
                page.padding(.trailing, 2)
            }
            .frame(height: 560)
        } else {
            page
        }
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case .settings: settingsPage
        case .guide: guidePage
        case .news: newsPage
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            AppTile(size: 20)
            Text("AMS Battery Manager \(AppInfo.version) (\(AppInfo.build))").font(.callout).foregroundStyle(.secondary)
                .accessibilityIdentifier("settingsVersion")
            Spacer(minLength: 8)
            WordButton(title: "Done", symbol: "checkmark", part: .pages, id: "settingsDone", action: close)
                .frame(width: 140)
        }
    }

    // MARK: Pieces

    private func card<Content: View>(_ part: Part, _ symbol: String, _ title: String, id: String,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Badge(symbol: symbol, part: part, size: 28)
                Text(title).font(.headline).foregroundStyle(part.words(scheme))
                Spacer(minLength: 0)
            }
            content()
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(part.pale(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func switchRow(_ part: Part, _ symbol: String, _ title: String, _ words: String?, isOn: Binding<Bool>, id: String,
                           enabled: Bool = true) -> some View {
        HStack(alignment: .center, spacing: 7) {
            Badge(symbol: symbol, part: part, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium))
                if let words { line(words) }
            }
            Spacer(minLength: 6)
            Button { isOn.wrappedValue.toggle() } label: {
                Capsule().fill(isOn.wrappedValue ? part.fill : Color.gray.opacity(0.45)).frame(width: 40, height: 22)
                    .overlay(alignment: isOn.wrappedValue ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 18, height: 18).padding(2).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    }
                    .animation(.easeOut(duration: 0.12), value: isOn.wrappedValue)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isOn.wrappedValue ? "on" : "off")
            .accessibilityAddTraits(.isToggle)
            .accessibilityIdentifier(id).disabled(!enabled)
        }
    }

    /// Small coloured pick buttons of equal width.
    private func pick(_ title: String, chosen: Bool, part: Part, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(chosen ? Color.white : part.words(scheme))
                .frame(maxWidth: .infinity, minHeight: 26)
                .background(chosen ? part.fill : part.pale(scheme), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: Settings tab

    private var settingsPage: some View {
        VStack(alignment: .leading, spacing: 8) {
            generalCard
            levelCard
            weekCard
            truthCard
            noticesCard
            lowPowerCard
            graphCard
            healthCard
        }
    }

    private var generalCard: some View {
        card(.pages, "gearshape.fill", "General", id: "cardGeneral") {
            switchRow(.pages, "power", "Open at login",
                      "The app comes back with the Mac, and again if it ever stops by itself.",
                      isOn: Binding(get: { openAtLogin }, set: { wanted in openAtLogin = wanted; LoginItem.set(wanted) }),
                      id: "openAtLoginToggle")
            switchRow(.pages, "battery.100percent", "Start screen",
                      "When the app starts, a very large battery shows your level for a few seconds.",
                      isOn: Binding(get: { splashOn }, set: { splashOn = $0; UserDefaults.standard.set($0, forKey: SplashController.key) }),
                      id: "splashToggle")
            switchRow(.pages, "powerplug.fill", "Big battery when you plug in",
                      "The same screen, with the power river, shows each time you plug in a charger or power bank.",
                      isOn: Binding(get: { splashPlugOn }, set: { splashPlugOn = $0; UserDefaults.standard.set($0, forKey: SplashController.plugKey) }),
                      id: "splashPlugToggle")
            switchRow(.pages, "powerplug", "Big battery when you unplug",
                      "The same screen shows each time you pull out the cable.",
                      isOn: Binding(get: { splashUnplugOn }, set: { splashUnplugOn = $0; UserDefaults.standard.set($0, forKey: SplashController.unplugKey) }),
                      id: "splashUnplugToggle")
            switchRow(.pages, "battery.25percent", "Big battery under 20 %",
                      "The same screen shows once when the level drops under 20 % on battery.",
                      isOn: Binding(get: { splashLowOn }, set: { splashLowOn = $0; UserDefaults.standard.set($0, forKey: SplashController.lowKey) }),
                      id: "splashLowToggle")
        }
    }

    private var levelCard: some View {
        let part = Part.level
        return card(part, "lock.fill", "Your level", id: "cardLevel") {
            if model.hold.supported {
                switchRow(part, "lock.fill", "Hold my level", "The Mac stops charging at your level and keeps it, also while it sleeps.",
                          isOn: Binding(get: { model.steering.holdOn }, set: { model.setHold(on: $0) }), id: "holdToggle")
                HStack(spacing: 4) {
                    Text("Level").font(.callout).foregroundStyle(part.words(scheme)).frame(width: 44, alignment: .leading)
                    ForEach(Hold.levels.filter { $0 < 100 }, id: \.self) { level in
                        pick("\(level) %", chosen: model.steering.holdOn && model.steering.level == level, part: part, id: "level\(level)") {
                            model.setLevel(level)
                        }
                    }
                }
                .disabled(!model.steering.holdOn).opacity(model.steering.holdOn ? 1 : 0.45)
            } else {
                HStack(spacing: 7) {
                    Badge(symbol: "lock.slash.fill", part: part, size: 26)
                    Text("This Mac has no charge limit to hold a level (it needs macOS 26.4 or later).")
                        .font(.callout).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("noLimitLine")
                }
            }
            switchRow(.heat, "thermometer.high", "Heat guard",
                      "Pauses a fill-up while the battery is \(Int(Heat.hotFrom))\u{00B0} or warmer and carries on under \(Int(Heat.cooledBelow))\u{00B0}.",
                      isOn: Binding(get: { model.steering.heatGuard }, set: { model.steering.heatGuard = $0 }), id: "heatGuardToggle")
            if let trouble = model.limitTrouble {
                Text(trouble).font(.caption).foregroundStyle(Part.note.words(scheme)).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("limitTrouble")
            }
        }
    }

    // MARK: Full by, week plan

    /// Weekdays in the calendar's own order (1 = Sunday … 7 = Saturday).
    private var weekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    /// The truth run: what it is, the last one, and Start or Stop.
    private var truthCard: some View {
        let part = Part.level
        return card(part, "arrow.trianglehead.2.clockwise.rotate.90", "Truth run", id: "cardTruth") {
            line("One full round, so the battery\u{2019}s own count of what it holds stays honest: charge to 100 %, stay plugged in for an hour, use the Mac on battery down to \(TruthRun.lowEnd) %, then charge to 100 % again. About a day; every three months is enough.")
            HStack(spacing: 7) {
                Badge(symbol: "checkmark.seal.fill", part: part, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    if let last = model.steering.truthLast {
                        Text("Last one: \(Clock.dayWords(last.at, now: model.now))").font(.callout.weight(.medium))
                        line("Health \(last.before) % before, \(last.after) % after.")
                    } else {
                        Text("Last one: none yet").font(.callout.weight(.medium))
                    }
                    if let run = model.steering.truth {
                        line("On now: step \(run.stage.number) of 4, \(run.stage.title.lowercased()).")
                    } else if model.truthDue {
                        line("A truth run is due.")
                    }
                }
                Spacer(minLength: 6)
                if model.steering.truth != nil {
                    WordButton(title: "Stop", symbol: "stop.fill", part: part, filled: false, id: "truthStopSettings") { model.stopTruthRun() }
                        .frame(width: 110)
                } else {
                    WordButton(title: "Start now", symbol: "play.fill", part: part, filled: true, id: "truthStartSettings") { model.startTruthRun() }
                        .frame(width: 110)
                }
            }
        }
    }

    private var weekCard: some View {
        let part = Part.level
        return card(part, "calendar", "Full by, week plan", id: "cardWeek") {
            line("On these days the Mac fills to 100 % so it is full at that time, then goes back to your level.")
            VStack(spacing: 3) {
                ForEach(weekdays, id: \.self) { day in
                    weekRow(day, part: part)
                }
            }
        }
    }

    private func weekRow(_ day: Int, part: Part) -> some View {
        let minutes = model.steering.weekly[day]
        let name = Calendar.current.weekdaySymbols[day - 1]
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Badge(symbol: minutes == nil ? "moon.zzz.fill" : "clock.fill", part: part, size: 24)
                Text(name).font(.callout.weight(.medium)).frame(width: 96, alignment: .leading)
                Text(minutes.map { "Full by " + Words.timeOfDay(minutes: $0) } ?? "Off").font(.callout.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(minutes == nil ? Color.secondary : part.words(scheme))
                    .accessibilityIdentifier("weekTime\(day)")
                Spacer(minLength: 4)
                WordButton(title: "Change", symbol: "pencil", part: part, filled: false, id: "weekChange\(day)") {
                    if editingDay == day { editingDay = nil } else { editingDay = day; draft = minutes ?? 7 * 60 }
                }
                .frame(width: 96)
            }
            if editingDay == day { weekEditor(day, part: part, has: minutes != nil) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weekRow\(day)")
    }

    private func weekEditor(_ day: Int, part: Part, has: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                stepButton("\u{2212}15 min", part: part, id: "weekEarlier") { draft = (draft - 15 + 1440) % 1440 }
                Text(Words.timeOfDay(minutes: draft)).font(.title3.weight(.bold)).monospacedDigit()
                    .frame(maxWidth: .infinity).accessibilityIdentifier("weekDraft")
                stepButton("+15 min", part: part, id: "weekLater") { draft = (draft + 15) % 1440 }
            }
            HStack(spacing: 4) {
                WordButton(title: "Cancel", symbol: "xmark", part: part, filled: false, id: "weekCancel") { editingDay = nil }
                if has {
                    WordButton(title: "Remove", symbol: "minus.circle", part: part, filled: false, id: "weekRemove") {
                        model.setWeekly(weekday: day, minutes: nil); editingDay = nil
                    }
                }
                WordButton(title: "Save", symbol: "checkmark", part: part, filled: true, id: "weekSave") {
                    model.setWeekly(weekday: day, minutes: draft); editingDay = nil
                }
            }
        }
        .padding(.leading, 31)
        .accessibilityIdentifier("weekEditor")
    }

    private func stepButton(_ title: String, part: Part, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                .frame(width: 72, height: 26)
                .background(part.fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier(id)
    }

    // MARK: The rest

    private func noticeSymbol(_ kind: Notice.Kind) -> String {
        switch kind {
        case .low: return "battery.25percent"
        case .reached: return "checkmark.circle.fill"
        case .stopped: return "bolt.slash.fill"
        case .weakCharger: return "powerplug.fill"
        case .hot: return "thermometer.high"
        case .otherLow: return "headphones"
        case .truthStep: return "arrow.trianglehead.2.clockwise.rotate.90"
        }
    }

    private var noticesCard: some View {
        card(.note, "bell.fill", "Notices", id: "cardNotices") {
            ForEach(Notice.Kind.allCases, id: \.self) { kind in
                switchRow(.note, noticeSymbol(kind), kind.title, kind.explains,
                          isOn: Binding(get: { model.noticesOn.contains(kind) }, set: { on in
                              if on { model.noticesOn.insert(kind); model.askForNotes() } else { model.noticesOn.remove(kind) }
                          }), id: "notice-\(kind.rawValue)")
            }
        }
    }

    private var lowPowerCard: some View {
        let part = Part.battery
        return card(part, "checkmark.shield.fill", "With the small helper", id: "cardLowPower") {
            switchRow(part, "leaf.fill", "Low Power Mode by itself",
                      "Switch Low Power Mode on at \(LowPowerRule.level) % on battery, and off again at the plug.",
                      isOn: $model.autoLowPower, id: "autoLowPowerToggle")
            switchRow(part, "light.beacon.max.fill", "Charger light tells your level",
                      "The light on the MagSafe cable: amber while filling, green once your level is reached. Unplugged, or with this off, the Mac decides again.",
                      isOn: $model.chargerLight, id: "chargerLightToggle")
            if model.helperInstalled {
                HStack(spacing: 4) {
                    Badge(symbol: "checkmark.shield.fill", part: part, size: 26)
                    Text(model.helperOld ? "Helper: an older one" : "Helper: added").font(.callout.weight(.medium)).accessibilityIdentifier("helperState")
                    if model.helperOld {
                        WordButton(title: "Update helper\u{2026}", symbol: "arrow.triangle.2.circlepath", part: part, filled: true,
                                   id: "updateHelperButton") { model.allowHelper() }
                            .frame(width: 150)
                    }
                    Spacer(minLength: 4)
                    WordButton(title: model.helperWorking ? "Waiting\u{2026}" : "Remove helper", symbol: "minus.circle", part: part,
                               filled: false, id: "removeHelperButton") { model.removeHelper() }
                        .frame(width: 150)
                }
            } else {
                HStack(spacing: 4) {
                    Badge(symbol: "shield.fill", part: part, size: 26)
                    Text("Helper: not added").font(.callout.weight(.medium)).accessibilityIdentifier("helperState")
                    Spacer(minLength: 4)
                    WordButton(title: model.helperWorking ? "Waiting\u{2026}" : "Allow\u{2026}", symbol: "checkmark.shield", part: part,
                               filled: true, id: "allowHelperButton") { model.allowHelper() }
                        .frame(width: 150)
                }
                line("The Mac asks for your Mac password once. The helper can only switch Low Power Mode and wake the Mac for \u{201C}Full by\u{201D}.")
            }
            if let trouble = model.limitTrouble {
                Text(trouble).font(.caption).foregroundStyle(Part.note.words(scheme)).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("helperTrouble")
            }
        }
    }

    private func graphPart(_ kind: GraphKind) -> Part {
        switch kind {
        case .level, .battery: return .battery
        case .charger: return .charger
        case .mac: return .mac
        case .temperature: return .heat
        }
    }

    private var graphCard: some View {
        card(.pages, "chart.xyaxis.line", "Small graph in the panel", id: "cardGraph") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(GraphKind.allCases, id: \.self) { kind in
                    pick(kind.title, chosen: model.smallGraph == kind, part: graphPart(kind), id: "graph-\(kind.rawValue)") {
                        model.smallGraph = kind
                    }
                }
            }
        }
    }

    private var healthCard: some View {
        card(.health, "heart.fill", "Health history", id: "cardHealth") {
            line("Your health history is kept on this Mac and, once a day, in iCloud Drive in the folder \u{201C}AMS Battery Manager\u{201D}.")
        }
    }

    // MARK: How it works

    private var guidePage: some View {
        VStack(alignment: .leading, spacing: 8) {
            Link(destination: URL(string: "https://claude.ai/artifact/BTVTH5Q28BonrpULUD3GHY")!) {
                Text("Course: learn it with a practice screen").font(.callout.weight(.semibold))
                    .foregroundStyle(Part.pages.words(scheme))
            }
            .accessibilityIdentifier("guide-course")
            ForEach(Guide.parts) { part in guidePart(part) }
            signsCard
        }
    }

    private func picture(_ name: String) -> NSImage? {
        Bundle.main.image(forResource: NSImage.Name("\(name)-\(scheme == .dark ? "night" : "day")"))
    }

    private func guidePart(_ item: GuidePart) -> some View {
        card(item.part, item.symbol, item.title, id: "guide-\(item.title)") {
            if let name = item.picture, let image = picture(name) {
                Button { enlarged = image } label: {
                    // The pictures are kept at twice their size; shown at most as large as the real screen.
                    let wide = image.size.width / 2, tall = image.size.height / 2
                    let scale = min(1, 480 / wide, 430 / tall)
                    Image(nsImage: image).resizable().frame(width: wide * scale, height: tall * scale)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Show the picture bigger")
                .accessibilityIdentifier("picture-\(name)")
            }
            VStack(alignment: .leading, spacing: 3) {
                ForEach(item.lines) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let number = entry.number {
                            Text("\(number)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 18, height: 18).background(item.part.fill, in: Circle())
                        } else {
                            Circle().fill(item.part.words(scheme)).frame(width: 5, height: 5).offset(y: -2).frame(width: 18)
                        }
                        Text(entry.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private var signsCard: some View {
        card(.pages, "signpost.right.fill", "Signs in this app", id: "guide-signs") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Guide.signs) { sign in
                    HStack(spacing: 8) {
                        signLook(sign.look).frame(width: 34, height: 22)
                        Text(sign.name).font(.callout.weight(.semibold)).frame(width: 96, alignment: .leading)
                        Text(sign.meaning).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    @ViewBuilder private func signLook(_ look: SignLook) -> some View {
        switch look {
        case .dot(let part):
            Circle().fill(part.fill).frame(width: 16, height: 16)
        case .symbol(let name, let part) where name == RiverView.macBattery:
            MacBatterySign(size: 11).foregroundStyle(part.words(scheme)).frame(width: 22)
        case .symbol(let name, let part):
            Image(systemName: name).font(.system(size: 14, weight: .semibold)).foregroundStyle(part.words(scheme)).frame(width: 18)
        case .mark(let mark):
            // The mark sits on a piece of menu bar, as it does on the screen.
            Image(nsImage: Self.settled(StatusItemController.image(mark), dark: scheme == .dark))
                .padding(.horizontal, 2)
                .background(scheme == .dark ? Color(white: 0.2) : Color(white: 0.88), in: RoundedRectangle(cornerRadius: 4))
        }
    }

    /// The menu bar picture picks its colours when drawn; this draws it once, as day or as night.
    private static func settled(_ image: NSImage, dark: Bool) -> NSImage {
        let out = NSImage(size: image.size)
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * 4),
                                             pixelsHigh: Int(image.size.height * 4), bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                             bytesPerRow: 0, bitsPerPixel: 0) else { return }
            rep.size = image.size
            guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            image.draw(in: NSRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()
            out.addRepresentation(rep)
        }
        return out
    }

    private func enlargedView(_ image: NSImage) -> some View {
        ZStack {
            Color.black.opacity(0.55).onTapGesture { enlarged = nil }
            VStack(spacing: 8) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                WordButton(title: "Close", symbol: "xmark", part: .pages, id: "pictureClose") { enlarged = nil }
                    .frame(width: 140)
            }
            .padding(14)
        }
    }

    // MARK: What's new

    private var newsPage: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Guide.news) { entry in
                card(.pages, "sparkles", "\(entry.version) \u{2014} \(entry.date)", id: "news-\(entry.version)") {
                    ForEach(entry.groups) { group in
                        Text(group.title).font(.callout.weight(.bold)).foregroundStyle(Part.battery.words(scheme))
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(group.items.enumerated()), id: \.offset) { _, text in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Circle().fill(Part.battery.words(scheme)).frame(width: 5, height: 5).offset(y: -2).frame(width: 10)
                                    Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
