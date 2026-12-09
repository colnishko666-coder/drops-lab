import Foundation
import CoreBluetooth
import Combine

/// Owns the CBCentralManager and walks the GATT tree of one peripheral.
///
/// Design notes for the firmware work that comes later:
/// - The manager never writes to a characteristic on its own. Only `writeValue(_:to:)`
///   does, and it is gated behind `allowWrite`.
/// - `allowWrite` is false until the user flips the switch in the UI, and it stays
///   false for any characteristic that `looksLikeOTA` unless `allowOTAWrites` is on.
///   A stray write into an OTA characteristic is a reliable way to brick earbuds.
final class BLEManager: NSObject, ObservableObject {

    // MARK: Published state

    @Published private(set) var centralState: CBManagerState = .unknown
    @Published private(set) var devices: [DiscoveredDevice] = []
    @Published private(set) var isScanning = false

    @Published private(set) var connectedName: String?
    @Published private(set) var connectedID: UUID?
    @Published private(set) var services: [GATTServiceNode] = []

    @Published private(set) var batteryLevel: Int?
    @Published private(set) var deviceInfo: [String: String] = [:]

    @Published private(set) var log: [LogLine] = []

    /// Every frame seen on any notify channel, newest last.
    @Published private(set) var frames: [Frame] = []

    struct Frame: Identifiable {
        let id = UUID()
        let date: Date
        let characteristic: String
        /// Human-readable decoding: JSON summary or protobuf tree.
        let summary: String
        let raw: String
        let kind: Kind

        enum Kind: String {
            case json = "JSON"
            case proto = "PB"
            case raw = "RAW"
        }
    }

    /// Firmware version, as the Alice app reports it. Yandex exposes no version
    /// characteristic (there is no 180A service), so this cannot be read over BLE yet.
    /// The value is what the user saw in Alice → Дропс → шестерёнка → «Обновление ПО».
    @Published var firmwareVersion: String? = "1.44.1"

    /// Latest full status snapshot, decoded from the protobuf channel.
    @Published private(set) var deviceStatus: DropsProtocol.DeviceStatus?
    /// Noise mode from the short `f2{f1=N}` frame.
    ///
    /// The earbuds send this one immediately on connect, while the full snapshot with
    /// serials and firmware can be minutes away. Keeping it separate is why the screen
    /// can show the live mode at once instead of waiting for the next user action.
    @Published private(set) var liveNoise: DropsProtocol.NoiseMode?
    /// Current noise mode from whichever channel reported most recently.
    var noiseMode: DropsProtocol.NoiseMode? { liveNoise ?? deviceStatus?.noise }
    /// Most recent per-earbud charge reading, keyed by side.
    @Published private(set) var battery: [Int: Int] = [:]

    /// User-placed markers interleaved with the frame journal.
    ///
    /// Without these, a dump is a list of events with no idea what caused them: the
    /// frames arrive, but nobody knows which arrived because the user switched ANC and
    /// which because they took an earbud out. A marker is a timestamped note saying
    /// "from here on, everything that follows is a result of this action". That turns
    /// guesswork about protobuf field numbers into a real correlation.
    @Published private(set) var marks: [Mark] = []

    /// Number of characteristics currently subscribed. The UI shows this as a
    /// readiness light: markers tapped before a subscription is live are useless.
    @Published private(set) var subscribedCount = 0

    /// True when at least one notify channel is live, i.e. a marker will be followed
    /// by real frames.
    var isListening: Bool { subscribedCount > 0 }

    struct Mark: Identifiable {
        let id = UUID()
        let date: Date
        let label: String
    }

    /// Records a marker at the current moment.
    func mark(_ label: String) {
        if !isListening {
            append(.error, "Метка «\(label)» поставлена без подписки — кадров под ней не будет")
        }
        marks.append(Mark(date: Date(), label: label))
        append(.info, "★ МЕТКА: \(label)")
    }

    func clearMarks() {
        marks.removeAll()
    }

    /// Manual write gate. Off by default, on purpose.
    @Published var allowWrite = false
    /// Second gate, only for characteristics that look like OTA endpoints.
    @Published var allowOTAWrites = false

    struct LogLine: Identifiable {
        let id = UUID()
        let date: Date
        let direction: Direction
        let text: String

        enum Direction: String {
            case info = "·"
            case tx = "→"
            case rx = "←"
            case error = "!"
        }
    }

    // MARK: Private

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var current: CBPeripheral?
    private var characteristicRefs: [String: CBCharacteristic] = [:]
    /// UUIDs of characteristics confirmed as notifying.
    private var subscribed: Set<String> = []
    /// Pending post-connect read pass, so several discoveries schedule only one.
    private var stateRefreshWorkItem: DispatchWorkItem?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: Scanning

    func startScan() {
        guard central.state == .poweredOn else {
            append(.error, "Bluetooth не готов: \(GATTNames.managerState(central.state))")
            return
        }
        devices.removeAll()
        peripherals.removeAll()
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        isScanning = true
        append(.info, "Сканирование запущено")
    }

    func stopScan() {
        central.stopScan()
        isScanning = false
        append(.info, "Сканирование остановлено")
    }

    // MARK: Connection

    func connect(_ device: DiscoveredDevice) {
        guard let peripheral = peripherals[device.id] else { return }
        stopScan()
        disconnect()
        current = peripheral
        peripheral.delegate = self
        connectedName = device.name
        connectedID = device.id
        services.removeAll()
        characteristicRefs.removeAll()
        subscribed.removeAll()
        subscribedCount = 0
        deviceStatus = nil
        liveNoise = nil
        battery.removeAll()
        batteryLevel = nil
        deviceInfo.removeAll()
        append(.info, "Подключение к \(device.name)…")
        central.connect(peripheral, options: nil)
    }

    func disconnect() {
        stateRefreshWorkItem?.cancel()
        stateRefreshWorkItem = nil
        if let current {
            central.cancelPeripheralConnection(current)
            append(.info, "Отключение от \(current.name ?? "устройства")")
        }
        current = nil
        connectedName = nil
        connectedID = nil
        services.removeAll()
        characteristicRefs.removeAll()
        subscribed.removeAll()
        subscribedCount = 0
        deviceStatus = nil
        liveNoise = nil
        battery.removeAll()
    }

    // MARK: Reading

    /// Re-reads every readable characteristic. Read-only, always safe.
    func readAll() {
        guard let current, current.state == .connected else { return }
        for service in current.services ?? [] {
            for characteristic in service.characteristics ?? [] where characteristic.properties.contains(.read) {
                current.readValue(for: characteristic)
            }
        }
        append(.info, "Запрошено чтение всех читаемых характеристик")
    }

    /// Subscribes to every notifying characteristic. Safe: notifications are inbound only.
    func subscribeAll() {
        guard let current, current.state == .connected else { return }
        for service in current.services ?? [] {
            for characteristic in service.characteristics ?? [] where characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                current.setNotifyValue(true, for: characteristic)
            }
        }
        append(.info, "Подписка на все notify/indicate")
    }

    // MARK: Writing (gated)

    func writeValue(_ data: Data, to characteristicID: String) {
        guard let current, let characteristic = characteristicRefs[characteristicID] else { return }
        guard allowWrite else {
            append(.error, "Запись запрещена: включите тумблер «Разрешить запись»")
            return
        }
        let node = services.flatMap(\.characteristics).first { $0.uuid == characteristicID }
        if node?.looksLikeOTA == true && !allowOTAWrites {
            append(.error, "Похоже на OTA-характеристику. Нужен второй тумблер, чтобы писать сюда.")
            return
        }
        let type: CBCharacteristicWriteType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        current.writeValue(data, for: characteristic, type: type)
        append(.tx, "\(characteristicID) ← \(data.hexString)")
    }

    // MARK: Log

    /// Classifies one inbound frame and files it in the journal.
    ///
    /// Two different protocols ride on this device at once, which is why both are tried:
    /// `EA85AA00-…-EE16` speaks JSON, `14BFA8AF-…-8A97` speaks protobuf. Anything that
    /// is neither is kept as raw hex so a new channel cannot slip past unnoticed.
    private func record(_ uuid: String, data: Data) {
        let frame: Frame
        if let summary = ProtocolJSON.summary(data) {
            frame = Frame(date: Date(), characteristic: uuid, summary: summary,
                          raw: data.hexString, kind: .json)
        } else if let decoded = ProtoDecode.dropsFrame(data) {
            let body = ProtoDecode.body(decoded)
            let event = DropsProtocol.event(decoded)
            frame = Frame(date: Date(), characteristic: uuid,
                          summary: "\(event) | " + ProtoDecode.compact(body),
                          raw: data.hexString, kind: .proto)
        } else {
            frame = Frame(date: Date(), characteristic: uuid, summary: data.hexString,
                          raw: data.hexString, kind: .raw)
        }
        frames.append(frame)
        if frames.count > 800 { frames.removeFirst(frames.count - 800) }
        append(.info, "\(frame.kind.rawValue): \(frame.summary)")

        // Fold recognised protobuf events into the live device state.
        if case let .proto = frame.kind, let decoded = ProtoDecode.dropsFrame(data) {
            switch DropsProtocol.event(decoded) {
            case .deviceStatus(let status):
                deviceStatus = status
                if let mode = status.noise { liveNoise = mode }
                // The snapshot repeats the charge in f1.f2 (61, then 60, 59, 58 as it
                // drains). Using it as a fallback means the number still appears if the
                // short charge frame is missed because the subscription came late.
                if let percent = status.batteryField2 { battery[0] = percent }
            case .noiseModeChanged(let mode): liveNoise = mode
            case .battery(let percent): battery[0] = percent
            default: break
            }
        }
    }

    private func append(_ direction: LogLine.Direction, _ text: String) {
        let line = LogLine(date: Date(), direction: direction, text: text)
        log.append(line)
        if log.count > 2000 { log.removeFirst(log.count - 2000) }
    }

    /// Plain-text dump of the whole walk, in the shape used by nRF Connect.
    /// This is what to paste back for the OTA protocol analysis.
    func exportDump() -> String {
        var out = "# Drops Lab GATT dump\n"
        out += "# device: \(connectedName ?? "—")\n"
        out += "# date: \(ISO8601DateFormatter().string(from: Date()))\n"
        out += "# firmware: \(firmwareVersion ?? deviceInfo["Firmware Revision String"] ?? "—")\n"
        out += "# battery: \(batteryLevel.map(String.init) ?? "—")\n\n"

        for service in services {
            out += "SERVICE \(service.uuid)  \(service.name)\(service.isStandard ? "" : "  [VENDOR]")\n"
            for characteristic in service.characteristics {
                out += "  CHAR \(characteristic.uuid)  \(characteristic.name)\n"
                out += "    props: \(characteristic.properties.joined(separator: ", "))\n"
                if let value = characteristic.value {
                    out += "    value: \(value)\n"
                }
                for descriptor in characteristic.descriptors {
                    out += "    desc: \(descriptor)\n"
                }
            }
            out += "\n"
        }

        out += "\n# timeline (marks and frames in one stream, oldest first)\n"
        out += timelineText()

        out += "\n# log\n"
        for line in log {
            out += "\(line.direction.rawValue) \(line.text)\n"
        }
        return out
    }

    /// Merges marks and frames into one chronological stream.
    ///
    /// This is the part that makes a dump analysable: a marker says what the user did,
    /// and every frame under it is what the earbuds answered. Reading the two lists
    /// separately would leave the pairing to guesswork.
    private func timelineText() -> String {
        struct Entry {
            let date: Date
            let text: String
        }
        var entries: [Entry] = []
        for frame in frames {
            entries.append(Entry(date: frame.date,
                                 text: "  [\(frame.kind.rawValue)] \(frame.summary)"))
        }
        for mark in marks {
            entries.append(Entry(date: mark.date, text: "★ МЕТКА: \(mark.label)"))
        }
        entries.sort { $0.date < $1.date }

        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return entries
            .map { "\(formatter.string(from: $0.date)) \($0.text)" }
            .joined(separator: "\n")
    }

    func clearLog() {
        log.removeAll()
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEManager: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        centralState = central.state
        append(.info, "Состояние Bluetooth: \(GATTNames.managerState(central.state))")
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name
            ?? "Без имени"

        var advertised: [String] = []
        if let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] {
            advertised = services.map(\.uuidString)
        }
        if let overflow = advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] {
            advertised += overflow.map { $0.uuidString + " (overflow)" }
        }
        if let tx = advertisementData[CBAdvertisementDataTxPowerLevelKey] as? NSNumber {
            advertised.append("tx \(tx.intValue) dBm")
        }
        if advertisementData[CBAdvertisementDataIsConnectable] as? Bool == true {
            advertised.append("connectable")
        }

        peripherals[peripheral.identifier] = peripheral

        let entry = DiscoveredDevice(
            id: peripheral.identifier,
            name: name,
            rssi: RSSI.intValue,
            advertised: advertised
        )

        if let index = devices.firstIndex(where: { $0.id == entry.id }) {
            devices[index] = entry
        } else {
            devices.append(entry)
            append(.info, "Найдено: \(name) (\(RSSI.intValue) dBm)")
        }
        devices.sort { $0.rssi > $1.rssi }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        append(.info, "Подключено: \(peripheral.name ?? "—")")
        connectedName = peripheral.name ?? connectedName
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        append(.error, "Не удалось подключиться: \(error?.localizedDescription ?? "—")")
        current = nil
        connectedName = nil
        connectedID = nil
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        append(.info, "Отключено\(error.map { ": \($0.localizedDescription)" } ?? "")")
        current = nil
        connectedName = nil
        connectedID = nil
    }
}

// MARK: - CBPeripheralDelegate

extension BLEManager: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            append(.error, "Ошибка обнаружения сервисов: \(error.localizedDescription)")
            return
        }
        for service in peripheral.services ?? [] {
            let node = GATTServiceNode(
                uuid: service.uuid.uuidString,
                name: GATTNames.service(service.uuid)
            )
            services.append(node)
            peripheral.discoverCharacteristics(nil, for: service)
        }
        append(.info, "Сервисов найдено: \(services.count)")
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        if let error {
            append(.error, "Ошибка характеристик: \(error.localizedDescription)")
            return
        }
        guard let node = services.first(where: { $0.uuid == service.uuid.uuidString }) else { return }

        for characteristic in service.characteristics ?? [] {
            let charNode = GATTCharacteristicNode(
                uuid: characteristic.uuid.uuidString,
                name: GATTNames.characteristic(characteristic.uuid),
                properties: GATTNames.property(characteristic.properties),
                rawProperties: characteristic.properties
            )
            node.characteristics.append(charNode)
            characteristicRefs[characteristic.uuid.uuidString] = characteristic

            if !characteristic.properties.intersection([.read, .notify, .indicate]).isEmpty {
                peripheral.discoverDescriptors(for: characteristic)
            }
            if characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
            // Subscribe automatically instead of waiting for a button.
            //
            // A capture was lost because the user placed every action marker while the
            // app had not subscribed yet: the marks were recorded, the earbuds' answers
            // never arrived, and the dump had eight labels over an empty journal. The
            // app knows a notifying characteristic the moment it discovers it, so asking
            // the user to also press "subscribe" is a trap. Subscribe here, always.
            if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }

        // Nudge the device once the tree is walked.
        //
        // The earbuds push their charge and noise mode a few seconds after connecting,
        // but only to a subscriber that is already in place. If the phone was slow to
        // discover services, those one-off pushes can land before the subscription and
        // are then lost for the rest of the session — which looks like "connected, but
        // nothing shows". A read pass afterwards is harmless and often shakes the state
        // loose again.
        scheduleStateRefresh()
    }

    /// One deferred read pass per connection, not per characteristic.
    private func scheduleStateRefresh() {
        stateRefreshWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let current = self.current, current.state == .connected else { return }
            self.readAll()
        }
        stateRefreshWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverDescriptorsFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let node = services
            .flatMap(\.characteristics)
            .first(where: { $0.uuid == characteristic.uuid.uuidString }) else { return }

        node.descriptors = (characteristic.descriptors ?? []).map {
            "\($0.uuid.uuidString) \(GATTNames.descriptor($0.uuid))"
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        let hex = data.hexString

        services
            .flatMap(\.characteristics)
            .first { $0.uuid == characteristic.uuid.uuidString }?
            .value = hex

        append(.rx, "\(characteristic.uuid.uuidString) → \(hex)")

        record(characteristic.uuid.uuidString, data: data)

        // Well-known values worth decoding for a human.
        if characteristic.uuid == CBUUID(string: "2A19"), let first = data.first {
            batteryLevel = Int(first)
            append(.info, "Заряд: \(first)%")
        }

        if characteristic.uuid == CBUUID(string: "2A26") || characteristic.uuid == CBUUID(string: "2A24") || characteristic.uuid == CBUUID(string: "2A29") || characteristic.uuid == CBUUID(string: "2A25") {
            let key = GATTNames.characteristic(characteristic.uuid)
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters) ?? hex
            deviceInfo[key] = text
            append(.info, "\(key): \(text)")
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            append(.error, "Запись не удалась: \(error.localizedDescription)")
        } else {
            append(.info, "Запись подтверждена: \(characteristic.uuid.uuidString)")
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            append(.error, "Подписка не удалась: \(error.localizedDescription)")
        } else {
            append(.info, "Подписка \(characteristic.isNotifying ? "включена" : "выключена"): \(characteristic.uuid.uuidString)")
            // Track subscriptions by UUID: the callback is the only trustworthy source,
            // since setNotifyValue can fail silently on some peripherals.
            let uuid = characteristic.uuid.uuidString
            if characteristic.isNotifying {
                subscribed.insert(uuid)
            } else {
                subscribed.remove(uuid)
            }
            subscribedCount = subscribed.count
        }
    }
}

// MARK: - Helpers

extension Data {
    var hexString: String {
        map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
