import SwiftUI

struct RootView: View {
    @EnvironmentObject var ble: BLEManager
    @EnvironmentObject var wake: WakeWordListener

    var body: some View {
        TabView {
            ScannerView()
                .tabItem { Label("Наушники", systemImage: "dot.radiowaves.left.and.right") }

            WakeView()
                .tabItem { Label("Валера", systemImage: "waveform") }

            FirmwareView()
                .tabItem { Label("Прошивка", systemImage: "arrow.down.circle") }
        }
        .tint(.purple)
    }
}
