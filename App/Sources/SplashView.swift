import AppKit
import Carbon.HIToolbox
import BatteryCore
import SwiftUI

/// The start screen (0.4, his ask): a very large battery with your level, shown for a few seconds when the app starts.
struct SplashView: View {
    let mark: Mark
    let level: Int
    let coach: String
    /// Today's lowest and highest level (0.5), if known.
    var low: Int? = nil
    var high: Int? = nil
    /// The power river (0.6): the same as on top of the panel, with its moving sparks.
    var flow: Flow? = nil
    var reading: Reading? = nil
    var still = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false

    private var colour: Color {
        Color(nsColor: mark.tint == .green ? Ink.barGreen : mark.tint == .yellow ? Ink.barYellow : Ink.barRed)
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("AMS Battery Manager").font(.headline)
                Text(AppInfo.version).font(.subheadline).foregroundStyle(.secondary)
            }
            bigBattery
                .accessibilityIdentifier("splashBattery")
            Text("\(level) %")
                .font(.system(size: 64, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(colour)
                .accessibilityIdentifier("splashLevel")
            if let low, let high {
                Label("Today \(low) to \(high) %", systemImage: "arrow.up.arrow.down")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color(nsColor: Ink.barGreen))
                    .accessibilityIdentifier("splashToday")
            }
            if let flow, let reading {
                RiverView(flow: flow, reading: reading, moving: !still && !reduceMotion)
                    .padding(.top, 2)
                    .accessibilityIdentifier("splashRiver")
            }
            Text(coach).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("Closes by itself. Press Esc or click to close now.").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .frame(width: 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.primary.opacity(0.12), lineWidth: 1))
        .onAppear { if !reduceMotion && !still && mark.sign == .bolt { breathe = true } }
    }

    /// The same battery as in the menu bar, very large: outline, nub, filling in the level's colour, sign in the middle.
    private var bigBattery: some View {
        let width: CGFloat = 340, height: CGFloat = 150, line: CGFloat = 7, gap: CGFloat = 9
        return HStack(spacing: 5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(.primary.opacity(0.6), lineWidth: line)
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(colour)
                    .frame(width: max(18, (width - 2 * (line + gap)) * CGFloat(mark.fill)))
                    .padding(line + gap)
                sign.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: width, height: height)
            RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(0.6)).frame(width: 12, height: 52)
        }
    }

    @ViewBuilder private var sign: some View {
        switch mark.sign {
        case .none: EmptyView()
        case .bolt:
            Image(systemName: "bolt.fill").font(.system(size: 76, weight: .bold))
                .foregroundStyle(.primary)
                .shadow(color: Color(nsColor: .windowBackgroundColor), radius: 0, x: 2, y: 0)
                .shadow(color: Color(nsColor: .windowBackgroundColor), radius: 0, x: -2, y: 0)
                .opacity(breathe ? 0.25 : 1)
                .animation(breathe ? .easeInOut(duration: 1.2).repeatForever(autoreverses: true) : nil, value: breathe)
        case .plug:
            Image(systemName: "powerplug.fill").font(.system(size: 64, weight: .bold))
                .foregroundStyle(.primary)
                .shadow(color: Color(nsColor: .windowBackgroundColor), radius: 0, x: 2, y: 0)
                .shadow(color: Color(nsColor: .windowBackgroundColor), radius: 0, x: -2, y: 0)
        }
    }
}

/// The big battery screen kept up to date while it shows: the river moves with the live watts.
private struct LiveSplash: View {
    @ObservedObject var model: AppModel
    let fallback: Reading

    var body: some View {
        let reading = model.reading ?? fallback
        SplashView(mark: Mark(reading: reading, hold: model.hold), level: reading.level, coach: model.coach.text,
                   low: reading.lowToday.map { min($0, reading.level) }, high: reading.highToday.map { max($0, reading.level) },
                   flow: model.flow, reading: reading)
    }
}

/// Shows the start screen in the middle of the screen, without taking the keyboard; it fades away after 3.5 s or on a click.
final class SplashController {
    static let key = "splashAtStart"
    static var wanted: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static let plugKey = "splashOnPlug"
    static var wantedOnPlug: Bool { UserDefaults.standard.object(forKey: plugKey) as? Bool ?? true }
    private var lastPlugShown = 0.0
    private var lastUnplugShown = 0.0
    static let unplugKey = "splashOnUnplug"
    static var wantedOnUnplug: Bool { UserDefaults.standard.object(forKey: unplugKey) as? Bool ?? true }
    private var escKey: EventHotKeyRef?
    private var escHandler: EventHandlerRef?
    private var lastLowShown = 0.0
    static let lowKey = "splashOnLow"
    static var wantedOnLow: Bool { UserDefaults.standard.object(forKey: lowKey) as? Bool ?? true }

    private var panel: NSPanel?
    private weak var model: AppModel?
    private static let lastShownKey = "splashLastShown"

    /// On plugging in (0.5): when the charger was just plugged in, at most once in 30 seconds.
    func plugChanged(wasPlugged: Bool?, model: AppModel) {
        guard let reading = model.reading else { return }
        let now = Date().timeIntervalSince1970
        // Pulled out (0.6.2): the river then runs from the battery to the Mac.
        if Self.wantedOnUnplug, SplashRule.showOnUnplug(wasPlugged: wasPlugged, plugged: reading.plugged, secondsSinceLast: now - lastUnplugShown) {
            lastUnplugShown = now
            present(model: model, reading: reading, why: "unplugged")
            return
        }
        guard Self.wantedOnPlug, SplashRule.showOnPlug(wasPlugged: wasPlugged, plugged: reading.plugged, secondsSinceLast: now - lastPlugShown) else { return }
        lastPlugShown = now
        present(model: model, reading: reading, why: "plugged in")
    }

    /// Under 20 % (0.6): when the level just dropped under 20 % on battery.
    func levelChanged(wasLevel: Int?, model: AppModel) {
        guard Self.wantedOnLow, let reading = model.reading,
              SplashRule.showOnLow(wasLevel: wasLevel, level: reading.level, plugged: reading.plugged,
                                   secondsSinceLast: Date().timeIntervalSince1970 - lastLowShown) else { return }
        lastLowShown = Date().timeIntervalSince1970
        present(model: model, reading: reading, why: "under \(SplashRule.lowLine) %")
    }

    /// At start: not again within 10 minutes, so an automatic restart by the keeper does not pop it up each time.
    func show(model: AppModel, retry: Bool = true) {
        let last = UserDefaults.standard.double(forKey: Self.lastShownKey)
        guard panel == nil, Date().timeIntervalSince1970 - last > SplashRule.startGap else { return }
        guard let reading = model.reading else {
            // The first reading can take a moment: one more try.
            if retry { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.show(model: model, retry: false) } }
            return
        }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastShownKey)
        present(model: model, reading: reading, why: "start")
    }

    private func present(model: AppModel, reading: Reading, why: String) {
        if panel != nil { close() }
        let view = LiveSplash(model: model, fallback: reading)
            .onTapGesture { [weak self] in self?.close() }
        let host = FirstClickHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setAccessibilityIdentifier("splashWindow")
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - host.fittingSize.width / 2, y: f.midY - host.fittingSize.height / 2 + f.height * 0.08))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        self.panel = panel
        self.model = model
        model.splashOpen = true
        catchEscape()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + SplashRule.showFor) { [weak self, weak panel] in
            guard let self, let panel, self.panel === panel else { return }
            self.close()
        }
        Diary.note("Start screen shown (\(why), \(reading.level) %)")
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        model?.splashOpen = false
        releaseEscape()
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; panel.animator().alphaValue = 0 },
                                            completionHandler: { panel.orderOut(nil) })
    }
}

extension SplashController {
    /// Esc closes the screen (0.6.2). The screen never takes the keyboard, so Esc is caught for the whole Mac,
    /// only while the screen shows; then it is given back at once.
    fileprivate func catchEscape() {
        guard escKey == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let controller = Unmanaged<SplashController>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { controller.close() }
            return noErr
        }, 1, &kind, me, &escHandler)
        let id = EventHotKeyID(signature: OSType(0x414D5342), id: 1)   // "AMSB"
        RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(), 0, &escKey)
    }

    fileprivate func releaseEscape() {
        if let escKey { UnregisterEventHotKey(escKey) }
        if let escHandler { RemoveEventHandler(escHandler) }
        escKey = nil
        escHandler = nil
    }
}

/// The panel never comes to the front, so its very first click must already count.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
