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
                    // even if the user never opened that tab.
                    wake.onWake = {
                        if PrivateDictation.shared.isAvailable {
                            AliceLauncher.speakToAlice()
                        } else {
                            AliceLauncher.openAlice()
                        }
                    }
                }
        }
    }
}
