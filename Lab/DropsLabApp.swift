import SwiftUI

@main
struct DropsLabApp: App {
    @StateObject private var ble = BLEManager()
    @StateObject private var wake = WakeWordListener()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(ble)
                .environmentObject(wake)
                .preferredColorScheme(.dark)
                .onAppear {
                    // Wired here, not in a view's onAppear: the listener must hand off
                    // even if the user never opened that tab. Plain URL open only —
                    // the private-dictation call crashed the app on iOS 18.
                    wake.onWake = {
                        if !AliceLauncher.openAlice() {
                            wake.status = "Алиса не найдена — проверьте, что приложение установлено"
                        }
                    }
                }
        }
    }
}