import SwiftUI
import CoreBluetooth

struct ScannerView: View {
    @EnvironmentObject var ble: BLEManager
    @State private var showDump = false
    @State private var showLog = false

    var body: some View {
        NavigationStack {
            List {
                statusSection
                if ble.connectedID == nil {
                    deviceSection
                } else {
                    gattSection
                }
            }
            .navigationTitle("Drops Lab")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showDump = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(ble.connectedID == nil)
                }
            }
            .sheet(isPresented: $showDump) {
                DumpView(text: ble.exportDump())
            }
            .sheet(isPresented: $showLog) {
                LogView()
            }
            .safeAreaInset(edge: .bottom) {
                bottomBar
            }
        }
    }

    private var statusSection: some View {
        Section {
            HStack {
                Circle()
                    .fill(ble.centralState == .poweredOn ? .green : .orange)
                    .frame(width: 10, height: 10)
                Text("Bluetooth: \(GATTNames.managerState(ble.centralState))")
                    .font(.subheadline)
            }
            if let name = ble.connectedName {
                LabeledContent("Подключено", value: name)
                if let battery = ble.batteryLevel {
                    LabeledContent("Заряд", value: "\(battery)%")
                }
                if let firmware = ble.deviceInfo["Firmware Revision String"] {
                    LabeledContent("Прошивка", value: firmware)
                }
                if let model = ble.deviceInfo["Model Number String"] {
                    LabeledContent("Модель", value: model)
                }
            }
        }
    }

    private var deviceSection: some View {
        Section("Найденные устройства") {
            if ble.devices.isEmpty {
                Text(ble.isScanning ? "Ищу…" : "Нажмите «Сканировать»")
                    .foregroundStyle(.secondary)
            }
            ForEach(ble.devices) { device in
                Button {
                    ble.connect(device)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(device.name).font(.headline)
                            Spacer()
                            Text("\(device.rssi) dBm")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !device.advertised.isEmpty {
                            Text(device.advertised.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var gattSection: some View {
        Group {
            Section("Действия") {
                Button("Прочитать всё (безопасно)") { ble.readAll() }
                Button("Подписаться на notify") { ble.subscribeAll() }
                Toggle("Разрешить запись", isOn: $ble.allowWrite)
                if ble.allowWrite {
                    Toggle("Разрешить запись в OTA", isOn: $ble.allowOTAWrites)
                        .tint(.red)
                }
                Button("Показать лог", action: { showLog = true })
                Button("Отключиться", role: .destructive) { ble.disconnect() }
            }

            ForEach(ble.services) { service in
                ServiceSection(service: service)
            }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                ble.isScanning ? ble.stopScan() : ble.startScan()
            } label: {
                Label(ble.isScanning ? "Стоп" : "Сканировать",
                      systemImage: ble.isScanning ? "stop.circle" : "magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
        }
        .padding()
        .background(.bar)
    }
}

/// Observes one service directly: characteristics are discovered asynchronously and
/// are published on the node, not on the parent array, so the parent alone would never
/// refresh this section.
struct ServiceSection: View {
    @ObservedObject var service: GATTServiceNode

    var body: some View {
        Section {
            if service.characteristics.isEmpty {
                Text("Читаю характеристики…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(service.characteristics) { characteristic in
                CharacteristicRow(node: characteristic)
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                Text(service.name)
                    .foregroundStyle(service.isStandard ? Color.secondary : Color.purple)
                Text(service.uuid)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct CharacteristicRow: View {
    @ObservedObject var node: GATTCharacteristicNode

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(node.name)
                    .font(.subheadline)
                    .foregroundStyle(node.looksLikeOTA ? .red : .primary)
                Spacer()
                if node.looksLikeOTA {
                    Text("OTA?")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.red.opacity(0.2), in: Capsule())
                        .foregroundStyle(.red)
                }
            }
            Text(node.uuid)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(node.properties.joined(separator: " · "))
                .font(.caption2)
                .foregroundStyle(.blue)
            if let value = node.value {
                Text(value)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.green)
            }
            ForEach(node.descriptors, id: \.self) { descriptor in
                Text(descriptor)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
