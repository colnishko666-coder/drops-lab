import SwiftUI

/// Live view of both protocols the Drops speak, plus a gated command console.
///
/// There are two independent wire formats on one device:
/// - `EA85AA00-…-EE16` — JSON. Readable as-is.
/// - `14BFA8AF-…-8A97` — protobuf behind a small frame header.
/// Both are journalled here side by side, which is how the field numbers of the
/// protobuf channel get their meaning: correlate them with the JSON events.
struct ProtocolView: View {
    @EnvironmentObject var ble: BLEManager
    @State private var command = ""
    @State private var sent: String?
    @State private var filter: Filter = .all
    @State private var candidateIndex = 0
    @State private var commandResult: String?

    private let jsonWriteUUID = "EA85AA00-E701-4D5D-96B9-F38AE3D7EE17"
    private let protoWriteUUID = "14BFA8AF-F184-4487-BA10-C23450958A96"

    enum Filter: String, CaseIterable {
        case all = "Все"
        case json = "JSON"
        case proto = "PB"
    }

    /// Markers the user taps before acting. Ordered by how often they are needed.
    private var markerGroups: [(title: String, items: [String])] {
        [
            ("Шумодав", ["Активно", "Прозрачно", "Адаптивно", "Выключить"]),
            ("Наушники", ["Надел левый", "Снял левый", "Надел правый", "Снял правый",
                          "В кейс", "Из кейса"]),
            ("Кнопки", ["Кнопка левый", "Кнопка правый", "Играет", "Пауза"]),
            ("Алиса", ["Позвал Алису", "Голосовая команда", "Звонок"]),
        ]
    }

    private var visibleFrames: [BLEManager.Frame] {
        switch filter {
        case .all: return ble.frames
        case .json: return ble.frames.filter { $0.kind == .json }
        case .proto: return ble.frames.filter { $0.kind == .proto }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // The one thing that silently ruins a capture: acting before the
                    // subscription is live. Say it loudly, in colour, at the top.
                    HStack(spacing: 8) {
                        Image(systemName: ble.isListening ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(ble.isListening ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ble.isListening ? "Слушаю наушники" : "Ещё не слушаю")
                                .font(.subheadline.bold())
                            Text(ble.isListening
                                 ? "Каналов активно: \(ble.subscribedCount). Можно ставить метки."
                                 : "Подключитесь и подождите пару секунд. Метки сейчас пройдут впустую.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text("Наушники говорят на двух протоколах сразу: JSON на EA85AA00 и protobuf на 14BFA8AF.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    if let noise = ble.noiseMode {
                        LabeledContent("Шумодав", value: noise.title)
                    }
                    if let charge = ble.battery[0] {
                        LabeledContent("Заряд", value: "\(charge)%")
                    }
                    if let status = ble.deviceStatus {
                        ForEach(status.units, id: \.serial) { unit in
                            LabeledContent(unit.role.capitalized,
                                           value: "\(unit.serial) · fw \(unit.firmware)")
                        }
                        if let phone = status.phoneName {
                            LabeledContent("Телефон", value: phone)
                        }
                    } else {
                        Text("Статус появится, как только наушники его пришлют.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Состояние наушников")
                }

                Section {
                    Text("Нажмите метку прямо перед действием, потом сделайте его. Всё, что придёт после — ответ на это действие.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(markerGroups, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.title)
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                            // Wrapping button cloud: markers are tapped often, so they
                            // need to be reachable in one thumb press, not in a menu.
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 6)],
                                      alignment: .leading, spacing: 6) {
                                ForEach(group.items, id: \.self) { item in
                                    Button(item) {
                                        ble.mark("\(group.title): \(item)")
                                    }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    HStack {
                        LabeledContent("Меток", value: "\(ble.marks.count)")
                        Button("Сбросить", role: .destructive) { ble.clearMarks() }
                            .disabled(ble.marks.isEmpty)
                    }
                    .font(.caption)
                } header: {
                    Text("Метки действий")
                }

                Section("Журнал кадров") {
                    Picker("Фильтр", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if visibleFrames.isEmpty {
                        Text("Пока пусто. Подключитесь и включите notify.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visibleFrames.reversed()) { frame in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(frame.kind.rawValue)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(frame.kind == .json ? Color.green.opacity(0.2) : Color.blue.opacity(0.2))
                                    .clipShape(Capsule())
                                Text(frame.date.formatted(date: .omitted, time: .standard))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(frame.summary)
                                .font(.system(.caption2, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }

                Section {
                    LabeledContent("Версия прошивки", value: ble.firmwareVersion ?? "—")
                    TextField("например 1.44.1", text: Binding(
                        get: { ble.firmwareVersion ?? "" },
                        set: { ble.firmwareVersion = $0.isEmpty ? nil : $0 }
                    ))
                    .font(.system(.caption, design: .monospaced))
                    .autocorrectionDisabled()
                    Text("Версия видна только в приложении Алиса. Впишите её сюда — она попадёт в дамп.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Прошивка")
                }

                Section {
                    Text("Команда уходит в 14BFA8AF-…-8A96. Её байты совпадают с настоящим кадром наушников — кроме номера режима. Принимают ли они её как команду, покажет только опыт.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    ForEach(DropsProtocol.NoiseMode.allCases, id: \.self) { mode in
                        Button {
                            sendNoise(mode)
                        } label: {
                            HStack {
                                Text(mode.title)
                                Spacer()
                                if ble.noiseMode == mode {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.green)
                                }
                            }
                        }
                        .disabled(!ble.allowWrite || !ble.isListening)
                    }

                    Picker("Вариант", selection: $candidateIndex) {
                        ForEach(0..<DropsCommand.noiseCandidates(.active).count, id: \.self) { i in
                            Text(DropsCommand.noiseCandidates(.active)[i].name).tag(i)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!ble.allowWrite)

                    if let commandResult {
                        Text(commandResult)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Управление шумодавом")
                } footer: {
                    Text("Первый вариант «точная» — это кадр шумодава ровно в том виде, в каком его присылают сами наушники, с заменённым номером режима. Остальные три — более ранние догадки. Включите запись, нажмите режим и подождите шесть секунд: приложение само скажет, сменился ли режим.")
                }

                Section {
                    Toggle("Разрешить запись", isOn: $ble.allowWrite)
                    TextField("{\"event\":\"...\"}", text: $command, axis: .vertical)
                        .font(.system(.caption, design: .monospaced))
                        .lineLimit(3...6)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .disabled(!ble.allowWrite)
                    Button {
                        sendCommand()
                    } label: {
                        Label("Отправить", systemImage: "paperplane")
                    }
                    .disabled(!ble.allowWrite || command.isEmpty)
                    if let sent {
                        Text(sent)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Консоль JSON")
                } footer: {
                    Text("Команды пишутся в \(jsonWriteUUID). Незнакомая команда может навредить наушникам — отправляйте только то, что понятно.")
                }

                Section("Что уже известно") {
                    LabeledContent("JSON-канал", value: "EA85AA00 … EE16 / EE17")
                    LabeledContent("PB-канал", value: "14BFA8AF … 8A97 / 8A96")
                    LabeledContent("event", value: "stev — состояние")
                    LabeledContent("side", value: "l / r")
                    LabeledContent("sid / sibsid", value: "сессии наушников")
                    LabeledContent("evfld.btcon", value: "подключение к телефону")
                    LabeledContent("evfld.mac", value: "MAC телефона")
                    LabeledContent("PB префикс", value: "00 22, затем длина")
                    LabeledContent("PB тело", value: "f1{f8{f1 f2 f3}}")
                }
            }
            .navigationTitle("Протокол")
        }
    }

    /// Sends one noise-mode candidate to the protobuf write characteristic.
    ///
    /// The earbuds are the judge, so this does not just fire and forget: it remembers the
    /// mode before the write, waits for the device to answer, and reports whether the
    /// mode actually changed. Without that, a wrong guess looks identical to a working
    /// one, and the next hour is spent on a command that never worked.
    private func sendNoise(_ mode: DropsProtocol.NoiseMode) {
        let candidates = DropsCommand.noiseCandidates(mode)
        guard candidateIndex < candidates.count else { return }
        let candidate = candidates[candidateIndex]
        let before = ble.noiseMode
        ble.writeValue(candidate.data, to: protoWriteUUID)
        commandResult = "Отправлено «\(candidate.name)» для «\(mode.title)». Жду ответа наушников…"

        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            let after = ble.noiseMode
            if after == mode {
                commandResult = "СРАБОТАЛО: «\(candidate.name)» переключил режим на «\(mode.title)». Этот вариант рабочий."
            } else if after == before {
                commandResult = "Не сработало: режим остался «\(after?.title ?? "неизвестен")». Пробуйте следующий вариант."
            } else {
                commandResult = "Режим сменился на «\(after?.title ?? "?")», но не на запрошенный. Проверьте, не нажали ли что-то в Алисе."
            }
        }
    }

    private func sendCommand() {
        guard let data = command.data(using: .utf8) else { return }
        // Validate before sending: a malformed frame is a wasted write at best.
        guard ProtocolJSON.decode(data) != nil else {
            sent = "Это не JSON-объект — не отправлено"
            return
        }
        ble.writeValue(data, to: jsonWriteUUID)
        sent = "Отправлено: \(command)"
    }
}
