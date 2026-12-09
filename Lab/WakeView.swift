import SwiftUI

struct WakeView: View {
    @EnvironmentObject var wake: WakeWordListener

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Кодовое слово", text: $wake.wakePhrase)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(wake.isListening)
                } header: {
                    Text("Слово")
                } footer: {
                    Text("Слушаю микрофон телефона. Само слово «Алиса» в наушниках поменять нельзя — оно вшито в модель на чипе.")
                }

                Section {
                    HStack {
                        Circle()
                            .fill(wake.isListening ? .green : .secondary)
                            .frame(width: 10, height: 10)
                        Text(wake.status)
                            .font(.subheadline)
                    }
                    if !wake.lastHeard.isEmpty {
                        LabeledContent("Услышал", value: wake.lastHeard)
                    }
                    if let trigger = wake.lastTrigger {
                        LabeledContent("Сработало", value: trigger.formatted(date: .omitted, time: .standard))
                    }
                    if let error = wake.errorText {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        wake.isListening ? wake.stop() : wake.start()
                    } label: {
                        Label(wake.isListening ? "Остановить" : "Слушать",
                              systemImage: wake.isListening ? "stop.circle" : "mic")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(wake.isListening ? .red : .purple)

                    Toggle("Возобновлять после срабатывания", isOn: $wake.autoResume)

                    Button {
                        _ = AliceLauncher.openAlice()
                    } label: {
                        Label("Открыть Алису", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if AliceLauncher.installedScheme() == nil {
                            Text("Схема запуска Алисы не найдена. Приложение Алиса AI установлено?")
                                .foregroundStyle(.orange)
                        }
                        Text("Что происходит при срабатывании")
                            .font(.footnote.bold())
                        Text("Открывается Алиса AI. Дальше — тап по микрофону и говорите.")
                            .font(.footnote)
                        Text("Постоянное распознавание речи расходует батарею — это нормально для такого режима.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Журнал слушателя") {
                    NavigationLink {
                        WakeLogView()
                    } label: {
                        Label("Открыть журнал", systemImage: "doc.text.magnifyingglass")
                    }
                }

                Section("Ограничения") {
                    Label {
                        Text("Фоновая работа ограничена: iOS может остановить слушатель, когда приложение уйдёт в фон надолго.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .font(.footnote)

                    Label {
                        Text("Кодовое слово в самих наушниках остаётся «Алиса», пока не появится прошивка.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .font(.footnote)
                }
            }
            .navigationTitle("Валера")
        }
    }
}
