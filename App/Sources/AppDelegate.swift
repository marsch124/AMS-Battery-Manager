import AppKit
import Combine
import BatteryCore
import ServiceManagement
import SwiftUI
import UserNotifications

@main
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var model: AppModel?
    private var status: StatusItemController?
    private var settingsWindow: NSWindow?
    private var graphWindow: NSWindow?
    private var stopSignal: DispatchSourceSignal?
    private var escapeWatch: Any?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    private let splash = SplashController()
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments
        // For checks: pictures of every screen with invented values, by day and by night.
        if let index = arguments.firstIndex(of: "--snapshots"), index + 1 < arguments.count {
            Snapshots.write(to: URL(fileURLWithPath: arguments[index + 1]))
            NSApp.terminate(nil)
            return
        }
        // For checks: prints the titles of the right-click menu, then quits.
        if arguments.contains("--right-menu-items") {
            print(StatusItemController.rightMenuTitles.joined(separator: "\n"))
            NSApp.terminate(nil)
            return
        }
        // For checks: prints the battery as the Mac reports it, then quits. Changes nothing.
        // For checks: the panel as it stands now, from the real battery, day and night ("--panel-now <folder>").
        if let index = arguments.firstIndex(of: "--panel-now"), index + 1 < arguments.count {
            let model = AppModel(readOnly: true)
            let folder = URL(fileURLWithPath: arguments[index + 1])
            // A few seconds for the Mac's own health figure and the hungriest apps to arrive.
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                model.tick()
                for (scheme, tag) in [(ColorScheme.light, "day"), (ColorScheme.dark, "night")] {
                    let back = scheme == .dark ? Color(white: 0.16) : Color(white: 0.96)
                    Snapshots.save(PanelView(model: model).background(back).environment(\.colorScheme, scheme),
                                   folder.appendingPathComponent("panel-now-\(tag).png"))
                }
                NSApp.terminate(nil)
            }
            return
        }
        if arguments.contains("--read") {
            print(AppModel(readOnly: true).readout())
            NSApp.terminate(nil)
            return
        }
        // For checks: the charge limit as the Mac holds it. "--limit 80" asks the Mac for that level and
        // prints what it answered; "--limit" alone only looks.
        if let index = arguments.firstIndex(of: "--limit") {
            let limit = ChargeLimit()
            let before = limit.readAndWait()
            print("limit before: supported \(before.supported), \(before.limit) %")
            if index + 1 < arguments.count, let wanted = Int(arguments[index + 1]) {
                limit.set(wanted) { after, trouble in
                    print("asked for \(wanted) %: now \(after.limit) %" + (trouble.map { " · trouble: \($0)" } ?? ""))
                    DispatchQueue.main.async { NSApp.terminate(nil) }
                }
                return
            }
            NSApp.terminate(nil)
            return
        }
        // For checks: the app using the most power now, and the other batteries the Mac knows.
        if arguments.contains("--hungriest") {
            let found = AppModel.hungriestNow(); print(found.pick ?? "nothing stands out"); found.list.forEach { print("  \($0.name) \($0.energy)") }
            NSApp.terminate(nil)
            return
        }
        if arguments.contains("--others") {
            print(AppModel.othersNow().map { "\($0.kind): \($0.words)" }.joined(separator: "\n"))
            NSApp.terminate(nil)
            return
        }
        // For checks: prints the charger light code the Mac holds (reading needs no password), then quits.
        if arguments.contains("--light-read") {
            print(ChargerLight.readNow())
            NSApp.terminate(nil)
            return
        }
        // For checks: prints what would run with the Mac's deepest rights when you allow the helper.
        if arguments.contains("--helper-script") {
            print(HelperInstaller.installScript(tool: HelperInstaller.bundledTool))
            NSApp.terminate(nil)
            return
        }
        // Switches "Open at login" on or off from outside, then quits: "--open-at-login on". "status" only looks.
        if let index = arguments.firstIndex(of: "--open-at-login"), index + 1 < arguments.count {
            if arguments[index + 1] == "on" {
                try? SMAppService.mainApp.register()
                UserDefaults.standard.set(true, forKey: LoginItem.wantedKey)
                KeeperJob.writeFile()
            } else if arguments[index + 1] == "off" {
                try? SMAppService.mainApp.unregister()
                UserDefaults.standard.set(false, forKey: LoginItem.wantedKey)
                KeeperJob.remove()
            }
            print("open at login:", SMAppService.mainApp.status == .enabled ? "on" : "off",
                  "· asked for:", UserDefaults.standard.object(forKey: LoginItem.wantedKey) as? Bool ?? "never said",
                  "·", KeeperJob.stateLine())
            NSApp.terminate(nil)
            return
        }
        // Only one copy in the menu bar: the one that started first stays.
        if KeeperJob.mustQuitForEarlierCopy() {
            NSApp.terminate(nil)
            return
        }
        // "Open at login" is on: the app runs as the keeper's copy, so the Mac opens it again when it stops
        // unexpectedly. A copy opened by hand, or by the Mac's login list, gives way to that copy.
        var keeperNote = ""
        if Keeper.handsOver(wanted: KeeperJob.wanted, openedByKeeper: KeeperJob.openedByKeeper,
                            plain: KeeperJob.plain, inApplications: KeeperJob.inApplications) {
            if KeeperJob.handOver() {
                Diary.note("Opened by hand or by the Mac's login list; handed over to the keeper")
                Diary.finish()
                NSApp.terminate(nil)
                return
            }
            keeperNote = "; the keeper did not answer in 3 s, carrying on without it"
        } else if KeeperJob.openedByKeeper {
            KeeperJob.writeFile()
        }
        // A polite stop from outside (the Mac shutting down, an update) ends the app cleanly, like Quit.
        signal(SIGTERM, SIG_IGN)
        let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        stop.setEventHandler { NSApp.terminate(nil) }
        stop.resume()
        stopSignal = stop

        let model = AppModel()
        self.model = model
        Diary.note("Started \(AppInfo.version) (\(AppInfo.build)); "
                   + (KeeperJob.openedByKeeper ? "opened by the keeper" : "opened by hand or by the Mac's login list") + keeperNote + "; "
                   + LoginItem.checkAtStart() + "; " + KeeperJob.stateLine())
        status = StatusItemController(model: model, openSettings: { [weak self] in self?.openSettings() },
                                      openGraph: { [weak self] in self?.openGraph() })

        let center = DistributedNotificationCenter.default()
        // Lets a check from outside open the windows, so the real ones can be photographed.
        center.addObserver(self, selector: #selector(showSettings(_:)),
                           name: Notification.Name("com.schabbauer.AMSBatteryManager.openSettings"), object: nil)
        center.addObserver(self, selector: #selector(showGraph),
                           name: Notification.Name("com.schabbauer.AMSBatteryManager.openGraph"), object: nil)
        center.addObserver(self, selector: #selector(showRightMenu),
                           name: Notification.Name("com.schabbauer.AMSBatteryManager.showRightMenu"), object: nil)
        UNUserNotificationCenter.current().delegate = self
        if !model.noticesOn.isEmpty { model.askForNotes() }
        // The big battery screen also when the charger is plugged in (0.5).
        model.$reading.map { $0?.plugged }.removeDuplicates().receive(on: RunLoop.main)
            .scan((nil, nil) as (Bool?, Bool?)) { pair, now in (pair.1, now) }
            .sink { [weak self] pair in
                guard let self, let model = self.model, pair.1 != nil else { return }
                self.splash.plugChanged(wasPlugged: pair.0, model: model)
            }
            .store(in: &bag)
        // ... and when the level drops under 20 % on battery (0.6).
        model.$reading.compactMap { $0?.level }.removeDuplicates().receive(on: RunLoop.main)
            .scan((nil, nil) as (Int?, Int?)) { pair, now in (pair.1, now) }
            .sink { [weak self] pair in
                guard let self, let model = self.model else { return }
                self.splash.levelChanged(wasLevel: pair.0, model: model)
            }
            .store(in: &bag)
        // The start screen with a very large battery, once the first reading is in (0.4).
        if SplashController.wanted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self, let model = self.model else { return }
                self.splash.show(model: model)
            }
        }
        // Escape closes the window in front (Settings or Graphs), like its Done button.
        escapeWatch = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self else { return event }
            if let window = NSApp.keyWindow, window === self.settingsWindow || window === self.graphWindow {
                window.close()
                return nil
            }
            return event
        }
    }

    /// A word with the wish picks the tab ("guide", "news"), for checks.
    @objc private func showSettings(_ notification: Notification) {
        openSettings(tab: SettingsView.Tab(rawValue: notification.object as? String ?? "") ?? .settings)
    }
    @objc private func showGraph() { openGraph() }
    /// For checks: the right-click menu for four seconds, so it can be photographed.
    @objc private func showRightMenu() { status?.showMenuForCheck() }

    /// Graphs, the week in figures and the health history in their own window; fresh while it is open.
    private func openGraph() {
        guard let model else { return }
        let content = NSHostingController(rootView: GraphWindow(model: model, close: { [weak self] in
            self?.graphWindow?.close()
        }))
        if let graphWindow {
            graphWindow.contentViewController = content
        } else {
            let window = NSWindow(contentViewController: content)
            window.title = "Graphs and week"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            graphWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        graphWindow?.makeKeyAndOrderFront(nil)
        graphWindow?.orderFrontRegardless()
    }

    private func openSettings(tab: SettingsView.Tab = .settings) {
        guard let model else { return }
        let content = NSHostingController(rootView: SettingsView(model: model, close: { [weak self] in
            self?.settingsWindow?.close()
        }, startTab: tab))
        if let settingsWindow {
            settingsWindow.contentViewController = content
        } else {
            let window = NSWindow(contentViewController: content)
            window.title = "Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.quitting()
        Diary.finish()
    }

    // Show the note even while the panel or Settings is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

/// Pictures of every screen with invented values, by day and by night, for checking the look and for the guide.
enum Snapshots {
    @MainActor
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (scheme, tag) in [(ColorScheme.light, "day"), (ColorScheme.dark, "night")] {
            let back = scheme == .dark ? Color(white: 0.16) : Color(white: 0.96)
            for (kind, level) in [(AppModel.SampleKind.charging, 58), (.low, 14)] {
                let model = AppModel.sample(kind)
                if let reading = model.reading {
                    save(SplashView(mark: Mark(reading: reading, hold: model.hold), level: level, coach: model.coach.text,
                                    low: min(reading.lowToday ?? level, level), high: max(reading.highToday ?? level, level),
                                    flow: Flow(reading), reading: reading, still: true)
                            .padding(20).background(back).environment(\.colorScheme, scheme),
                         folder.appendingPathComponent("splash-\(kind.rawValue)-\(tag).png"))
                }
            }
            for kind in AppModel.SampleKind.allCases {
                save(PanelView(model: .sample(kind), openSettings: {}, openGraph: {}).background(back).environment(\.colorScheme, scheme),
                     folder.appendingPathComponent("panel-\(kind.rawValue)-\(tag).png"))
            }
            for (topic, name) in [(PanelView.Topic.heat, "heat"), (.apps, "apps"), (.charger, "charger")] {
                save(PanelView(model: .sample(name == "heat" ? .hot : .holding), startExplain: topic).background(back).environment(\.colorScheme, scheme),
                     folder.appendingPathComponent("panel-explain-\(name)-\(tag).png"))
            }
            save(GraphWindow(model: .sample(.holding)).background(back).environment(\.colorScheme, scheme),
                 folder.appendingPathComponent("graph-\(tag).png"))
            let pointed = AppModel.sample(.holding)
            save(GraphWindow(model: pointed, startSpan: .day, pointAt: pointed.now - 8 * 3600).background(back).environment(\.colorScheme, scheme),
                 folder.appendingPathComponent("graph-point-\(tag).png"))
            save(GraphWindow(model: .sample(.holding), startSpan: .week).background(back).environment(\.colorScheme, scheme),
                 folder.appendingPathComponent("graph-week-\(tag).png"))
            save(GraphWindow(model: .sample(.holding), startSpan: .hour).background(back).environment(\.colorScheme, scheme),
                 folder.appendingPathComponent("graph-hour-\(tag).png"))
            for tab in SettingsView.Tab.allCases {
                save(SettingsView(model: .sample(.holding), scrolls: false, startTab: tab).background(back).environment(\.colorScheme, scheme),
                     folder.appendingPathComponent("settings-\(tab.rawValue)-\(tag).png"))
            }
            let dark = scheme == .dark
            for kind in AppModel.SampleKind.allCases {
                save(bar(StatusItemController.image(AppModel.sample(kind).mark), dark: dark),
                     folder.appendingPathComponent("menubar-\(kind.rawValue)-\(tag).png"))
            }
        }
    }

    /// The menu bar item on a piece of menu bar, drawn for day or for night.
    private static func bar(_ image: NSImage, dark: Bool) -> some View {
        Image(nsImage: settled(image, dark: dark)).padding(.horizontal, 10).padding(.vertical, 4)
            .background(dark ? Color(white: 0.2) : Color(white: 0.88))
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

    @MainActor
    static func save<V: View>(_ view: V, _ url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}
