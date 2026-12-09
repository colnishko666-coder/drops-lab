import SwiftUI

/// Settings, laid out like the site's settings screen: grouped sections with a title
/// and a short explanation under each control. Technical identifiers sit at the bottom,
/// behind a disclosure, so the screen stays readable.
struct DropsSettingsView: View {
    @EnvironmentObject var ble: BLEManager
    @State private var showTechnical = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.pageGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        soundSection
                        deviceSection
                        technicalSection
                    }
                    .padding(Theme.pagePadding)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Настройки")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                }
            }
        }
    }

    // MARK: Sound

    private var soundSection: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle("ЗВУК")

                Toggle(isOn: $ble.allowWrite) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Разрешить изменения")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text("Без этого наушники только показывают состояние")
                            .font(.caption2)
                            .foregroundStyle(Theme.inkSoft)
                    }
                }
                .tint(Theme.accent)

                Divider().opacity(0.5)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Режим шумодава")
                            .font(.subheadline)
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text(ble.deviceStatus?.noise?.title ?? "—")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    Text("Меняется на вкладке «Наушники».")
                        .font(.caption2)
                        .foregroundStyle(Theme.inkSoft)
                }
            }
        }
    }

    // MARK: Device

    private var deviceSection: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle("НАУШНИКИ")

                if let status = ble.deviceStatus {
                    ForEach(status.units, id: \.serial) { unit in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(unit.role.capitalized)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.ink)
                                Spacer()
                                Text(unit.firmware)
                                    .font(.caption)
                                    .foregroundStyle(Theme.inkSoft)
                            }
                            Text(unit.serial)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(Theme.inkSoft.opacity(0.8))
                        }
                        .padding(.vertical, 4)
                    }
                    if let phone = status.phoneName {
                        Divider().opacity(0.5)
                        InfoRow(icon: "iphone", title: "Видит телефон", value: phone)
                    }
                } else {
                    Text("Подключитесь к наушникам, чтобы увидеть данные.")
                        .font(.caption)
                        .foregroundStyle(Theme.inkSoft)
                }
            }
        }
    }

    // MARK: Technical

    private var technicalSection: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showTechnical.toggle() }
                } label: {
                    HStack {
                        SectionTitle("ДЛЯ ЛЮБОПЫТНЫХ")
                        Spacer()
                        Image(systemName: showTechnical ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.inkSoft)
                    }
                }
                .buttonStyle(.plain)

                if showTechnical {
                    VStack(alignment: .leading, spacing: 8) {
                        TechRow("Канал команд", "14BFA8AF … 8A96")
                        TechRow("Канал статуса", "14BFA8AF … 8A97")
                        TechRow("Статистика", "EA85AA00 … EE16")
                        TechRow("Формат", "protobuf + JSON")
                        TechRow("Каналов слушаю", "\(ble.subscribedCount)")

                        Text("Протокол разобран вручную: кадры сверялись с действиями. Прошивка по Bluetooth не идёт — файл приходит из облака и подписан.")
                            .font(.caption2)
                            .foregroundStyle(Theme.inkSoft)
                            .padding(.top, 4)
                    }
                }
            }
        }
    }
}

struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .tracking(1.2)
            .foregroundStyle(Theme.inkSoft.opacity(0.7))
    }
}

struct TechRow: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.inkSoft)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.trailing)
        }
    }
}
