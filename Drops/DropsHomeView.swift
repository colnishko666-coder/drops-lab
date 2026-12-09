import SwiftUI

/// Welcome screen. Mirrors the shape of the site's first screen — a big name, one
/// promise, one button — but says what this app actually does, and does not pretend
/// to change the wake word, which no app can do.
struct DropsHomeView: View {
    @EnvironmentObject var ble: BLEManager
    @State private var appeared = false

    var body: some View {
        ZStack {
            Theme.pageGradient.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 40)

                // Mark
                ZStack {
                    Circle()
                        .fill(Theme.accentGradient)
                        .frame(width: 128, height: 128)
                        .shadow(color: Theme.accent.opacity(0.4), radius: 24, x: 0, y: 14)
                    Image(systemName: "earbuds")
                        .font(.system(size: 54, weight: .medium))
                        .foregroundStyle(.white)
                }
                .scaleEffect(appeared ? 1 : 0.85)
                .opacity(appeared ? 1 : 0)

                VStack(spacing: 10) {
                    Text("ДРОПС")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .tracking(4)
                        .foregroundStyle(Theme.ink)

                    Text(ble.connectedID == nil ? "Наушники рядом?" : "Наушники на связи")
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.accent)
                }
                .padding(.top, 28)
                .opacity(appeared ? 1 : 0)

                Text("Шумодав, заряд и кнопки — прямо\nс телефона, без приложения Алиса.")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.top, 14)
                    .padding(.horizontal, 12)

                Spacer()

                VStack(spacing: 14) {
                    PrimaryButton(
                        title: ble.connectedID == nil ? "Подключить наушники" : "К наушникам",
                        icon: ble.connectedID == nil ? "dot.radiowaves.left.and.right" : "slider.horizontal.3"
                    ) {
                        // Handled by the tab switch in the parent; this is the visual cue.
                        NotificationCenter.default.post(name: .dropsOpenControl, object: nil)
                    }

                    Text("Приложению нужен Bluetooth. Данные\nникуда не уходят — всё на телефоне.")
                        .font(.caption)
                        .foregroundStyle(Theme.inkSoft)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                }
                .padding(.bottom, 24)
                .opacity(appeared ? 1 : 0)
            }
            .padding(.horizontal, Theme.pagePadding)
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { appeared = true }
        }
    }
}

extension Notification.Name {
    static let dropsOpenControl = Notification.Name("dropsOpenControl")
}
