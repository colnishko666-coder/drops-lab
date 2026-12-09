import SwiftUI

/// Voice screen: the "Валера" listener, with a microphone that reacts while it hears
/// speech so the user can tell it is working before anything is said.
struct DropsVoiceView: View {
    @EnvironmentObject var wake: WakeWordListener
    @State private var showLog = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.pageGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        micCard
                        statusCard
                        logCard
                        explainCard
                    }
                    .padding(Theme.pagePadding)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Голос")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                }
            }
        }
    }

    private var micCard: some View {
        Card {
            VStack(spacing: 20) {
                ZStack {
                    // Two soft halos, animated only while listening.
                    ForEach(0..<2, id: \.self) { index in
                        Circle()
                            .stroke(Theme.accent.opacity(wake.isListening ? 0.18 : 0.06),
                                    lineWidth: 2)
                            .frame(width: 128 + CGFloat(index) * 34,
                                   height: 128 + CGFloat(index) * 34)
                            .scaleEffect(wake.isListening ? 1.06 : 1.0)
                            .animation(
                                wake.isListening
                                ? .easeInOut(duration: 1.6).repeatForever(autoreverses: true)
                                : .default,
                                value: wake.isListening
                            )
                    }

                    Circle()
                        .fill(wake.isListening ? AnyShapeStyle(Theme.accentGradient)
                                               : AnyShapeStyle(Color.gray.opacity(0.25)))
                        .frame(width: 116, height: 116)
                        .shadow(color: wake.isListening ? Theme.accent.opacity(0.4) : .clear,
                                radius: 20, x: 0, y: 10)

                    Image(systemName: wake.isListening ? "mic.fill" : "mic.slash.fill")
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(.white)
                }
                .frame(height: 190)

                Text(wake.isListening ? "Слушаю «\(wake.wakePhrase)»" : "Слух выключен")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.ink)

                Text(wake.status)
                    .font(.caption)
                    .foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)

                PrimaryButton(
                    title: wake.isListening ? "Выключить" : "Включить слух",
                    icon: wake.isListening ? "stop.fill" : "ear.badge.waveform"
                ) {
                    wake.isListening ? wake.stop() : wake.start()
                }

                if let heard = Optional(wake.lastHeard), !heard.isEmpty {
                    Text("Услышал: «\(heard)»")
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private var statusCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("СОСТОЯНИЕ")
                InfoRow(icon: "text.bubble",
                        title: "Кодовое слово",
                        value: wake.wakePhrase,
                        tint: Theme.accent)
                InfoRow(icon: wake.onDeviceAvailable ? "checkmark.seal" : "exclamationmark.triangle",
                        title: "Распознавание на телефоне",
                        value: wake.onDeviceAvailable ? "доступно" : "недоступно",
                        tint: wake.onDeviceAvailable ? Theme.good : Theme.warn)
                if let trigger = wake.lastTrigger {
                    InfoRow(icon: "clock",
                            title: "Последний раз",
                            value: trigger.formatted(date: .omitted, time: .shortened))
                }
                if let error = wake.errorText {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(Theme.bad)
                }
            }
        }
    }

    private var logCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("ЖУРНАЛ")
                Text("Если слушатель поведёт себя странно, здесь видно, на каком шаге он остановился.")
                    .font(.caption2)
                    .foregroundStyle(Theme.inkSoft)
                Button {
                    showLog = true
                } label: {
                    Label("Открыть журнал", systemImage: "doc.text.magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Theme.accent)
            }
        }
        .sheet(isPresented: $showLog) {
            NavigationStack { DropsWakeLogView() }
        }
    }

    private var explainCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("ЧЕСТНО О ГРАНИЦАХ")
                Text("Слово «Алиса» зашито в наушники и меняется только прошивкой. Этот экран — отдельный слушатель на телефоне: он ловит «Валеру» и открывает Алису. Оба слова будут работать одновременно.")
                    .font(.caption)
                    .foregroundStyle(Theme.inkSoft)
                    .lineSpacing(3)
            }
        }
    }
}
