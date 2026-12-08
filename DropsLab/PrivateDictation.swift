import Foundation
import UIKit

/// Starts the system dictation session from our own app, so that after switching
/// to Alice the keyboard is already listening.
///
/// This reaches UIKit's private `UIDictationController` through the ObjC runtime.
/// Consequences, stated plainly:
/// - An app doing this cannot go to the App Store. Sideloading only.
/// - The class name and selectors are private and change between iOS releases, so
///   every call is attempted defensively and `isAvailable` reports the truth.
/// - If it stops working, the fallback is a plain "open Alice" — the user taps the mic.
final class PrivateDictation {

    static let shared = PrivateDictation()

    private(set) var isAvailable: Bool = false
    private var controller: NSObject?

    private init() {
        guard let cls = NSClassFromString("UIDictationController") as? NSObject.Type else {
            isAvailable = false
            return
        }
        let shared = NSSelectorFromString("sharedInstance")
        if cls.responds(to: shared), let instance = cls.perform(shared)?.takeUnretainedValue() as? NSObject {
            controller = instance
            isAvailable = true
        } else {
            isAvailable = false
        }
    }

    /// Best-effort: ask the dictation controller to start listening.
    @discardableResult
    func activate() -> Bool {
        guard let controller else { return false }

        let candidates = [
            "startDictation",
            "startDictationForResponder:",
            "_startDictation",
            "resumeDictation",
        ]

        for name in candidates {
            let selector = NSSelectorFromString(name)
            guard controller.responds(to: selector) else { continue }
            if name.hasSuffix(":") {
                controller.perform(selector, with: nil)
            } else {
                controller.perform(selector)
            }
            return true
        }
        return false
    }

    func deactivate() {
        guard let controller else { return }
        for name in ["stopDictation", "_stopDictation", "cancelDictation"] {
            let selector = NSSelectorFromString(name)
            if controller.responds(to: selector) {
                controller.perform(selector)
                return
            }
        }
    }
}
