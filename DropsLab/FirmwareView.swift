import SwiftUI
import UniformTypeIdentifiers

/// Firmware screen. It states what is known and refuses what cannot be done, on purpose.
///
/// The tempting version of this screen has a big "update" button. Building that button
/// would mean guessing at a flash protocol, and a wrong guess on a flash write bricks
/// the earbuds — there is no recovery path, since the only recovery tool is the vendor
/// app that would already have failed. So the honest screen is this one.
struct FirmwareView: View {
    @EnvironmentObject var ble: BLEManager
    @StateObject private var updater = FirmwareUpdater()
    @State private var dumpText = ""
    @State private var showImporter = false
    @State private var image: Data?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.shield.fill")
                            .foregroundStyle(.orange)
                        Text("Прошивать нельзя. Ниже — почему, по пунктам, а не «потому что сложно».")
                            .font(.footnote)
                    }
                }

                Section("Что уже известно") {
                    LabeledContent("Канал команд", value: "14BFA8AF … 8A96")
                    LabeledContent("Формат кадров", value: "protobuf, проверен")
                    LabeledContent("Прошивка наушников", value: earbudFirmware)
                    LabeledContent("Прошивка кейса", value: caseFirmware)
                    LabeledContent("Найдено OTA", value: "нет")
                }

                Section("Почему это не блокирует, а защищает") {
                    Text("""
                    1. Сервиса обновления в GATT нет. Всё, что наушники отдают, — это три \
                    сервиса: команды, JSON-статистика и идентификатор. Ни одной \
                    характеристики, похожей на загрузчик прошивки.

                    2. Прошивка приходит не по Bluetooth. Приложение Алиса качает файл из \
                    облака Яндекса и отдаёт наушникам только команду «начинай». Значит \
                    даже с идеальным реверсом BLE файл взять негде.

                    3. Файл подписан. Загрузчик проверяет подпись ключом Яндекса. Свою \
                    прошивку собрать можно, поставить — нет.

                    4. Ошибка необратима. Неверная запись во флеш не оставляет пути назад: \
                    восстанавливать пришлось бы тем же приложением, которое сломалось.
                    """)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                Section("Что имеет смысл делать вместо этого") {
                    Row(title: "Переименовать кодовое слово",
                        detail: "Невозможно без прошивки: детектор живёт в чипе наушников. Обход — слушатель на телефоне, вкладка «Валера».")
                    Row(title: "Управлять наушниками",
                        detail: "Уже работает: шумодав, заряд, кнопки, кейс. Вкладка «Протокол».")
                    Row(title: "Свои пункты настройки",
                        detail: "Реально: эквалайзер, автопауза, мультипоинт — если найдём их команды тем же способом, что и шумодав.")
                }

                Section {
                    Button {
                        dumpText = ble.exportDump()
                        updater.loadDump(dumpText)
                    } label: {
                        Label("Взять дамп из подключённых наушников", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .disabled(ble.connectedID == nil)

                    TextEditor(text: $dumpText)
                        .font(.system(.caption2, design: .monospaced))
                        .frame(minHeight: 110)
                        .onChange(of: dumpText) { _, newValue in
                            if !newValue.isEmpty { updater.loadDump(newValue) }
                        }

                    Text(updater.phase)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Дамп для анализа")
                } footer: {
                    Text("Дамп всё ещё полезен: в нём видно, что наушники присылают при обновлении из Алисы.")
                }

                Section("Файл прошивки") {
                    Button {
                        showImporter = true
                    } label: {
                        Label(image == nil ? "Выбрать файл" : "Выбран (\(image?.count ?? 0) байт)",
                              systemImage: "doc.badge.plus")
                    }

                    Button {
                    } label: {
                        Label("Начать обновление", systemImage: "arrow.down.circle")
                    }
                    .disabled(true)

                    Text("Кнопка отключена намеренно: протокол записи флеша неизвестен.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Прошивка")
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.data],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    image = try? Data(contentsOf: url)
                }
            }
        }
    }

    private var earbudFirmware: String {
        ble.deviceStatus?.units.first { $0.role != "кейс" }?.firmware ?? "—"
    }

    private var caseFirmware: String {
        ble.deviceStatus?.units.first { $0.role == "кейс" }?.firmware ?? "—"
    }

    private struct Row: View {
        let title: String
        let detail: String

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}