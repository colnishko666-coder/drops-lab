import Foundation

/// Named decoding of the Drops protobuf channel.
///
/// Every mapping below was established by correlating a user-placed action marker with
/// the frame that arrived right after it, not by guessing. The evidence, from the
/// capture of 2026-12-09 10:46–10:53:
///
/// | marker               | frame                                  |
/// |----------------------|----------------------------------------|
/// | Кнопка правый        | `f6{f4{f1=2 f2=1}}`                    |
/// | Кнопка левый         | `f6{f4{f1=1 f2=1}}`                    |
/// | Шумодав: Активно     | `f3{…f1=2…}`                           |
/// | Шумодав: Прозрачно   | `f3{…f1=3…}`                           |
/// | Шумодав: Адаптивно   | `f3{…f1=4…}`                           |
/// | В кейс               | `f5{f4{f1=1|2 f4=2}}`                  |
/// | Из кейса             | `f5{f4{f1=1|2 f4=3}}`                  |
///
/// So `f6.f4.f1` is which earbud was pressed, `f3` reports the noise mode, and
/// `f5.f4.f4` is the in-case state. Those four facts are enough to build a real UI.
enum DropsProtocol {

    // MARK: Noise control

    /// Values of `f2{f1{… f2{f1=N} …}}` in the full status frame, and of the inner
    /// number in the `f3` notification that announces a change.
    enum NoiseMode: Int, CaseIterable {
        case off = 1
        case active = 2
        case transparency = 3
        case adaptive = 4

        var title: String {
            switch self {
            case .off: return "Выключен"
            case .active: return "Активно"
            case .transparency: return "Прозрачно"
            case .adaptive: return "Адаптивно"
            }
        }

        /// The JSON channel calls the same thing `anc`; this keeps the two in step.
        var jsonName: String {
            switch self {
            case .off: return "off"
            case .active: return "anc"
            case .transparency: return "transparency"
            case .adaptive: return "adaptive"
            }
        }
    }

    // MARK: Earbud side

    enum Side: Int {
        case left = 1
        case right = 2

        var title: String { self == .left ? "левый" : "правый" }
    }

    // MARK: Case state

    enum CaseState: Int {
        case inCase = 2
        case outOfCase = 3

        var title: String { self == .inCase ? "в кейсе" : "вне кейса" }
    }

    // MARK: Decoded event

    enum Event: CustomStringConvertible {
        case buttonPress(side: Side)
        case noiseModeChanged(NoiseMode)
        case caseStateChanged(side: Side, state: CaseState)
        case battery(percent: Int)
        case deviceStatus(DeviceStatus)
        case connection
        case heartbeat(code: Int)
        /// Protobuf that parses but whose meaning is not established yet.
        case unknown(String)

        var description: String {
            switch self {
            case .buttonPress(let side):
                return "Кнопка: \(side.title)"
            case .noiseModeChanged(let mode):
                return "Шумодав: \(mode.title)"
            case .caseStateChanged(let side, let state):
                return "\(side.title.capitalized) \(state.title)"
            case .battery(let percent):
                return "Заряд: \(percent)"
            case .deviceStatus(let status):
                var parts = ["Статус"]
                if let noise = status.noise { parts.append("шумодав \(noise.title.lowercased())") }
                for unit in status.units {
                    parts.append("\(unit.role) \(unit.serial) fw \(unit.firmware)")
                }
                if let phone = status.phoneName { parts.append("телефон \(phone)") }
                return parts.joined(separator: ", ")
            case .connection:
                return "Связь"
            case .heartbeat(let code):
                return "Пульс: \(code)"
            case .unknown(let shape):
                return "Неизвестно: \(shape)"
            }
        }
    }

    // MARK: Device status

    /// The `f2{f1{…}}` frame the earbuds send whenever anything changes. It carries the
    /// whole picture, including serials and per-unit firmware.
    struct DeviceStatus {
        /// Named `HardwareUnit`, not `Unit`: `Foundation` already defines `Unit`, and the
        /// bare name silently resolved to it, breaking the initialiser.
        struct HardwareUnit {
            let serial: String
            let firmware: String
            /// `f1` in the unit block: 1 = left, 2 = right, 3 = case.
            let role: String
        }

        var batteryField1: Int?
        var batteryField2: Int?
        var batteryField3: Int?
        var noise: NoiseMode?
        var units: [HardwareUnit] = []
        /// Name the phone reported to the earbuds, e.g. "vivo Y35".
        var phoneName: String?
        /// Opaque string the earbuds keep in `f4{f3}`. Meaning unknown.
        var blob: String?
    }

    // MARK: Decode

    /// Turns one protobuf frame into a named event, or `.unknown` when the shape has not
    /// been seen yet. Never throws: an unrecognised frame is data, not an error.
    static func event(_ frame: ProtoDecode.Frame) -> Event {
        let body = ProtoDecode.body(frame)

        // f6{f4{f1=1|2 f2=1}} — a button press.
        if let press = nested(body, 6), let inner = nested(press, 4),
           let side = int(inner, 1) {
            if let s = Side(rawValue: side) { return .buttonPress(side: s) }
        }

        // f5{f4{f1=1|2 f4=2|3}} — an earbud entered or left the case.
        if let caseFrame = nested(body, 5), let inner = nested(caseFrame, 4),
           let side = int(inner, 1), let state = int(inner, 4) {
            if let s = Side(rawValue: side), let c = CaseState(rawValue: state) {
                return .caseStateChanged(side: s, state: c)
            }
        }

        // f5{f5=1|2} — a short toggle, almost always paired with a status refresh.
        // Kept as unknown rather than guessed: it flips on connect as well as on actions.
        if let toggle = nested(body, 5), let value = int(toggle, 5) {
            return .unknown("переключатель f5.f5=\(value)")
        }

        // f3{f1{…} f2{… f2{f1=N}}} — a noise-mode change announcement.
        if let outer = nested(body, 3), let second = nested(outer, 2),
           let third = nested(second, 2), let mode = int(third, 1),
           let m = NoiseMode(rawValue: mode) {
            return .noiseModeChanged(m)
        }

        // f2{f1{…}} — the full status snapshot.
        if let status = nested(body, 2), let snapshot = nested(status, 1) {
            return .deviceStatus(decodeStatus(snapshot))
        }

        // f2{f1=N} — the *short* form of the same field, and the one the earbuds send
        // on connect and after every mode change. Without this branch the app stayed
        // blank on connect: the live noise mode arrives here, not in the full snapshot.
        if let short = nested(body, 2), let mode = int(short, 1),
           nested(short, 1) == nil, let m = NoiseMode(rawValue: mode) {
            return .noiseModeChanged(m)
        }

        // f1{f1=100 f2=61 f3=80 f7=80} — the charge frame, sent right after connecting
        // and then as the level drains (61 → 60 → 59 → 58 in one capture).
        //
        // The old code guarded this with "body must not contain a nested field 1", which
        // was exactly this frame, so the battery never decoded at all and every screen
        // showed an empty charge. The full-status frame cannot be confused with it: that
        // one is wrapped in f2, so its top-level field 1 is absent.
        if let batteryFrame = nested(body, 1), let percent = int(batteryFrame, 2) {
            return .battery(percent: percent)
        }

        // f10{f1=N} — a periodic pulse. N changes over a session, meaning unknown.
        if let pulse = nested(body, 10), let code = int(pulse, 1) {
            return .heartbeat(code: code)
        }

        return .unknown(ProtoDecode.compact(body))
    }

    private static func decodeStatus(_ snapshot: [ProtoDecode.Field]) -> DeviceStatus {
        var status = DeviceStatus()

        if let power = nested(snapshot, 1) {
            status.batteryField1 = int(power, 1)
            status.batteryField2 = int(power, 2)
            status.batteryField3 = int(power, 3)
        }

        if let noise = nested(snapshot, 2), let mode = int(noise, 1) {
            status.noise = NoiseMode(rawValue: mode)
        }

        if let blob = nested(snapshot, 4) {
            status.blob = text(blob, 3)
        }

        // f5{ f4{ f1=1 f2="serial" f3{f1=1 f2="version"} }, … }
        // Repeated f4 blocks, one per unit: left, right, case.
        if let block = nested(snapshot, 5) {
            for field in block where field.number == 4 {
                guard case .nested(let unit) = field.value,
                      let serial = text(unit, 2) else { continue }
                let role: String
                switch int(unit, 1) {
                case 1: role = "левый"
                case 2: role = "правый"
                case 3: role = "кейс"
                default: role = "?"
                }
                var firmware = "—"
                if let version = nested(unit, 3), let value = text(version, 2) {
                    firmware = value
                }
                status.units.append(DeviceStatus.HardwareUnit(serial: serial, firmware: firmware, role: role))
            }
        }

        // f7{f1{f1=[6B] f2="vivo Y35"}} — the phone the buds are paired with.
        if let paired = nested(snapshot, 7), let first = nested(paired, 1) {
            status.phoneName = text(first, 2)
        }

        return status
    }

    // MARK: Field helpers

    private static func nested(_ fields: [ProtoDecode.Field], _ number: Int) -> [ProtoDecode.Field]? {
        for field in fields where field.number == number {
            if case .nested(let children) = field.value { return children }
        }
        return nil
    }

    private static func int(_ fields: [ProtoDecode.Field], _ number: Int) -> Int? {
        for field in fields where field.number == number {
            if case .varint(let value) = field.value { return Int(value) }
        }
        return nil
    }

    private static func text(_ fields: [ProtoDecode.Field], _ number: Int) -> String? {
        for field in fields where field.number == number {
            if case .text(let value) = field.value { return value }
        }
        return nil
    }
}