import Foundation
import CoreBluetooth

/// Small offline dictionary of the well-known Bluetooth SIG identifiers.
/// Unknown UUIDs are reported as-is: for a vendor protocol that is the whole point.
enum GATTNames {

    private static let services: [String: String] = [
        "1800": "Generic Access",
        "1801": "Generic Attribute",
        "180A": "Device Information",
        "180F": "Battery Service",
        "180D": "Heart Rate",
        "1809": "Health Thermometer",
        "1812": "Human Interface Device",
        "181A": "Environmental Sensing",
        "1815": "Automation IO",
        "1848": "Media Control",
        "1849": "Generic Media Control",
        "184E": "Audio Stream Control",
        "184F": "Broadcast Audio Scan",
        "1853": "Audio Input Control",
        "1855": "Volume Control",
        "FE59": "Nordic Secure DFU",
        "FEBA": "Eddystone",
        "FEE0": "Microchip OTA",
    ]

    private static let characteristics: [String: String] = [
        "2A00": "Device Name",
        "2A01": "Appearance",
        "2A02": "Peripheral Privacy Flag",
        "2A04": "Peripheral Preferred Connection Parameters",
        "2A05": "Service Changed",
        "2A19": "Battery Level",
        "2A23": "System ID",
        "2A24": "Model Number String",
        "2A25": "Serial Number String",
        "2A26": "Firmware Revision String",
        "2A27": "Hardware Revision String",
        "2A28": "Software Revision String",
        "2A29": "Manufacturer Name String",
        "2A2A": "IEEE Regulatory Certification",
        "2A50": "PnP ID",
        "2A4B": "Supported New Alert Category",
        "2A4D": "Report",
        "2A6E": "Temperature",
        "2B29": "Client Supported Features",
        "2B2A": "Database Hash",
    ]

    private static let descriptors: [String: String] = [
        "2900": "Characteristic Extended Properties",
        "2901": "Characteristic User Description",
        "2902": "Client Characteristic Configuration",
        "2903": "Server Characteristic Configuration",
        "2904": "Characteristic Presentation Format",
        "2905": "Characteristic Aggregate Format",
    ]

    static func service(_ uuid: CBUUID) -> String {
        let key = normalize(uuid)
        if let hit = services[key] { return hit }
        return isStandardService(uuid.uuidString) ? "Standard \(key)" : "Vendor \(uuid.uuidString)"
    }

    static func characteristic(_ uuid: CBUUID) -> String {
        let key = normalize(uuid)
        if let hit = characteristics[key] { return hit }
        return isStandardUUID(uuid.uuidString) ? "Standard \(key)" : "Vendor \(uuid.uuidString)"
    }

    static func descriptor(_ uuid: CBUUID) -> String {
        let key = normalize(uuid)
        if let hit = descriptors[key] { return hit }
        return isStandardUUID(uuid.uuidString) ? "Standard \(key)" : "Vendor \(uuid.uuidString)"
    }

    /// 16-bit identifiers show up either as "180F" or as the full 128-bit base form.
    static func normalize(_ uuid: CBUUID) -> String {
        let raw = uuid.uuidString.uppercased()
        if raw.count == 4 { return raw }
        // 0000180F-0000-1000-8000-00805F9B34FB -> 180F
        if raw.hasPrefix("0000"), raw.hasSuffix("-0000-1000-8000-00805F9B34FB") {
            let start = raw.index(raw.startIndex, offsetBy: 4)
            let end = raw.index(start, offsetBy: 4)
            return String(raw[start..<end])
        }
        return raw
    }

    static func isStandardUUID(_ uuidString: String) -> Bool {
        let raw = uuidString.uppercased()
        if raw.count == 4 { return true }
        return raw.hasSuffix("-0000-1000-8000-00805F9B34FB")
    }

    static func isStandardService(_ uuidString: String) -> Bool {
        let key = normalize(CBUUID(string: uuidString))
        return services[key] != nil || (key.count == 4 && isStandardUUID(uuidString))
    }

    static func property(_ p: CBCharacteristicProperties) -> [String] {
        var out: [String] = []
        if p.contains(.read) { out.append("read") }
        if p.contains(.write) { out.append("write") }
        if p.contains(.writeWithoutResponse) { out.append("write-no-resp") }
        if p.contains(.notify) { out.append("notify") }
        if p.contains(.indicate) { out.append("indicate") }
        if p.contains(.broadcast) { out.append("broadcast") }
        if p.contains(.authenticatedSignedWrites) { out.append("signed-write") }
        if p.contains(.extendedProperties) { out.append("extended") }
        return out.isEmpty ? ["—"] : out
    }

    static func managerState(_ state: CBManagerState) -> String {
        switch state {
        case .poweredOn: return "включён"
        case .poweredOff: return "выключен"
        case .unauthorized: return "нет разрешения"
        case .unsupported: return "не поддерживается"
        case .resetting: return "сбрасывается"
        case .unknown: return "неизвестно"
        @unknown default: return "неизвестно"
        }
    }
}
