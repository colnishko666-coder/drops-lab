import Foundation

/// A tiny append-only log for the wake-word path.
///
/// Why: a crash in the hand-off cannot be caught from Swift, so the only way to know
/// where it died is to write a line *before* every step. If the app ever dies again,
/// the last line in this file is the step that killed it.
///
/// Lives in Documents so it survives a relaunch and can be copied out of the UI.
enum WakeLog {

    private static let queue = DispatchQueue(label: "wake.log")
    private static let maxBytes = 64 * 1024

    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("wake.log")
    }

    static func write(_ line: String) {
        let stamp = DateFormatter.wakeStamp.string(from: Date())
        let entry = "\(stamp)  \(line)\n"
        queue.async {
            let url = fileURL
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(entry.utf8))
                if let size = try? handle.offset(), size > UInt64(maxBytes) {
                    // Keep the tail only; the newest lines are the interesting ones.
                    try? handle.truncate(atOffset: 0)
                    try? handle.write(contentsOf: Data("--- log trimmed ---\n".utf8))
                }
            } else {
                try? Data(entry.utf8).write(to: url, options: .atomic)
            }
        }
    }

    static func read() -> String {
        (try? String(contentsOf: fileURL, encoding: .utf8)) ?? "Журнал пуст."
    }

    static func clear() {
        queue.async { try? FileManager.default.removeItem(at: fileURL) }
    }
}

private extension DateFormatter {
    static let wakeStamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()
}
