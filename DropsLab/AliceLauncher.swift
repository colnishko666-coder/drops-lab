import Foundation
import UIKit

/// Hands control to the Alice app once the wake phrase is heard.
///
/// Two levels of "opening Alice":
/// 1. `openAlice()` — a plain URL scheme. No keyboard, no dictation; Alice opens and
///    the user taps the mic. Works with the schemes listed in LSApplicationQueriesSchemes.
/// 2. `speakToAlice()` — activates a private dictation session, so the text field
///    Alice focuses next is filled from the microphone without a tap. This is the
///    "just say Валера and talk" feel. See `PrivateDictation` for why it is fragile.
enum AliceLauncher {

    /// Schemes worth trying, most likely first.
    static let candidateSchemes = ["yandexalice://", "alice://", "yandex://"]

    static func installedScheme() -> URL? {
        for raw in candidateSchemes {
            if let url = URL(string: raw), UIApplication.shared.canOpenURL(url) {
                return url
            }
        }
        return nil
    }

    static func openAlice() {
        guard let url = installedScheme() else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    /// Opens Alice and starts a dictation session right away.
    static func speakToAlice() {
        PrivateDictation.shared.activate()
        openAlice()
    }
}
