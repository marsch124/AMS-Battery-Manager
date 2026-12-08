import Foundation

/// The light on the charger cable tells your level. Codes are the Mac's own (SMC key ACLC):
/// 0 the Mac decides, 1 off, 3 green, 4 amber. Only these are ever sent to the helper.
enum ChargerLight {
    static let system: UInt8 = 0
    static let green: UInt8 = 3
    static let amber: UInt8 = 4

    /// What the light should show. 0 = leave it to the Mac (also the code to write once when you unplug or
    /// switch the feature off, so the light never stays stuck).
    /// Plugged and filling: amber. Level reached or held (or full): green. Hot while plugged: amber.
    static func code(plugged: Bool, charging: Bool, levelReached: Bool, hot: Bool) -> UInt8 {
        guard plugged else { return system }
        if hot { return amber }
        if levelReached { return green }
        if charging { return amber }
        return system
    }

    /// Reads the code the Mac holds now; works without a password.
    static func readNow() -> String {
        guard let smc = SMC(), let value = smc.read(HelperInfo.lightKey), let byte = value.bytes.first else {
            return "no charger light key on this Mac"
        }
        return "ACLC = \(byte) (\(value.type.trimmingCharacters(in: .whitespaces)))"
    }
}
