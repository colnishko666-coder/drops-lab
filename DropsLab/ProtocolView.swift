import SwiftUI

/// Live view of the decoded protocol plus a gated command console.
///
/// The console exists because the protocol is JSON: once the command vocabulary is
/// known, sending a command is one object written to the write characteristic.
/// Nothing is sent until the user turns writes on and types a command deliberately.
struct ProtocolView: View {
    @EnvironmentObject var ble: BLEManager
    @State private var command = ""
    @State private var sent: String?

    private let writeUUID = "EA85AA00-E701-4D5D-96B9-F38AE3D7EE17"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Наушники говорят JSON'ом поверх BLE. Это видно из живого уведомления.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Журнал событий") {
                    if ble.frames.isEmpty {
                        Text("Пока пусто. Подключитесь и включите notify.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(ble.frames.reversed()) { frame in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(frame.summary)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                            Text(frame.date.formatted(date: .omitted, time: .standard))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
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
                    Text("Консоль")
                } footer: {
                    Text("Команды пишутся в \(writeUUID). Незнакомая команда может навредить наушникам — отправляйте только то, что понятно.")
                }

                Section("Что уже известно") {
                    LabeledContent("Формат", value: "JSON")
                    LabeledContent("event", value: "stev — состояние")
                    LabeledContent("side", value: "l / r")
                    LabeledContent("sid / sibsid", value: "сессии наушников")
                    LabeledContent("evfld.btcon", value: "подключение к телефону")
                    LabeledContent("evfld.mac", value: "MAC телефона")
                }
            }
            .navigationTitle("Протокол")
        }
    }

    private func sendCommand() {
        guard let data = command.data(using: .utf8) else { return }
        // Validate before sending: a malformed frame is a wasted write at best.
        guard ProtocolJSON.decode(data) != nil else {
            sent = "Это не JSON-объект — не отправлено"
            return
        }
        ble.writeValue(data, to: writeUUID)
        sent = "Отправлено: \(command)"
    }
}
