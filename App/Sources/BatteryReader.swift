import Foundation
import IOKit

/// Reads the Mac's own list about its battery. Reading only: nothing here can change anything.
enum BatteryReader {
    static func list() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let list = properties?.takeRetainedValue() as? [String: Any] else { return nil }
        return list
    }
}
