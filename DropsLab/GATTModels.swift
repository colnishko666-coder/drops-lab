import Foundation
import CoreBluetooth
import Combine

/// One service found on the peripheral.
final class GATTServiceNode: ObservableObject, Identifiable {
    let id = UUID()
    let uuid: String
    let name: String
    @Published var characteristics: [GATTCharacteristicNode] = []

    init(uuid: String, name: String) {
        self.uuid = uuid
        self.name = name
    }

    var isStandard: Bool { GATTNames.isStandardService(uuid) }
}

/// One characteristic inside a service.
final class GATTCharacteristicNode: ObservableObject, Identifiable {
    let id = UUID()
    let uuid: String
    let name: String
    let properties: [String]
    let rawProperties: CBCharacteristicProperties

    @Published var value: String?
    @Published var descriptors: [String] = []

    init(uuid: String,
         name: String,
         properties: [String],
         rawProperties: CBCharacteristicProperties) {
        self.uuid = uuid
        self.name = name
        self.properties = properties
        self.rawProperties = rawProperties
    }

    var canRead: Bool { rawProperties.contains(.read) }
    var canWrite: Bool { rawProperties.contains(.write) || rawProperties.contains(.writeWithoutResponse) }
    var canNotify: Bool { rawProperties.contains(.notify) || rawProperties.contains(.indicate) }

    /// True for the characteristics whose write would be destructive in an OTA context.
    var looksLikeOTA: Bool {
        let lower = (name + " " + uuid).lowercased()
        return lower.contains("ota") || lower.contains("dfu") || lower.contains("fota")
            || lower.contains("update") || lower.contains("firmware") || lower.contains("flash")
    }
}

struct DiscoveredDevice: Identifiable, Hashable {
    let id: UUID
    var name: String
    var rssi: Int
    var advertised: [String]
}
