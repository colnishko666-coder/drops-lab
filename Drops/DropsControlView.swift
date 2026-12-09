import SwiftUI

/// The main screen: connect, see the state of both earbuds and the case, and switch
/// noise control. Everything technical lives one level down.
struct DropsControlView: View {
    @EnvironmentObject var ble: BLEManager
    @State private var pendingMode: DropsProtocol.NoiseMode?
    @State private var showDetails = false
    @State private var lastResult: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.pageGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        if ble.connectedID == nil {
                            connectCard
                        } else {
                            batteryCard
                            noiseCard
                            earbudsCard
                        }
                    }
                    .padding(Theme.pagePadding)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Дропс")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                }
                if ble.connectedID != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Отключить") { ble.disconnect() }
                            .font(.subheadline)
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
        }
    }

    // MARK: Connect

    private var connectCard: some View {
        VStack(spacing: 16) {
            Card {
                VStack(spacing: 14) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(ble.centralState == .poweredOn ? Theme.good : Theme.warn)
                            .frame(width: 9, height: 9)
                        Text(ble.centralState == .poweredOn ? "Bluetooth готов" : "Bluetooth: \(GATTNames.managerState(ble.centralState))")
                            .font(.subheadline)
                            .foregroundStyle(Theme.ink)
                        Spacer()
                    }

                    if ble.devices.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "wave.3.right")
                                .font(.system(size: 28))
                                .foregroundStyle(Theme.accent.opacity(0.5))
                            Text(ble.isScanning ? "Ищу наушники…" : "Нажмите, чтобы найти")
                                .font(.subheadline)
                                .foregroundStyle(Theme.inkSoft)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                    } else {
                        ForEach(ble.devices) { device in
                            Button {
                                ble.connect(device)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "earbuds")
                                        .foregroundStyle(Theme.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(device.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Theme.ink)
                                        Text("\(device.rssi) dBm")
                                            .font(.caption2)
                                            .foregroundStyle(Theme.inkSoft)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(Theme.inkSoft.opacity(0.6))
                                }
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            PrimaryButton(
                title: ble.isScanning ? "Остановить поиск" : "Начать поиск",
                icon: ble.isScanning ? "stop.circle" : "magnifyingglass"
            ) {
                ble.isScanning ? ble.stopScan() : ble.startScan()
            }
        }
    }

    // MARK: Battery

    private var batteryCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                Text("Заряд")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.inkSoft)

                HStack(spacing: 12) {
                    ChargeRing(title: "Наушники",
                               percent: ble.battery[0],
                               icon: "earbuds")
                }

                if ble.battery[0] == nil {
                    Text("Заряд придёт, как только наушники пришлют его после подключения.")
                        .font(.caption2)
                        .foregroundStyle(Theme.inkSoft)
                }
            }
        }
    }

    // MARK: Noise control

    private var noiseCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Шумодав")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.inkSoft)
                    Spacer()
                    if let mode = ble.noiseMode {
                        Text(mode.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }

                VStack(spacing: 8) {
                    ForEach(DropsProtocol.NoiseMode.allCases, id: \.self) { mode in
                        NoiseRow(mode: mode,
                                 selected: ble.noiseMode == mode,
                                 pending: pendingMode == mode) {
                            apply(mode)
                        }
                    }
                }

                if ble.noiseMode == nil {
                    Text("Режим придёт, как только наушники его пришлют — обычно сразу после подключения.")
                        .font(.caption2)
                        .foregroundStyle(Theme.inkSoft)
                }

                if let lastResult {
                    Text(lastResult)
                        .font(.caption2)
                        .foregroundStyle(Theme.inkSoft)
                }

                if !ble.allowWrite {
                    Text("Переключение включится после тумблера «Управление» ниже.")
                        .font(.caption2)
                        .foregroundStyle(Theme.warn)
                }
            }
        }
    }

    /// Sends a noise-mode command and then says plainly whether it worked.
    ///
    /// The command is the noise frame the earbuds themselves send, with only the mode
    /// changed, so the bytes match a real frame exactly. Whether they accept it as a
    /// command is still being proven, which is why the result is reported rather than
    /// assumed: the screen follows the device, not the tap.
    private func apply(_ mode: DropsProtocol.NoiseMode) {
        guard ble.allowWrite else { return }
        pendingMode = mode
        lastResult = nil
        let before = ble.noiseMode
        let candidate = DropsCommand.noiseCandidates(mode)[0]
        ble.writeValue(candidate.data, to: "14BFA8AF-F184-4487-BA10-C23450958A96")

        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            if pendingMode == mode { pendingMode = nil }
            if ble.noiseMode == mode {
                lastResult = "Режим сменился на «\(mode.title)»"
            } else if ble.noiseMode == before {
                lastResult = "Наушники не ответили — режим остался прежним"
            } else {
                lastResult = "Режим сменился на «\(ble.noiseMode?.title ?? "?")»"
            }
        }
    }

    // MARK: Earbuds

    private var earbudsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Наушники")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.inkSoft)

                if let status = ble.deviceStatus {
                    ForEach(status.units, id: \.serial) { unit in
                        InfoRow(icon: unit.role == "кейс" ? "case" : "earbuds",
                                title: unit.role.capitalized,
                                value: unit.firmware,
                                tint: Theme.inkSoft)
                    }
                } else {
                    Text("Статус ещё не пришёл.")
                        .font(.caption)
                        .foregroundStyle(Theme.inkSoft)
                }

                Divider().opacity(0.5)

                Toggle(isOn: $ble.allowWrite) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Управление")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text(ble.allowWrite ? "Разрешено менять настройки" : "Только просмотр")
                            .font(.caption2)
                            .foregroundStyle(Theme.inkSoft)
                    }
                }
                .tint(Theme.accent)
            }
        }
    }
}

/// Circular charge indicator. Shows a dash when the value is unknown rather than a
/// fake zero, because "no reading" and "empty" are different things.
struct ChargeRing: View {
    let title: String
    let percent: Int?
    let icon: String

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color.black.opacity(0.06), lineWidth: 7)
                if let percent {
                    Circle()
                        .trim(from: 0, to: CGFloat(percent) / 100)
                        .stroke(Theme.chargeColor(percent),
                                style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(percent)")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                } else {
                    Text("—")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.inkSoft.opacity(0.5))
                }
            }
            .frame(width: 78, height: 78)

            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Theme.inkSoft)
        }
        .frame(maxWidth: .infinity)
    }
}

/// One noise mode, as a tappable row. Selected state is a filled accent, pending is a
/// spinner, so the user can tell "this is on" from "this is being sent".
struct NoiseRow: View {
    let mode: DropsProtocol.NoiseMode
    let selected: Bool
    let pending: Bool
    let action: () -> Void

    private var icon: String {
        switch mode {
        case .off: return "speaker.slash"
        case .active: return "waveform.badge.minus"
        case .transparency: return "ear"
        case .adaptive: return "wand.and.stars"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(selected ? .white : Theme.accent)
                    .frame(width: 26)
                Text(mode.title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .white : Theme.ink)
                Spacer()
                if pending {
                    ProgressView()
                        .tint(selected ? .white : Theme.accent)
                } else if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                AnyShapeStyle(selected ? AnyShapeStyle(Theme.accentGradient)
                                       : AnyShapeStyle(Color.black.opacity(0.04))),
                in: RoundedRectangle(cornerRadius: Theme.innerRadius, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }
}
