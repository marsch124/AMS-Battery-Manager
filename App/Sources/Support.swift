import AppKit
import BatteryCore
import ServiceManagement
import SwiftUI

enum AppInfo {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1" }
}

/// "Open at login", kept right even when the Mac drops it.
enum LoginItem {
    static let wantedKey = "wantsOpenAtLogin"

    /// Returns one line for the diary.
    static func checkAtStart() -> String {
        let store = UserDefaults.standard
        let status = SMAppService.mainApp.status
        // The very first start in an Applications folder: open at login goes on, so your level is looked after
        // from the first day (there is a switch for it in Settings).
        if store.object(forKey: wantedKey) == nil {
            guard KeeperJob.inApplications else { return "open at login: not set outside Applications" }
            store.set(true, forKey: wantedKey)
            try? SMAppService.mainApp.register()
            KeeperJob.writeFile()
            return "open at login: switched on at the first start"
        }
        guard store.bool(forKey: wantedKey) else { return "open at login: off" }
        switch status {
        case .enabled: return "open at login: on"
        case .requiresApproval: return "open at login: waits for your yes in System Settings, Login Items"
        default:
            try? SMAppService.mainApp.register()
            return SMAppService.mainApp.status == .enabled
                ? "open at login: the Mac had dropped it; switched on again"
                : "open at login: the Mac had dropped it and switching it on again did not work"
        }
    }

    static func set(_ wanted: Bool) {
        UserDefaults.standard.set(wanted, forKey: wantedKey)
        if wanted { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        if wanted { KeeperJob.writeFile() } else { KeeperJob.remove() }
    }
}

/// The app's colours. Each part has its own, and each means one thing in the whole app:
/// blue = the charger (pale blue: where its watts go, in the river) · purple = what the Mac uses · green = the battery,
/// and "all fine" · grey = your level (hold, fill up, full by) · green/yellow/red = how full the battery is · pink = health · copper = temperature · olive = the cells · indigo = other batteries ·
/// amber = a note that needs your eye · red = harmful.
struct Part: Equatable {
    /// Full colour, behind white words and icons.
    let fill: Color
    /// The same colour for words on the panel's own ground: darker by day, lighter by night.
    let day: Color
    let night: Color

    func words(_ scheme: ColorScheme) -> Color { scheme == .dark ? night : day }
    func pale(_ scheme: ColorScheme) -> Color { words(scheme).opacity(scheme == .dark ? 0.22 : 0.14) }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    static let charger = Part(fill: rgb(0.15, 0.45, 0.78), day: rgb(0.12, 0.41, 0.76), night: rgb(0.50, 0.73, 0.98))
    static let mac = Part(fill: rgb(0.44, 0.32, 0.76), day: rgb(0.42, 0.30, 0.74), night: rgb(0.72, 0.64, 0.96))
    static let battery = Part(fill: rgb(0.13, 0.49, 0.31), day: rgb(0.11, 0.45, 0.28), night: rgb(0.40, 0.78, 0.56))
    /// Grey (0.5.1, his ask; was coral): your level — hold, fill up once, full by.
    static let level = Part(fill: rgb(0.42, 0.44, 0.47), day: rgb(0.36, 0.38, 0.41), night: rgb(0.80, 0.82, 0.85))
    /// Pale blue (0.5.1, his ask): the Mac and Battery boxes in the river, the charger's blue washed out.
    static let chargerSoft = Part(fill: rgb(0.46, 0.64, 0.86), day: rgb(0.30, 0.50, 0.78), night: rgb(0.66, 0.80, 0.98))
    /// Yellow: the level from 20 to 40 %, the same as the menu bar mark.
    static let levelYellow = Part(fill: rgb(0.84, 0.68, 0.0), day: rgb(0.60, 0.47, 0.0), night: rgb(1.0, 0.86, 0.30))

    /// How full the battery is, the menu bar mark's rule: green above 40 %, yellow 20 to 40 %, red under 20 %.
    static func forLevel(_ level: Int) -> Part {
        switch Mark.tint(level: level) {
        case .green: return .battery
        case .yellow: return .levelYellow
        case .red: return .harm
        }
    }
    static let health = Part(fill: rgb(0.76, 0.17, 0.43), day: rgb(0.68, 0.13, 0.38), night: rgb(0.98, 0.56, 0.74))
    static let heat = Part(fill: rgb(0.66, 0.40, 0.13), day: rgb(0.55, 0.32, 0.08), night: rgb(0.90, 0.68, 0.42))
    static let cells = Part(fill: rgb(0.40, 0.50, 0.12), day: rgb(0.34, 0.44, 0.08), night: rgb(0.72, 0.82, 0.40))
    static let others = Part(fill: rgb(0.25, 0.31, 0.71), day: rgb(0.24, 0.30, 0.70), night: rgb(0.62, 0.68, 0.98))
    static let note = Part(fill: rgb(0.78, 0.52, 0.04), day: rgb(0.56, 0.35, 0.0), night: rgb(0.96, 0.76, 0.36))
    static let harm = Part(fill: rgb(0.80, 0.14, 0.17), day: rgb(0.78, 0.10, 0.14), night: rgb(1.0, 0.45, 0.45))
    /// Slate: Settings and the app's own pages.
    static let pages = Part(fill: rgb(0.33, 0.40, 0.50), day: rgb(0.30, 0.37, 0.47), night: rgb(0.68, 0.75, 0.86))

    static func tone(_ tone: Coach.Tone) -> Part {
        switch tone {
        case .fine: return .battery
        case .note: return .note
        case .harm: return .harm
        }
    }
}

enum Ink {
    /// Menu bar ink: black by day, white by night, like the Mac's own marks.
    static let bar = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black
    }
    static let barGreen = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.35, green: 0.85, blue: 0.52, alpha: 1) : NSColor(red: 0.07, green: 0.52, blue: 0.27, alpha: 1)
    }
    /// The mark's level colours (0.3): yellow from 20 to 40 %, red under 20 %.
    static let barYellow = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 1.0, green: 0.85, blue: 0.20, alpha: 1) : NSColor(red: 0.78, green: 0.60, blue: 0.0, alpha: 1)
    }
    static let barRed = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 1.0, green: 0.38, blue: 0.35, alpha: 1) : NSColor(red: 0.84, green: 0.12, blue: 0.12, alpha: 1)
    }
    static let barAmber = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 1.0, green: 0.74, blue: 0.20, alpha: 1) : NSColor(red: 0.80, green: 0.47, blue: 0.0, alpha: 1)
    }
}

/// A button that gives a little when pressed. Drawn by the app, so it keeps its colour when the panel
/// is not the window in front.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A large Apple symbol, white, in a full-colour square: every figure in the app starts with one.
struct Badge: View {
    let symbol: String
    let part: Part
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.56, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(part.fill, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The app's own tile (the app icon), for the headers.
struct AppTile: View {
    var size: CGFloat = 22
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high)
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A button with a symbol and a word: full colour for a main one, pale for the others.
struct WordButton: View {
    let title: String
    let symbol: String
    let part: Part
    var filled = true
    var id: String
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                Text(title).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(filled ? Color.white : part.words(scheme))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(filled ? part.fill : part.pale(scheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier(id)
    }
}

enum Clock {
    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
    private static let dayAndTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE HH:mm"
        return formatter
    }()
    /// "07:00".
    static func words(_ moment: Double) -> String { time.string(from: Date(timeIntervalSince1970: moment)) }
    /// "07:00" today, "tomorrow 07:00", or "Thu 07:00" further off.
    static func dayWords(_ moment: Double, now: Double) -> String {
        let calendar = Calendar.current
        let date = Date(timeIntervalSince1970: moment)
        if calendar.isDate(date, inSameDayAs: Date(timeIntervalSince1970: now)) { return time.string(from: date) }
        if calendar.isDate(date, inSameDayAs: Date(timeIntervalSince1970: now + 86400)) { return "tomorrow " + time.string(from: date) }
        return dayAndTime.string(from: date)
    }
    /// "2026-12-08", in this Mac's own time zone.
    static func day(_ moment: Double) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: moment))
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
