import Foundation
import CoreBluetooth
import Combine

/// Firmware update layer, built so that the protocol can be filled in from a GATT dump
/// without touching the rest of the app.
///
/// What is known today (December 2026):
/// - Yandex ships firmware only through the Alice AI app.
/// - No public GATT/OTA documentation, no reverse-engineered repository, no chip ID.
/// - So `OTADescriptor` starts empty and is populated by `OTADescriptor.from(dump:)`
///   once the real UUIDs are known.
///
/// The pipeline is a standard two-phase OTA (the shape most TWS chipsets use):
///   1. control  — tell the earbud an update is coming, send size/hash, get a go-ahead
///   2. data     — stream chunks, wait for acks, then request verify + reboot
/// Until the real characteristic map exists, `FirmwareUpdater` refuses to run rather
/// than guess. Guessing at a flash protocol is how devices get bricked.
struct OTADescriptor {
    var serviceUUID: CBUUID?
    var controlUUID: CBUUID?
    var dataUUID: CBUUID?
    var statusUUID: CBUUID?

    /// Chunk size to use once the protocol is known. 20 is the BLE 4.0 default that
    /// always works; real values depend on MTU negotiation.
    var chunkSize: Int = 20

    var isComplete: Bool {
        serviceUUID != nil && controlUUID != nil && dataUUID != nil
    }

    /// Reads a dump produced by `BLEManager.exportDump()` and tries to locate the OTA
    /// endpoint inside it.
    ///
    /// Vendor characteristics almost never carry a telling name, so the parser works
    /// from properties first and from names only as a hint:
    /// - the block is a vendor service (not in the Bluetooth SIG list);
    /// - a write + notify characteristic is the natural control/status pair;
    /// - of two writable characteristics, the first is control, the second is data;
    /// - a notify-only characteristic is the status channel.
    ///
    /// This is a heuristic, not a protocol. It says "this looks like OTA", and the
    /// caller still has to confirm on real hardware before writing anything.
    static func from(dump: String) -> OTADescriptor {
        var descriptor = OTADescriptor()

        struct Char {
            let uuid: String
            var props: String
        }
        var blocks: [(service: String, isVendor: Bool, chars: [Char])] = []
        var current: Int?

        for line in dump.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()

            if trimmed.hasPrefix("SERVICE ") {
                let parts = trimmed.split(separator: " ")
                guard parts.count >= 2 else { continue }
                let isVendor = trimmed.contains("[VENDOR]")
                    || lower.contains("ota") || lower.contains("dfu") || lower.contains("fota")
                blocks.append((String(parts[1]), isVendor, []))
                current = blocks.count - 1
            } else if trimmed.hasPrefix("CHAR "), let index = current {
                let parts = trimmed.split(separator: " ")
                guard parts.count >= 2 else { continue }
                blocks[index].chars.append(Char(uuid: String(parts[1]), props: ""))
            } else if trimmed.hasPrefix("props:"), let index = current,
                      !blocks[index].chars.isEmpty {
                let props = trimmed.replacingOccurrences(of: "props:", with: "")
                    .trimmingCharacters(in: .whitespaces)
                blocks[index].chars[blocks[index].chars.count - 1].props = props.lowercased()
            }
        }

        // Prefer a block whose service name hints at OTA, else the first vendor block
        // that actually contains writable characteristics.
        let candidates = blocks.filter { block in
            block.isVendor && block.chars.contains { $0.props.contains("write") }
        }
        let hinted = candidates.first { block in
            let l = block.service.lowercased()
            return l.contains("ota") || l.contains("dfu") || l.contains("fota")
        }
        guard let block = hinted ?? candidates.first else { return descriptor }

        descriptor.serviceUUID = CBUUID(string: block.service)

        let writable = block.chars.filter { $0.props.contains("write") }
        let notifying = block.chars.filter { $0.props.contains("notify") || $0.props.contains("indicate") }

        // A single char that both writes and notifies is the classic control channel.
        let control = writable.first { $0.props.contains("notify") || $0.props.contains("indicate") }
            ?? writable.first
        descriptor.controlUUID = control.flatMap { CBUUID(string: $0.uuid) }

        // Data: the next writable one, if the block has more than one.
        let data = writable.first { $0.uuid != control?.uuid }
        descriptor.dataUUID = data.flatMap { CBUUID(string: $0.uuid) }

        // Status: a notify channel that is not the control one.
        let status = notifying.first { $0.uuid != control?.uuid }
        descriptor.statusUUID = status.flatMap { CBUUID(string: $0.uuid) }

        return descriptor
    }
}

enum OTAError: LocalizedError {
    case descriptorIncomplete
    case notConnected
    case noFirmwareImage
    case aborted(String)

    var errorDescription: String? {
        switch self {
        case .descriptorIncomplete:
            return "OTA-протокол ещё не известен: нужен дамп GATT, чтобы определить UUID."
        case .notConnected:
            return "Нет подключения к наушникам."
        case .noFirmwareImage:
            return "Файл прошивки не выбран."
        case .aborted(let reason):
            return "Обновление прервано: \(reason)"
        }
    }
}

/// Orchestrates an update. Intentionally inert until `descriptor.isComplete`.
final class FirmwareUpdater: ObservableObject {

    @Published var descriptor = OTADescriptor()
    @Published private(set) var progress: Double = 0
    @Published private(set) var phase: String = "Ожидание"
    @Published private(set) var isRunning = false

    /// Loads a dump produced by `BLEManager.exportDump()` and tries to locate OTA.
    func loadDump(_ text: String) {
        descriptor = OTADescriptor.from(dump: text)
        // The heuristic will always "find" a control/data pair in a vendor service,
        // because every Drops service looks like that. So the message must not claim
        // success: recognising a shape is not recognising a flash protocol.
        phase = descriptor.isComplete
            ? "Похожие характеристики есть, но это команды, а не загрузчик. Прошивка по BLE не идёт."
            : "OTA-сервиса в дампе нет"
    }

    func start(image: Data?) throws {
        guard descriptor.isComplete else { throw OTAError.descriptorIncomplete }
        guard let image, !image.isEmpty else { throw OTAError.noFirmwareImage }
        throw OTAError.aborted("реализация записи ждёт подтверждённого протокола")
    }
}
