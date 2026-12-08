import Foundation

/// Decoder for the Yandex Drops application protocol.
///
/// Discovery (from a real GATT dump, Dec 2026): the earbuds speak **JSON over BLE**,
/// not a packed binary format. A notification on `EA85AA00-…-EE16` arrives as:
///
///     {"event":"stev","msid":10,"sid":64,"sibsid":32,"side":"l",
///      "earmil":13440,
///      "evfld":{"event":"btcon","sta":1,"mac":"d8:1c:79:4f:bc:4b"}}
///
/// Field reading:
/// - `event`  — frame kind; `stev` = state event
/// - `msid`   — master session id
/// - `sid`    — this earbud's session id
/// - `sibsid` — sibling session id (the other earbud)
/// - `side`   — `l` or `r`
/// - `earmil` — per-earbud counter/millis value
/// - `evfld`  — event payload; `btcon` = bluetooth connected, `sta` = state,
///              `mac` = the phone's own BT address
///
/// Because the wire format is JSON, a command is almost certainly a JSON object written
/// to `EA85AA00-…-EE17`. The exact command vocabulary is not yet known, which is why
/// the app ships a passive journal plus a gated console instead of guessed writes.
enum ProtocolJSON {

    /// Pretty-prints a frame so a human can read the journal.
    static func pretty(_ data: Data) -> String? {
        guard let object = decode(data) else { return nil }
        // JSONSerialization, not JSONEncoder: the value is `[String: Any]`, which is
        // not Encodable. This also keeps key order stable enough to read.
        guard let encoded = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ), let text = String(data: encoded, encoding: .utf8) else {
            return String(data: data, encoding: .utf8)
        }
        return text
    }

    static func decode(_ data: Data) -> [String: Any]? {
        // A frame may be a bare object or several concatenated ones; take the first.
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") else { return nil }

        if let object = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [String: Any] {
            return object
        }
        // Tolerate a trailing partial object by cutting at the last closing brace.
        if let end = trimmed.lastIndex(of: "}") {
            let candidate = String(trimmed[...end])
            return try? JSONSerialization.jsonObject(with: Data(candidate.utf8)) as? [String: Any]
        }
        return nil
    }

    /// One-line summary for the journal, with the interesting fields pulled out.
    static func summary(_ data: Data) -> String? {
        guard let object = decode(data) else { return nil }

        let event = object["event"] as? String ?? "?"
        var parts: [String] = ["event=\(event)"]

        if let side = object["side"] as? String { parts.append("side=\(side)") }
        if let sid = object["sid"] { parts.append("sid=\(sid)") }
        if let sibsid = object["sibsid"] { parts.append("sibsid=\(sibsid)") }
        if let earmil = object["earmil"] { parts.append("earmil=\(earmil)") }

        if let fields = object["evfld"] as? [String: Any] {
            for key in fields.keys.sorted() {
                parts.append("\(key)=\(fields[key]!)")
            }
        }
        return parts.joined(separator: " ")
    }

    /// Known event names, filled in as they are observed.
    /// `btcon` is confirmed from a real capture.
    static let knownEvents: [String: String] = [
        "stev": "state event",
        "btcon": "bluetooth connected",
        "btdis": "bluetooth disconnected",
        "batt": "battery",
        "anc": "noise cancellation",
        "fwupd": "firmware update",
        "ver": "version",
        "err": "error",
    ]

    /// Builds a JSON command. Kept in one place so the wire format stays consistent.
    static func command(_ event: String, fields: [String: Any] = [:]) -> Data? {
        var object: [String: Any] = ["event": event]
        if !fields.isEmpty { object["evfld"] = fields }
        return try? JSONSerialization.data(withJSONObject: object, options: [])
    }
}
