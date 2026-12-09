import Foundation
import UIKit

/// Hands control to the Alice app once the wake phrase is heard.
///
/// Deliberately plain: a URL scheme and nothing else. An earlier version also tried
/// to start the system dictation session through UIKit's private `UIDictationController`;
/// that call throws an Objective-C exception on iOS 18, which Swift cannot catch, so it
/// killed both apps the instant the wake word fired. Removed for good.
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

    /// Opens Alice on the main thread. Returns false when no scheme is installed,
    /// so the caller can tell the user instead of failing silently.
    @discardableResult
    static func openAlice() -> Bool {
        guard let url = installedScheme() else { return false }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        return true
    }
}