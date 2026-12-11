import AppKit
import BatteryCore
import Combine
import Darwin
import IOKit.ps
import UserNotifications

/// Everything the app knows and does: reads the battery, keeps the Mac's charge limit where you want it,
/// keeps the readings, and sends the notices.
final class AppModel: ObservableObject {
    // MARK: What the screens show

    @Published var reading: Reading?
    @Published var flow = Flow(Reading())
    @Published var hold = Hold(supported: false, limit: 100)
    @Published var phase: Steering.Phase = .holding
    @Published var coach = Coach(tone: .fine, text: "Reading the battery…")
    @Published var left: TimeLeft.Answer = .none
    @Published var chargerVerdict: ChargerCheck.Verdict = .none
    @Published var mark = Mark(fill: 0.5, sign: .none, tint: .green)
    @Published var hungriest: String?
    /// The three hungriest apps right now with the Mac's energy figure, most first.
    @Published var hungryList: [HungryApp] = []
    @Published var others: [OtherBattery] = []
    @Published var history = History()
    @Published var days: [Health.Day] = []
    @Published var lowPowerOn = false
    @Published var helperInstalled = false
    @Published var helperWorking = false
    /// A few words when the Mac did not take a new level.
    @Published var limitTrouble: String?
    @Published var now: Double = Date().timeIntervalSince1970
    /// The big battery screen is up (0.6): the river on it is live, so read as often as with the panel open.
    @Published var splashOpen = false { didSet { if live, splashOpen != oldValue { retime(); if splashOpen { tick() } } } }
    @Published var panelOpen = false { didSet { if live, panelOpen != oldValue { retime(); if panelOpen { tick(); lookAtApps() } } } }

    // MARK: What you set

    @Published var steering = Steering() { didSet { if live, steering != oldValue { save(steering, key: Keys.steering) } } }
    @Published var noticesOn: Set<Notice.Kind> = Set(Notice.Kind.allCases) {
        didSet { if live { UserDefaults.standard.set(noticesOn.map(\.rawValue).sorted(), forKey: Keys.notices) } }
    }
    @Published var autoLowPower = false { didSet { if live { UserDefaults.standard.set(autoLowPower, forKey: Keys.autoLowPower) } } }
    /// The light on the charger cable tells your level (needs the helper, version 2).
    @Published var chargerLight = true {
        didSet {
            guard live, chargerLight != oldValue else { return }
            UserDefaults.standard.set(chargerLight, forKey: "chargerLight")
            if !chargerLight { giveLightBack() } else { lightSent = nil; tick() }
        }
    }
    /// The code last sent to the light, nil = not known.
    private var lightSent: UInt8?
    private var lightBusy = false
    private var lightRetryAfter = 0.0
    @Published var smallGraph: GraphKind = .level { didSet { if live { UserDefaults.standard.set(smallGraph.rawValue, forKey: Keys.smallGraph) } } }

    private enum Keys {
        static let steering = "steering", notices = "noticesOn", autoLowPower = "autoLowPower", memory = "noticeMemory"
        static let weSwitchedLowPower = "weSwitchedLowPower", smallGraph = "smallGraph", askedNotes = "askedForNotes"
        static let confirmed = "limitConfirmed"
    }

    /// False for pictures and for the checks that only read: nothing is saved, set or sent.
    let live: Bool
    private let limit = ChargeLimit()
    private let helper = HelperClient()
    private var timer: Timer?
    private var memory = NoticeMemory()
    private var lastHoldRead = 0.0
    private var lastSetAsk = 0.0
    /// The level the app last asked the Mac for; a different level later means you changed it in System Settings.
    /// The limit the Mac confirmed after the app last set it without trouble (kept between starts).
    /// Only against this can a change made in System Settings be told from the app's own doing.
    private var confirmed: Int? {
        didSet { if live, confirmed != oldValue { UserDefaults.standard.set(confirmed, forKey: Keys.confirmed) } }
    }
    private var limitRetryAfter = 0.0
    private var lowPowerBusy = false
    private var lowPowerRetryAfter = 0.0
    private var wakeRetryAfter = 0.0
    /// The helper on this Mac is older than the one inside the app.
    @Published var helperOld = false
    /// The helper's version has been asked; until then nothing is sent to the light.
    private var helperChecked = false
    /// A truth run is due (none on now).
    @Published var truthDue = false
    /// Notices of the truth run waiting to be sent this tick.
    private var truthNotices: [Notice] = []
    private var lastHistorySave = 0.0
    private var lastAppsLook = 0.0
    private var lastOthersLook = 0.0
    private var wakeScheduledFor: Double?
    private var lookingAtApps = false
    private var lookingAtOthers = false
    private var bag = Set<AnyCancellable>()

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/AMS Battery Manager")
    }
    static var historyFile: URL { folder.appendingPathComponent("readings.json") }
    static var daysFile: URL { folder.appendingPathComponent("health-history.json") }
    /// The health history also lives in iCloud Drive, so it outlives this Mac's disk.
    static var cloudDaysFile: URL {
        let name = (Host.current().localizedName ?? "Mac").replacingOccurrences(of: "/", with: "-")
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/AMS Battery Manager/Health history – \(name).json")
    }

    init(live: Bool = true, readOnly: Bool = false) {
        self.live = live && !readOnly
        guard live else { return }
        let store = UserDefaults.standard
        if let kept: Steering = load(Keys.steering) { steering = kept }
        if let kinds = store.stringArray(forKey: Keys.notices) {
            // A kind of notice that came with a newer version starts switched on.
            let known = Set(store.stringArray(forKey: "noticeKindsKnown") ?? ["low", "reached", "stopped", "weakCharger", "hot", "otherLow"])
            let fresh = Notice.Kind.allCases.filter { !known.contains($0.rawValue) }
            noticesOn = Set(kinds.compactMap(Notice.Kind.init(rawValue:))).union(fresh)
        }
        store.set(Notice.Kind.allCases.map(\.rawValue), forKey: "noticeKindsKnown")
        autoLowPower = store.bool(forKey: Keys.autoLowPower)
        chargerLight = store.object(forKey: "chargerLight") as? Bool ?? true
        smallGraph = store.string(forKey: Keys.smallGraph).flatMap(GraphKind.init(rawValue:)) ?? .level
        if let kept: NoticeMemory = load(Keys.memory) { memory = kept }
        history = Self.keptHistory() ?? History()
        days = Self.keptDays()
        helperInstalled = HelperInstaller.installed
        hold = limit.readAndWait()
        guard !readOnly else { tick(); return }
        confirmed = store.object(forKey: Keys.confirmed) as? Int
        // The very first start: a level already chosen in System Settings is taken as your level, not overwritten.
        if store.data(forKey: Keys.steering) == nil, confirmed == nil, hold.supported, hold.limit < 100 {
            var plan = steering
            plan.level = hold.limit
            steering = plan
            confirmed = hold.limit
            // Written by hand: inside the start-up nothing is saved by itself.
            save(steering, key: Keys.steering)
            store.set(hold.limit, forKey: Keys.confirmed)
            Diary.note("First start: the Mac already holds \(hold.limit) %; taken as your level")
        }
        if helperInstalled {
            helper.version { [weak self] found in
                guard let self, let found else { return }
                self.helperOld = found != HelperInfo.version
                self.helperChecked = true
                if self.helperOld { Diary.note("The helper on this Mac is version \(found), the app carries \(HelperInfo.version)") }
            }
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(powerStateChanged),
                                               name: .NSProcessInfoPowerStateDidChange, object: nil)
        watchPowerSource()
        tick()
        retime()
    }

    /// The Mac tells the app the moment the charger goes in or out (0.6.1), so the big battery screen comes at once
    /// instead of at the next 15-second look.
    private func watchPowerSource() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let model = Unmanaged<AppModel>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { model.powerSourceChanged() }
        }, me)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }
    private var lastSourceTick = 0.0
    private func powerSourceChanged() {
        // The Mac sends several of these in a row; one look per half second is enough.
        let wall = Date().timeIntervalSince1970
        guard wall - lastSourceTick > 0.5 else { return }
        lastSourceTick = wall
        tick()
    }

    // MARK: Keeping things

    private func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
    static func keptHistory() -> History? {
        (try? Data(contentsOf: historyFile)).flatMap { try? JSONDecoder().decode(History.self, from: $0) }
    }
    static func keptDays() -> [Health.Day] {
        var all: [Health.Day] = []
        // This Mac's copy and the iCloud copy are joined day by day.
        for file in [daysFile, cloudDaysFile] {
            guard let data = try? Data(contentsOf: file), let days = try? JSONDecoder().decode([Health.Day].self, from: data) else { continue }
            for day in days where !all.contains(where: { $0.day == day.day }) { all.append(day) }
        }
        return all.sorted { $0.day < $1.day }
    }
    private func saveHistory() {
        guard live else { return }
        lastHistorySave = now
        let copy = history
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(copy) { try? data.write(to: Self.historyFile, options: .atomic) }
        }
    }
    private func recordDay(_ reading: Reading) {
        guard live, reading.whenNew > 0, reading.fullToday > 0 else { return }
        let today = Health.Day(day: Clock.day(now), full: reading.fullToday, whenNew: reading.whenNew, rounds: reading.rounds, mac: reading.macHealth)
        guard days.last != today else { return }
        let isNewDay = days.last?.day != today.day
        Health.record(&days, today: today)
        let copy = days
        DispatchQueue.global(qos: .utility).async {
            guard let data = try? JSONEncoder().encode(copy) else { return }
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? data.write(to: Self.daysFile, options: .atomic)
            // iCloud gets the list once a day, not with every small change.
            guard isNewDay || !FileManager.default.fileExists(atPath: Self.cloudDaysFile.path) else { return }
            try? FileManager.default.createDirectory(at: Self.cloudDaysFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: Self.cloudDaysFile, options: .atomic)
        }
    }

    // MARK: The clock

    /// Every 2 seconds while the panel is open (the river is live), every 15 otherwise.
    private func retime() {
        timer?.invalidate()
        let quick = panelOpen || splashOpen
        let fresh = Timer(timeInterval: quick ? 2 : 15, repeats: true) { [weak self] _ in self?.tick() }
        fresh.tolerance = quick ? 0.3 : 3
        RunLoop.main.add(fresh, forMode: .common)
        timer = fresh
    }
    @objc private func woke() { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.tick() } }
    @objc private func powerStateChanged() {
        DispatchQueue.main.async { [weak self] in self?.lowPowerOn = ProcessInfo.processInfo.isLowPowerModeEnabled }
    }

    /// One look at everything.
    func tick() {
        let wall = Date().timeIntervalSince1970
        now = wall
        guard let list = BatteryReader.list(), var reading = Reading.parse(list) else {
            self.reading = nil
            coach = Coach(tone: .note, text: "This Mac has no battery to read.")
            return
        }
        reading.macHealth = macHealth
        if wall - macHealthAsked >= 3600 { lookAtMacHealth(wall) }
        self.reading = reading
        flow = Flow(reading)
        lowPowerOn = ProcessInfo.processInfo.isLowPowerModeEnabled
        if history.add(Sample(t: wall, reading: reading)) {
            recordDay(reading)
            if wall - lastHistorySave >= 300 { saveHistory() }
        }
        let steady = TimeLeft.steadyBattery(samples: history.samples, now: wall, plugged: reading.plugged)
        // How long 0 W has come in, in a row. The first reading of a run counts as already lasting.
        if reading.noPower { if noPowerSince == nil { noPowerSince = sawFirstReading ? wall : wall - ChargerCheck.noPowerAfter } } else { noPowerSince = nil }
        sawFirstReading = true
        chargerVerdict = ChargerCheck.verdict(reading, steadyBattery: steady, noPowerFor: noPowerSince.map { wall - $0 })

        // Your level, fill up once, full by: what should the Mac's limit be now?
        var plan = steering
        let watts = FillTime.typicalWatts(charger: reading.charger, learned: nil)
        let minutes = FillTime.minutes(from: reading.level, to: 100, wattHoursFull: reading.wattHoursFull, watts: watts)
        let stageBefore = steering.truth?.stage
        let decision = plan.decide(reading: reading, now: wall, calendar: .current, minutesToFill: minutes)
        if plan != steering { steering = plan }
        truthNotices = []
        if let done = plan.truthJustDone {
            Diary.note("Truth run finished: health \(done.before) % before, \(done.after) % after")
            truthNotices.append(Notice(kind: .truthStep, text: "Truth run done. Health \(done.before) % before, \(done.after) % now. Your level counts again."))
        } else if let stage = plan.truth?.stage, stage != stageBefore, stageBefore != nil {
            Diary.note("Truth run: step \(stage.number) of 4, \(stage.title)")
            if stage == .drain {
                let text = reading.plugged ? "Step 3 of 4: unplug now and use the Mac on battery down to \(TruthRun.lowEnd) %."
                                           : "Step 3 of 4: keep using the Mac on battery down to \(TruthRun.lowEnd) %."
                truthNotices.append(Notice(kind: .truthStep, text: text))
            }
            if stage == .refill { truthNotices.append(Notice(kind: .truthStep, text: "Step 4 of 4: plug in now and charge to 100 % again.")) }
        } else if stageBefore != nil, plan.truth == nil, plan.truthJustDone == nil {
            Diary.note("Truth run given up after a week")
            truthNotices.append(Notice(kind: .truthStep, text: "Truth run given up: not finished within a week. Your level counts again; start a new one whenever you like."))
        }
        truthDue = plan.truth == nil && TruthRun.due(last: plan.truthLast, firstSeen: plan.firstSeen, now: wall)
        if phase != decision.phase {
            phase = decision.phase
            if live { Diary.note("Now: \(Self.words(decision.phase)), limit wanted \(decision.limit) %") }
        }
        keepLimit(decision.limit)

        left = TimeLeft.answer(reading, steady: steady, target: hold.supported ? hold.limit : 100)
        coach = Coach.line(reading: reading, hold: hold, phase: phase, charger: chargerVerdict, left: left, clock: Clock.words,
                           truth: steering.truth, truthDue: truthDue)
        let fresh = Mark(reading: reading, hold: hold)
        if fresh != mark { mark = fresh }
        guard live else { return }
        sendNotices(reading)
        keepLowPower(reading)
        keepLight(reading)
        keepWake()
        if panelOpen ? wall - lastAppsLook >= 20 : wall - lastAppsLook >= 120 { lookAtApps() }
        if wall - lastOthersLook >= 300 { lookAtOthers() }
    }

    private static func words(_ phase: Steering.Phase) -> String {
        switch phase {
        case .off: return "hold is off"
        case .holding: return "holding your level"
        case .fillOnce: return "filling up once"
        case .fullByWaiting(let deadline, let start): return "full by \(Clock.words(deadline)), filling from \(Clock.words(start))"
        case .fullByFilling(let deadline): return "filling to be full by \(Clock.words(deadline))"
        case .heatPause: return "fill paused for heat"
        case .truthRun(let stage): return "truth run, step \(stage.number) of 4 (\(stage.title))"
        }
    }

    // MARK: The charge limit

    /// Reads the Mac's limit now and then, and asks for the wanted one when it differs.
    private func keepLimit(_ wanted: Int) {
        guard live else { return }
        if now - lastHoldRead >= (panelOpen ? 6 : 30) {
            lastHoldRead = now
            limit.read { [weak self] fresh in self?.took(fresh, wanted: wanted) }
        }
        guard hold.supported, hold.limit != wanted, now - lastSetAsk >= 20, now >= limitRetryAfter else { return }
        // The Mac had confirmed exactly this level, and now says another one while the app was simply holding:
        // it was changed in System Settings, and that is your new level.
        if let confirmed, confirmed == wanted, phase == .holding || phase == .off {
            adopt(hold.limit)
            return
        }
        lastSetAsk = now
        let before = hold.limit
        limit.set(wanted) { [weak self] after, trouble in
            guard let self else { return }
            self.hold = after
            self.limitTrouble = trouble
            // Taken: remembered. Not taken: nothing is assumed, and the next try waits five minutes.
            self.confirmed = trouble == nil ? after.limit : nil
            if trouble != nil { self.limitRetryAfter = self.now + 300 }
            Diary.note("Charge limit \(before) % → asked for \(wanted) %, the Mac now says \(after.limit) %" + (trouble.map { " (\($0))" } ?? ""))
            if let reading = self.reading { self.mark = Mark(reading: reading, hold: after) }
        }
    }

    private func took(_ fresh: Hold, wanted: Int) {
        guard fresh != hold else { return }
        hold = fresh
        if let reading { mark = Mark(reading: reading, hold: fresh) }
    }

    /// The level was changed in System Settings: the app follows instead of fighting it.
    private func adopt(_ level: Int) {
        Diary.note("The charge limit was changed outside the app to \(level) %; taking it as your level")
        confirmed = level
        var plan = steering
        if level >= 100 { plan.holdOn = false } else { plan.holdOn = true; plan.level = level }
        steering = plan
    }

    // MARK: What the panel's buttons do

    func setHold(on: Bool) {
        var plan = steering
        plan.holdOn = on
        steering = plan
        lastSetAsk = 0; limitRetryAfter = 0
        tick()
    }
    func setLevel(_ level: Int) {
        var plan = steering
        plan.holdOn = true
        plan.level = Hold.nearest(min(level, 95))
        steering = plan
        lastSetAsk = 0; limitRetryAfter = 0
        tick()
    }
    var fillingOnce: Bool { steering.fillOnceSince != nil }
    func toggleFillOnce() {
        var plan = steering
        if plan.fillOnceSince == nil { plan.fillOnceSince = now; plan.fillSawCharger = false } else { plan.fillOnceSince = nil }
        steering = plan
        lastSetAsk = 0; limitRetryAfter = 0
        tick()
    }
    /// "Full by" once: the next time the clock shows these minutes after midnight (at least half an hour from now).
    func setFullByOnce(minutes: Int?) {
        var plan = steering
        if let minutes {
            let calendar = Calendar.current
            let midnight = calendar.startOfDay(for: Date(timeIntervalSince1970: now))
            var moment = (calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: midnight) ?? midnight).timeIntervalSince1970
            if moment < now + 1800 { moment = (calendar.date(byAdding: .day, value: 1, to: Date(timeIntervalSince1970: moment)) ?? Date()).timeIntervalSince1970 }
            plan.fullByOnce = moment
            plan.doneFullBy = nil
        } else {
            // Cancel: the one-off time goes; a weekly time that is due now is skipped this once.
            if plan.fullByOnce == nil, let due = plan.deadline(now: now, calendar: .current) { plan.doneFullBy = due }
            plan.fullByOnce = nil
        }
        plan.fillSawCharger = false
        steering = plan
        lastSetAsk = 0; limitRetryAfter = 0
        tick()
    }
    func setWeekly(weekday: Int, minutes: Int?) {
        var plan = steering
        plan.weekly[weekday] = minutes
        steering = plan
        tick()
    }
    /// The truth run: one full round so the battery's count stays honest. Start and Stop.
    func startTruthRun() {
        guard let reading else { return }
        var plan = steering
        plan.truth = TruthRun(now: now, healthBefore: Health.percent(reading))
        plan.fillOnceSince = nil
        steering = plan
        lastSetAsk = 0; limitRetryAfter = 0
        Diary.note("Truth run started at \(Words.percent(reading.level)), health \(Health.percent(reading)) %")
        tick()
    }
    func stopTruthRun() {
        var plan = steering
        plan.truth = nil
        steering = plan
        lastSetAsk = 0; limitRetryAfter = 0
        Diary.note("Truth run stopped by hand")
        tick()
    }
    /// The "full by" moment that counts now, if any.
    var fullByMoment: Double? { steering.holdOn ? steering.deadline(now: now, calendar: .current) : nil }

    // MARK: Notices

    private func sendNotices(_ reading: Reading) {
        var fresh = memory
        var due = NoticeRules.step(&fresh, reading: reading, hold: hold, phase: phase, charger: chargerVerdict, now: now, on: noticesOn)
        due += NoticeRules.others(&fresh, batteries: others, now: now, on: noticesOn)
        due += truthNotices.filter { noticesOn.contains($0.kind) }
        if fresh != memory { memory = fresh; save(fresh, key: Keys.memory) }
        for notice in due {
            Diary.note("Notice: \(notice.kind.title) — \(notice.text)")
            let content = UNMutableNotificationContent()
            content.title = notice.kind.title
            content.body = notice.text
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "battery-\(UUID().uuidString)", content: content, trigger: nil))
        }
    }

    /// Asks the Mac once whether the app may send notices.
    func askForNotes() {
        guard live, !UserDefaults.standard.bool(forKey: Keys.askedNotes) else { return }
        UserDefaults.standard.set(true, forKey: Keys.askedNotes)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: Low Power by itself, and the wake for "full by" (both need the small helper)

    private func keepLowPower(_ reading: Reading) {
        guard helperInstalled else { return }
        var weSwitched = UserDefaults.standard.bool(forKey: Keys.weSwitchedLowPower)
        let before = weSwitched
        let action = LowPowerRule.step(auto: autoLowPower, reading: reading, isOn: lowPowerOn, weSwitched: &weSwitched)
        guard action != .none else {
            if weSwitched != before { UserDefaults.standard.set(weSwitched, forKey: Keys.weSwitchedLowPower) }
            return
        }
        guard !lowPowerBusy, now >= lowPowerRetryAfter else { return }
        lowPowerBusy = true
        let on = action == .switchOn
        let after = weSwitched
        helper.setLowPowerOnBattery(on) { [weak self] fine, text in
            Diary.note("Low Power Mode on battery \(on ? "on" : "off") at \(Words.percent(reading.level)): " + (fine ? "done" : "did not work (\(text))"))
            guard let self else { return }
            self.lowPowerBusy = false
            // Remembered only once the helper has really done it; otherwise tried again in five minutes.
            if fine { UserDefaults.standard.set(after, forKey: Keys.weSwitchedLowPower) } else { self.lowPowerRetryAfter = self.now + 300 }
        }
    }

    /// The charger light: amber while filling, green once your level is reached, the Mac's own when unplugged.
    /// Sent only when it changes; a light the Mac changed itself (on a new plug-in) is sent again.
    private func keepLight(_ reading: Reading) {
        guard chargerLight, helperInstalled, helperChecked, !helperOld, !lightBusy, now >= lightRetryAfter else { return }
        let reached = hold.holding(reading) || reading.full || (reading.plugged && !reading.charging && reading.level >= hold.limit - Hold.slack)
        let wanted = ChargerLight.code(plugged: reading.plugged, charging: reading.charging, levelReached: reached,
                                       hot: Heat.level(reading.temperature) == .hot)
        if wasPluggedForLight != reading.plugged { wasPluggedForLight = reading.plugged; if reading.plugged { lightSent = nil } }
        guard wanted != lightSent else { return }
        lightBusy = true
        helper.setChargerLight(wanted) { [weak self] fine, text in
            guard let self else { return }
            self.lightBusy = false
            if fine { self.lightSent = wanted } else { self.lightRetryAfter = self.now + 300 }
            Diary.note("Charger light \(wanted): " + (fine ? "set" : "did not work (\(text))"))
        }
    }
    private var wasPluggedForLight: Bool?
    private var noPowerSince: Double?
    private var sawFirstReading = false

    /// The Mac decides the light again: when the switch goes off, and when the app quits.
    private func giveLightBack(wait: Bool = false) {
        guard helperInstalled, !helperOld, lightSent != ChargerLight.system || wait else { return }
        var answered = false
        helper.setChargerLight(ChargerLight.system) { [weak self] fine, _ in
            answered = true
            if fine { self?.lightSent = ChargerLight.system }
        }
        // On quit: let the answer arrive (it comes on the main thread), at most 2 seconds.
        let until = Date().addingTimeInterval(2)
        while wait, !answered, Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }

    /// A Mac asleep cannot begin a fill: the helper wakes it at the right moment.
    private func keepWake() {
        guard helperInstalled else { return }
        if case .fullByWaiting(_, let start) = phase {
            guard start - now > 90, now >= wakeRetryAfter, wakeScheduledFor.map({ abs($0 - start) > 120 }) ?? true else { return }
            wakeScheduledFor = start
            helper.scheduleWake(Date(timeIntervalSince1970: start + 10)) { [weak self] fine, text in
                Diary.note("Wake for the fill at \(Clock.words(start)): " + (fine ? "set" : "did not work (\(text))"))
                guard let self, !fine else { return }
                self.wakeScheduledFor = nil
                self.wakeRetryAfter = self.now + 300
            }
        } else if wakeScheduledFor != nil {
            wakeScheduledFor = nil
            helper.cancelWake()
        }
    }

    func allowHelper() {
        guard live, !helperWorking else { return }
        helperWorking = true
        HelperInstaller.install { [weak self] outcome in
            guard let self else { return }
            self.helperWorking = false
            self.helper.reset()
            self.helperInstalled = HelperInstaller.installed
            if outcome == .done { self.helperOld = false }
            if case .failed(let why) = outcome { self.limitTrouble = "The helper could not be added: \(why)" }
        }
    }
    func removeHelper() {
        guard live, !helperWorking else { return }
        helperWorking = true
        helper.cancelWake { [weak self] _, _ in
            HelperInstaller.remove { [weak self] _ in
                guard let self else { return }
                self.helperWorking = false
                self.helper.reset()
                self.helperInstalled = HelperInstaller.installed
            }
            _ = self
        }
    }

    // MARK: The Mac's own health figure

    /// The Mac's "Maximum Capacity", asked once an hour (it changes at most once a day).
    private var macHealth: Int?
    private var macHealthAsked = 0.0

    private func lookAtMacHealth(_ wall: Double) {
        macHealthAsked = wall
        DispatchQueue.global(qos: .utility).async {
            let found = Self.run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"])
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                .flatMap(MacHealth.parse)
            DispatchQueue.main.async {
                guard let found, found != self.macHealth else { return }
                self.macHealth = found
                Diary.note("The Mac's own health figure: \(found) %")
                self.tick()
            }
        }
    }

    // MARK: The hungriest app, the other batteries

    private static func run(_ tool: String, _ arguments: [String]) -> Data? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = arguments
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        // A tool that hangs is stopped after 20 seconds, so a look never stays "in progress" for good.
        let guardTimer = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: guardTimer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guardTimer.cancel()
        return data
    }

    /// The path of a running program, from the Mac itself.
    private static func path(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    /// The app that uses the most energy right now, as the coach would name it; nil when nothing stands out.
    static func hungriestNow() -> (pick: String?, list: [HungryApp]) {
        guard let data = run("/usr/bin/top", ["-l", "2", "-s", "1", "-n", "20", "-o", "power", "-stats", "pid,power"]),
              let text = String(data: data, encoding: .utf8) else { return (nil, []) }
        let rows = Hungriest.parse(top: text).compactMap { row in
            path(of: row.pid).map { (name: Hungriest.appName(path: $0), energy: row.energy) }
        }
        return (Hungriest.pick(rows), Hungriest.top(rows).map { HungryApp(name: $0.name, energy: $0.energy) })
    }

    func lookAtApps() {
        guard live, !lookingAtApps else { return }
        lookingAtApps = true
        lastAppsLook = now
        DispatchQueue.global(qos: .utility).async {
            let found = Self.hungriestNow()
            DispatchQueue.main.async {
                self.lookingAtApps = false
                if self.hungriest != found.pick { self.hungriest = found.pick }
                if self.hungryList != found.list { self.hungryList = found.list }
            }
        }
    }

    static func othersNow() -> [OtherBattery] {
        guard let data = run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"]),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return OtherBattery.parse(bluetooth: json)
    }

    func lookAtOthers() {
        guard live, !lookingAtOthers else { return }
        lookingAtOthers = true
        lastOthersLook = now
        DispatchQueue.global(qos: .utility).async {
            let found = Self.othersNow()
            DispatchQueue.main.async {
                self.lookingAtOthers = false
                if self.others != found { self.others = found }
            }
        }
    }

    // MARK: Leaving

    /// Quit: the readings are written down. The charge limit stays as it is — the Mac itself keeps holding it.
    func quitting() {
        guard live else { return }
        timer?.invalidate()
        if let data = try? JSONEncoder().encode(history) {
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? data.write(to: Self.historyFile, options: .atomic)
        }
        // A fill to 100 % needs the app to end it. Without the app the Mac goes back to your level;
        // the fill carries on when the app is opened again.
        var filling = false
        switch phase {
        case .fillOnce, .fullByFilling, .truthRun: filling = true
        default: break
        }
        if filling, steering.holdOn, hold.supported, hold.limit != steering.level {
            let (after, trouble) = limit.setAndWait(steering.level)
            hold = after
            confirmed = trouble == nil ? after.limit : nil
            Diary.note("Quit during a fill; charge limit back to \(after.limit) %" + (trouble.map { " (\($0))" } ?? ""))
        }
        if chargerLight, lightSent != ChargerLight.system || lightBusy { giveLightBack(wait: true) }
        Diary.note("Quit; the Mac's charge limit stays at \(hold.limit) %")
        Diary.finish()
    }

    // MARK: For checks and pictures

    /// Everything the app reads, as plain lines. Changes nothing.
    func readout() -> String {
        guard let reading else { return "no battery to read" }
        var lines = ["level \(Words.percent(reading.level)) · \(reading.plugged ? "plugged in" : "on battery") · \(reading.charging ? "charging" : "not charging")"]
        lines.append("river: charger \(Words.watts(flow.fromCharger)) · Mac \(Words.watts(flow.toMac)) · battery \(Words.signedWatts(flow.toBattery))")
        lines.append("charge limit: " + (hold.supported ? "\(hold.limit) %" : "this Mac has none") + " · your level \(steering.level) % · hold \(steering.holdOn ? "on" : "off")")
        lines.append("time: \(TimeLeft.words(left))")
        lines.append("health \(Health.percent(reading)) % · rounds \(reading.rounds) of \(reading.roundsMadeFor) · \(Health.words(Health.forecast(days)))")
        lines.append("temperature " + (reading.temperature.map { Words.degrees($0) } ?? "no word") + " · cells " + reading.cells.map { Words.volts($0) }.joined(separator: ", ")
                     + " (\(Cells.word(Cells.verdict(reading.cells))))")
        lines.append("charger: " + (reading.charger.map { "\($0.name) \($0.watts) W" } ?? "none") + " · \(ChargerCheck.word(chargerVerdict))")
        lines.append("coach: \(coach.text)")
        lines.append("mark: fill \(Int(mark.fill * 100)) % · sign \(mark.sign.rawValue) · tint \(mark.tint.rawValue)")
        lines.append("kept: \(history.samples.count) readings · \(days.count) health days · helper \(helperInstalled ? "installed" : "not installed") · Low Power \(lowPowerOn ? "on" : "off")")
        return lines.joined(separator: "\n")
    }

    /// Invented values for pictures.
    static func sample(_ kind: SampleKind = .holding) -> AppModel {
        let model = AppModel(live: false)
        let wall = 1_796_713_200.0   // an invented morning
        model.now = wall
        var reading = Reading(level: 79, plugged: true, charging: false, full: false, volts: 12.4, battery: 0, chargerGives: 31,
                              macUses: 31, temperature: 29, rounds: 312, roundsMadeFor: 1000, whenNew: 8694, fullToday: 7910,
                              insideNow: 6250, cells: [4.11, 4.11, 4.10], charger: Charger(watts: 96, name: "USB-C charger"),
                              lowToday: 41, highToday: 80)
        model.hold = Hold(supported: true, limit: 80)
        model.phase = .holding
        model.hungriest = "Photos"
        model.hungryList = [HungryApp(name: "Photos", energy: 42), HungryApp(name: "Safari", energy: 11), HungryApp(name: "Mail", energy: 3)]
        model.others = [OtherBattery(name: "AirPods Pro", kind: .headphones, parts: [("L", 82), ("R", 80), ("Case", 64)]),
                        OtherBattery(name: "Magic Keyboard", kind: .keyboard, parts: [("", 71)])]
        switch kind {
        case .holding: break
        case .charging:
            reading.level = 58; reading.charging = true; reading.battery = 52; reading.chargerGives = 86; reading.macUses = 34
            reading.insideNow = 4590
        case .onBattery:
            reading.level = 34; reading.plugged = false; reading.battery = -17; reading.chargerGives = 0; reading.macUses = 17
            reading.charger = nil; reading.insideNow = 3640
        case .noPower:
            reading.level = 47; reading.battery = -44; reading.chargerGives = 0; reading.macUses = 43
            reading.charger = Charger(watts: 60, name: "USB-C charger"); reading.insideNow = 3400
        case .low:
            reading.level = 14; reading.plugged = false; reading.battery = -21; reading.chargerGives = 0; reading.macUses = 21
            reading.charger = nil; reading.insideNow = 1100; model.lowPowerOn = true
        case .hot:
            reading.level = 71; reading.charging = true; reading.battery = 44; reading.chargerGives = 92; reading.macUses = 48
            reading.temperature = 36.4; model.hungriest = "Final Cut Pro"
        case .fillOnce:
            reading.level = 91; reading.charging = true; reading.battery = 24; reading.chargerGives = 55; reading.macUses = 31
            model.hold = Hold(supported: true, limit: 100); model.phase = .fillOnce
            var plan = Steering(); plan.fillOnceSince = wall - 900; model.steering = plan
        case .fullBy:
            model.phase = .fullByWaiting(deadline: wall + 9 * 3600, start: wall + 8 * 3600)
            var plan = Steering(); plan.fullByOnce = wall + 9 * 3600; model.steering = plan
        case .truthRun:
            reading.level = 63; reading.plugged = false; reading.battery = -19; reading.chargerGives = 0; reading.macUses = 19
            reading.charger = nil; reading.insideNow = 4500
            model.hold = Hold(supported: true, limit: 100)
            var run = TruthRun(now: wall - 3 * 3600, healthBefore: 91); run.stage = .drain; run.since = wall - 3600
            var plan = Steering(); plan.truth = run; model.steering = plan
            model.phase = .truthRun(.drain)
        case .truthDue:
            var plan = Steering(); plan.truthLast = TruthRun.Result(at: wall - 120 * 86400, before: 90, after: 91); model.steering = plan
            model.truthDue = true
        }
        model.reading = reading
        model.flow = Flow(reading)
        // A day of invented readings: at the plug in the morning, out and about, back at the plug.
        var samples: [Sample] = []
        for minute in stride(from: -7 * 1440, through: 0, by: 5) {
            let t = wall + Double(minute) * 60
            // Counted back from now: out and about 12 to 6 hours ago, filling again until 4.5 hours ago, then holding.
            let ago = (Double(-minute) / 60).truncatingRemainder(dividingBy: 24)
            let out = ago > 6 && ago <= 12
            let filling = ago > 4.5 && ago <= 6
            let level = out ? Int(80 - 38 * (12 - ago) / 6) : (filling ? Int(42 + 38 * (6 - ago) / 1.5) : 80)
            samples.append(Sample(t: t, level: level, battery: out ? -16 - Double(Int(ago * 7) % 5) : (filling ? 48 : 0),
                                  charger: out ? 0 : (filling ? 84 : 30 + Double(Int(ago * 5) % 4)),
                                  mac: out ? 16 + Double(Int(ago * 7) % 5) : 30 + Double(Int(ago * 5) % 4),
                                  temp: out ? 27 : (filling ? 32.5 : 29), plugged: !out))
        }
        model.history = History(samples: samples)
        model.days = (0..<60).map { index in
            Health.Day(day: Clock.day(wall - Double(59 - index) * 86400), full: 7985 - Double(index) * 1.3, whenNew: 8694, rounds: 290 + index / 3)
        }
        model.left = TimeLeft.answer(reading, steady: reading.battery, target: model.hold.limit)
        model.chargerVerdict = ChargerCheck.verdict(reading, steadyBattery: reading.battery)
        model.coach = Coach.line(reading: reading, hold: model.hold, phase: model.phase, charger: model.chargerVerdict, left: model.left, clock: Clock.words,
                                 truth: model.steering.truth, truthDue: model.truthDue)
        model.mark = Mark(reading: reading, hold: model.hold)
        model.helperInstalled = true
        return model
    }
    enum SampleKind: String, CaseIterable { case holding, charging, onBattery, noPower, low, hot, fillOnce, fullBy, truthRun, truthDue }
}

/// One of the hungriest apps: its name and the Mac's own energy figure ("energy impact").
struct HungryApp: Equatable, Identifiable {
    var id: String { name }
    let name: String
    let energy: Double
}
