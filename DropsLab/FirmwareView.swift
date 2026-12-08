import SwiftUI
import UniformTypeIdentifiers

struct FirmwareView: View {
    @EnvironmentObject var ble: BLEManager
    @StateObject private var updater = FirmwareUpdater()
    @State private var dumpText = ""
    @State private var message: String?
    @State private var showImporter = false
    @State private var image: Data?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Этот экран пока не прошивает наушники. Он готовит почву: разбирает GATT-дамп и ищет OTA-сервис, чтобы понять протокол.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("1. Дамп") {
                    Button {
                        dumpText = ble.exportDump()
                        updater.loadDump(dumpText)
                    } label: {
                        Label("Взять дамп из подключённых наушников", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .disabled(ble.connectedID == nil)

                    TextEditor(text: $dumpText)
                        .font(.system(.caption2, design: .monospaced))
                        .frame(minHeight: 120)
                        .onChange(of: dumpText) { _, newValue in
                            if !newValue.isEmpty { updater.loadDump(newValue) }
                        }
                }

                Section("2. Что нашлось") {
                    LabeledContent("OTA-сервис", value: updater.descriptor.serviceUUID?.uuidString ?? "—")
                    LabeledContent("Control", value: updater.descriptor.controlUUID?.uuidString ?? "—")
                    LabeledContent("Data", value: updater.descriptor.dataUUID?.uuidString ?? "—")
                    LabeledContent("Status", value: updater.descriptor.statusUUID?.uuidString ?? "—")
                    Text(updater.phase)
                        .font(.footnote)
                        .foregroundStyle(updater.descriptor.isComplete ? .green : .secondary)
                }

                Section("3. Файл прошивки") {
                    Button {
                        showImporter = true
                    } label: {
                        Label(image == nil ? "Выбрать файл" : "Файл выбран (\(image?.count ?? 0) байт)",
                              systemImage: "doc.badge.plus")
                    }

                    Button {
                        do {
                            try updater.start(image: image)
                        } catch {
                            message = error.localizedDescription
                        }
                    } label: {
                        Label("Начать обновление", systemImage: "arrow.down.circle")
                    }
                    .disabled(!updater.descriptor.isComplete || image == nil)
                }

                Section("Почему нельзя просто залить файл") {
                    Text("""
                    Прошивка Дропс ставится только из приложения «Алиса AI». \
                    Публичной документации на сервис обновления нет, формат пакетов и \
                    адрес загрузки — закрытая часть Яндекса.

                    Запись в незнакомую OTA-характеристику вслепую с большой вероятностью \
                    превратит наушники в кирпич. Поэтому здесь стоит честный отказ вместо \
                    опасной догадки.
                    """)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Прошивка")
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.data],
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    image = try? Data(contentsOf: url)
                case .failure(let error):
                    message = error.localizedDescription
                }
            }
            .alert("Прошивка", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("Понятно", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }
}
