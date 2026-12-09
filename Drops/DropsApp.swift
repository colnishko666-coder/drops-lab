import SwiftUI

/// The friendly Drops app.
///
/// Ships alongside `DropsLab` rather than replacing it: the lab is where protocol work
/// happens, this is where a person just uses the earbuds. Both are built from the same
/// `Core` sources, so a fix to the BLE layer lands in both.
@main
struct DropsApp: App {
    @StateObject private var ble = BLEManager()
    @StateObject private var wake = WakeWordListener()

    var body: some Scene {
        WindowGroup {
            DropsRootView()
                .environmentObject(ble)
                .environmentObject(wake)
                .onAppear {
                    // Wired here so the hand-off works even if the voice tab was never
                    // opened: the listener must fire from wherever the app happens to be.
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
