import AppKit
import BatteryCore
import Combine
import SwiftUI

/// The mark in the menu bar — a small battery, plain while all is fine — and the panel under it.
final class StatusItemController: NSObject, NSPopoverDelegate {
    private var item: NSStatusItem!
    private var placeTimer: Timer?
    /// Since when the item has been out of sight (nil while it is seen).
    private var unseenSince: Date?
    private var repairing = false
    private let popover = NSPopover()
    private let model: AppModel
    private var bag = Set<AnyCancellable>()
    private var lastDrawn: Mark?
    /// While the battery really fills, the bolt in the mark breathes slowly (one breath in 2.4 s).
    private var pulseTimer: Timer?
    private var pulseStart = Date()
    private var lastPulseStep = -1
    /// The app that had the keyboard when the panel opened; it gets it back when the panel closes.
    private var previousApp: NSRunningApplication?
    private var outsideClicks: Any?
    private let openSettingsAction: () -> Void
    private let openGraphAction: () -> Void

    static let autosaveName = "batteryManager"
    static let placeKey = "NSStatusItem Preferred Position \(autosaveName)"

    init(model: AppModel, openSettings: @escaping () -> Void, openGraph: @escaping () -> Void) {
        self.model = model
        self.openSettingsAction = openSettings
        self.openGraphAction = openGraph
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        let host = NSHostingController(rootView: PanelView(model: model, openSettings: { [weak self] in
            self?.popover.performClose(nil)
            openSettings()
        }, openGraph: { [weak self] in
            self?.popover.performClose(nil)
            openGraph()
        }))
        // The panel grows and shrinks with its content and stays under the menu bar.
        host.sizingOptions = [.preferredContentSize]
        // The panel opens without coming to the front, so its very first click must already count.
        if let viewClass = object_getClass(host.view) {
            let always: @convention(block) (AnyObject, NSEvent?) -> Bool = { _, _ in true }
            class_replaceMethod(viewClass, #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(always), "B@:@")
        }
        popover.contentViewController = host
        // The very first start: a place in sight, not behind the notch where a new item would land.
        if UserDefaults.standard.object(forKey: Self.placeKey) == nil {
            UserDefaults.standard.set(BarPlace.home, forKey: Self.placeKey)
        }
        makeItem()
        let placeTimer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.keepInSight() }
        placeTimer.tolerance = 1
        RunLoop.main.add(placeTimer, forMode: .common)
        self.placeTimer = placeTimer
        // Every redraw of a menu bar item costs the Mac a little: the mark is drawn only when it really changes.
        model.$mark.removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.redraw(force: false) }
            .store(in: &bag)
        // Hovering over the mark says the figures; the words follow every reading.
        model.$now.throttle(for: .seconds(5), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in self?.rewordHover() }
            .store(in: &bag)
        redraw(force: true)
        // Lets a check from outside open the panel, so the real thing can be photographed.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(toggle),
                                                            name: Notification.Name("com.schabbauer.AMSBatteryManager.togglePanel"), object: nil)
    }

    private func makeItem() {
        // The new item gets its name before the old one (after a repair) is let go.
        let fresh = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        fresh.autosaveName = Self.autosaveName
        item = fresh
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityIdentifier("batteryStatusItem")
        }
    }

    /// The Mac can move the item's saved place to the far left of the bar, where it is out of sight
    /// (behind the notch or in AMS Tidy Bar's hidden part). After 10 seconds unseen it goes back.
    private func keepInSight() {
        guard !repairing else { return }
        guard !popover.isShown else { unseenSince = nil; return }
        let visible = item.button?.window?.occlusionState.contains(.visible) == true
        if visible { unseenSince = nil } else if unseenSince == nil { unseenSince = Date() }
        let saved = (UserDefaults.standard.object(forKey: Self.placeKey) as? NSNumber)?.doubleValue
        let unseen = unseenSince.map { Date().timeIntervalSince($0) } ?? 0
        guard BarPlace.needsRepair(saved: saved, visible: visible, unseenSeconds: unseen) else { return }
        Diary.note("The menu bar mark was out of sight (saved place \(Int(saved ?? 0))); putting it back")
        NSStatusBar.system.removeStatusItem(item)
        repairing = true
        unseenSince = nil
        // The Mac forgets a removed item's place a moment after removing it; write the place after that.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            autoreleasepool { self.item = nil }
            UserDefaults.standard.set(BarPlace.home, forKey: Self.placeKey)
            self.makeItem()
            self.repairing = false
            self.redraw(force: true)
        }
    }

    /// A left click opens the panel; a right click or control-click shows the short menu.
    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            if popover.isShown { popover.performClose(nil) }
            item.menu = makeMenu()
            item.button?.performClick(nil)
            item.menu = nil
        } else {
            toggle()
        }
    }

    /// For checks: the right-click menu, closed again by itself after four seconds.
    func showMenuForCheck() {
        let menu = makeMenu()
        let close = Timer(timeInterval: 4, repeats: false) { _ in menu.cancelTracking() }
        RunLoop.main.add(close, forMode: .common)
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    /// Titles of the right-click menu, in order (a line after the second and after the fourth).
    static let rightMenuTitles = ["Hold my level", "Fill up once", "Graphs\u{2026}", "Settings\u{2026}", "Quit AMS Battery Manager"]

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let t = Self.rightMenuTitles
        let hold = NSMenuItem(title: t[0] + " (\(model.steering.level) %)", action: #selector(rightHold), keyEquivalent: "")
        hold.state = model.steering.holdOn ? .on : .off
        hold.setAccessibilityIdentifier("batteryRightHold")
        let fill = NSMenuItem(title: t[1], action: #selector(rightFill), keyEquivalent: "")
        fill.state = model.fillingOnce ? .on : .off
        fill.setAccessibilityIdentifier("batteryRightFill")
        let graphs = NSMenuItem(title: t[2], action: #selector(rightGraphs), keyEquivalent: "")
        graphs.setAccessibilityIdentifier("batteryRightGraphs")
        let settings = NSMenuItem(title: t[3], action: #selector(rightSettings), keyEquivalent: "")
        settings.setAccessibilityIdentifier("batteryRightSettings")
        let quit = NSMenuItem(title: t[4], action: #selector(rightQuit), keyEquivalent: "")
        quit.setAccessibilityIdentifier("batteryRightQuit")
        for entry in [hold, fill, .separator(), graphs, settings, .separator(), quit] {
            entry.target = self
            menu.addItem(entry)
        }
        return menu
    }

    @objc private func rightHold() { model.setHold(on: !model.steering.holdOn) }
    @objc private func rightFill() { model.toggleFillOnce() }
    @objc private func rightGraphs() { openGraphAction() }
    @objc private func rightSettings() { openSettingsAction() }
    @objc private func rightQuit() { NSApp.terminate(nil) }

    /// Opens or closes the panel. The panel does not come to the front: the app you work in keeps the keyboard.
    @objc func toggle() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = item.button, button.window != nil {
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            model.panelOpen = popover.isShown
            guard popover.isShown, outsideClicks == nil else { return }
            // Not in front, the panel does not hear about clicks elsewhere by itself.
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.popover.performClose(nil)
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        model.panelOpen = false
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        // A click in the panel brought this app to the front: hand the keyboard back, unless a window of ours is open.
        let ownWindowOpen = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
        if NSApp.isActive, !ownWindowOpen { previousApp?.activate() }
        previousApp = nil
    }

    private func rewordHover() {
        guard let button = item?.button, let reading = model.reading else { return }
        let words = Mark.hover(reading: reading, flow: model.flow, left: model.left, hold: model.hold)
        if button.toolTip != words { button.toolTip = words }
        button.setAccessibilityLabel("Battery " + words)
    }

    private func redraw(force: Bool) {
        guard let button = item?.button else { return }
        rewordHover()
        let mark = model.mark
        // The filling moves in steps of five points: a redraw for every single percent would be waste.
        let stepped = Mark(fill: (mark.fill * 20).rounded() / 20, sign: mark.sign, tint: mark.tint, number: mark.number)
        guard force || lastDrawn != stepped else { return }
        lastDrawn = stepped
        // While the bolt breathes, a new filling step keeps the bolt's current shade (no bright flash).
        let breathing = pulseTimer != nil && stepped.sign == .bolt
        lastPulseStep = breathing ? Self.pulseStep(at: Date().timeIntervalSince(pulseStart)) : -1
        button.image = Self.image(stepped, boltShade: breathing ? Self.pulseShade(lastPulseStep) : 1)
        pulse(on: stepped.sign == .bolt && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Starts or stops the slow breathing of the bolt. Only while charging; never with Reduce motion.
    private func pulse(on: Bool) {
        if !on { pulseTimer?.invalidate(); pulseTimer = nil; return }
        guard pulseTimer == nil else { return }
        pulseStart = Date()
        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.pulseTick() }
        timer.tolerance = 0.04
        RunLoop.main.add(timer, forMode: .common)
        pulseTimer = timer
    }

    private func pulseTick() {
        guard let button = item?.button, let mark = lastDrawn, mark.sign == .bolt else { return }
        let step = Self.pulseStep(at: Date().timeIntervalSince(pulseStart))
        // Only a new picture when the brightness really changes: about 16 pictures per breath.
        guard step != lastPulseStep else { return }
        lastPulseStep = step
        button.image = Self.image(mark, boltShade: Self.pulseShade(step))
    }

    static let pulseSteps = 8
    static let pulseSeconds = 2.4
    /// 0 (full bolt) up to pulseSteps (faintest) and back, one breath per pulseSeconds.
    static func pulseStep(at seconds: TimeInterval) -> Int {
        let phase = (1 - cos(2 * .pi * seconds / pulseSeconds)) / 2
        return Int((phase * Double(pulseSteps)).rounded())
    }
    static func pulseShade(_ step: Int) -> CGFloat { 1 - 0.75 * CGFloat(step) / CGFloat(pulseSteps) }

    /// The battery mark: 22 points wide; since 0.5.3 (his ask) 12 points tall instead of 8.8 — it grows 2.4 points up and
    /// 0.8 down from where it was, in an 18-point-tall picture (was 15). The filling has the level's colour;
    /// outline and sign stay black by day and white by night. Its colours settle when the Mac draws it.
    static func image(_ mark: Mark, boltShade: CGFloat = 1) -> NSImage {
        // Under 20 % the level stands as a small red figure right of the battery (0.5.2, his ask; left and 12 pt before).
        let figure: NSAttributedString? = mark.number.map {
            NSAttributedString(string: "\($0)%", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
                                                              .foregroundColor: Ink.barRed])
        }
        let trail: CGFloat = figure.map { ceil($0.size().width) + 2 } ?? 0
        let image = NSImage(size: NSSize(width: 22 + trail, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            if let figure {
                let size = figure.size()
                figure.draw(at: NSPoint(x: 22 + 2, y: 9.6 - size.height / 2))
            }
            // Drawn on the old 27 × 18 grid, scaled to 0.8.
            context.translateBy(x: 0, y: 1.6)
            context.scaleBy(x: 0.8, y: 0.8)
            let colour: NSColor = mark.tint == .green ? Ink.barGreen : mark.tint == .yellow ? Ink.barYellow : Ink.barRed
            let ink = Ink.bar
            // The body and the small nub on its right.
            let body = CGRect(x: 1.5, y: 2.5, width: 21, height: 15)
            context.setStrokeColor(ink.withAlphaComponent(0.6).cgColor)
            context.setLineWidth(1.4)
            context.addPath(CGPath(roundedRect: body, cornerWidth: 3.8, cornerHeight: 3.8, transform: nil))
            context.strokePath()
            context.setFillColor(ink.withAlphaComponent(0.6).cgColor)
            context.addPath(CGPath(roundedRect: CGRect(x: 23.7, y: 7.5, width: 1.8, height: 5), cornerWidth: 0.9, cornerHeight: 0.9, transform: nil))
            context.fillPath()
            // The filling, in the level's colour.
            let room = body.insetBy(dx: 2, dy: 2)
            let width = max(2.2, room.width * CGFloat(mark.fill))
            context.setFillColor(colour.cgColor)
            context.addPath(CGPath(roundedRect: CGRect(x: room.minX, y: room.minY, width: width, height: room.height),
                                   cornerWidth: 1.6, cornerHeight: 1.6, transform: nil))
            context.fillPath()
            // The sign in the middle: cut out of the filling first, then drawn, so it reads on full and on empty.
            let sign = CGMutablePath()
            switch mark.sign {
            case .none: break
            case .bolt:
                sign.addLines(between: [CGPoint(x: 13.4, y: 14.6), CGPoint(x: 8.6, y: 8.4), CGPoint(x: 11.5, y: 8.4),
                                        CGPoint(x: 10.6, y: 3.4), CGPoint(x: 15.4, y: 9.6), CGPoint(x: 12.5, y: 9.6)])
                sign.closeSubpath()
            case .plug:
                // Two prongs, a head and a short cord.
                sign.addRect(CGRect(x: 10.0, y: 10.6, width: 1.3, height: 3.2))
                sign.addRect(CGRect(x: 12.7, y: 10.6, width: 1.3, height: 3.2))
                sign.addRoundedRect(in: CGRect(x: 8.8, y: 6.8, width: 6.4, height: 4.2), cornerWidth: 1.6, cornerHeight: 1.6)
                sign.addRect(CGRect(x: 11.35, y: 4.0, width: 1.3, height: 3.0))
            }
            // The signs were drawn for the old, lower body (middle at 9): moved to the new middle (10) and 20 % larger.
            var grow = CGAffineTransform(translationX: 12, y: 10).scaledBy(x: 1.2, y: 1.2).translatedBy(x: -12, y: -9)
            let shape: CGPath = sign.copy(using: &grow) ?? sign
            if mark.sign != .none {
                context.setBlendMode(.clear)
                context.setLineWidth(2.4)
                context.setLineJoin(.round)
                context.addPath(shape)
                context.drawPath(using: .fillStroke)
                context.setBlendMode(.normal)
                context.setFillColor(ink.withAlphaComponent(mark.sign == .bolt ? boltShade : 1).cgColor)
                context.addPath(shape)
                context.fillPath()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
