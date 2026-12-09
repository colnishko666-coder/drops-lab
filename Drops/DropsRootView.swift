import SwiftUI

/// Tab shell for the Drops app.
///
/// Four tabs, in the order a person uses them: what the earbuds are doing now, how they
/// sound, the voice shortcut, and settings. The lab screens stay in the other app —
/// this one never shows a UUID unless asked.
struct DropsRootView: View {
    @EnvironmentObject var ble: BLEManager
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            DropsHomeView()
                .tabItem { Label("Главная", systemImage: "house.fill") }
                .tag(0)

            DropsControlView()
                .tabItem { Label("Наушники", systemImage: "earbuds") }
                .tag(1)

            DropsVoiceView()
                .tabItem { Label("Голос", systemImage: "waveform") }
                .tag(2)

            DropsSettingsView()
                .tabItem { Label("Настройки", systemImage: "gearshape.fill") }
                .tag(3)
        }
        .tint(Theme.accent)
        .onReceive(NotificationCenter.default.publisher(for: .dropsOpenControl)) { _ in
            withAnimation { selection = 1 }
        }
    }
}
