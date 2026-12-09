import Foundation

/// Wire-level decoder for the protobuf channel of the Drops.
///
/// The first capture (Dec 8) had `14BFA8AF-…-8A97` silent, so it looked like a dead
/// channel. The second capture (Dec 9) proved otherwise: that characteristic carries
/// **protobuf**, while `EA85AA00-…-EE16` carries JSON. Two protocols on one device.
///
/// Framing of the protobuf channel is a one-byte prefix followed by a plain protobuf
/// message. A real 13-byte frame:
///
///     00 22 0A 0A 08 42 06 08 01 10 02 18 01
///     │  └─ f4, len 10 ─┘└─ f1, len 8 ─┘└ f8, len 6 ┘
///     └─ prefix byte, 0x00 in every frame so far
///
/// which nests as `f4 { f1 { f8 { f1=1 f2=2 f3=1 } } }`.
///
/// No field *names* exist on the wire: a .proto file would supply them, and Yandex does
/// not publish one. So this decoder reports numbers and structure only. Meaning is
/// assigned by correlating captures with the JSON channel, which spells things out
/// (`side:"l"`, `sta:1`). Guessing names here would be a lie dressed as documentation.
enum ProtoDecode {

    // MARK: Model

    enum Value {
        case varint(UInt64)
        case fixed32(UInt32)
        case fixed64(UInt64)
        /// Bytes that did not parse as a nested message and are not readable text.
        case raw(Data)
        /// Bytes that decode as UTF-8 text.
        case text(String)
        /// Bytes that parse cleanly as another protobuf message.
        case nested([Field])
    }

    struct Field {
        let number: Int
        let value: Value
    }

    /// A decoded frame from the Drops protobuf channel.
    struct Frame {
        let prefix: UInt8
        let fields: [Field]
    }

    enum Failure: Error {
        case truncated
        case badWireType
        case empty
    }

    // MARK: Entry points

    /// Decodes a notification from `14BFA8AF-…-8A97`.
    static func dropsFrame(_ data: Data) -> Frame? {
        guard data.count >= 2 else { return nil }
        let prefix = data[data.startIndex]
        let body = Data(data.dropFirst())
        guard let fields = try? parse(body), !fields.isEmpty else { return nil }
        return Frame(prefix: prefix, fields: fields)
    }

    static func parse(_ data: Data) throws -> [Field] {
        var reader = Reader(Array(data))
        return try reader.readFields()
    }

    // MARK: Reader

    private struct Reader {
        let bytes: [UInt8]
        var index = 0

        init(_ bytes: [UInt8]) { self.bytes = bytes }

        var isAtEnd: Bool { index >= bytes.count }

        mutating func varint() throws -> UInt64 {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while true {
                guard index < bytes.count else { throw Failure.truncated }
                let byte = bytes[index]
                index += 1
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return result }
                shift += 7
                guard shift < 64 else { throw Failure.truncated }
            }
        }

        mutating func readFields() throws -> [Field] {
            var out: [Field] = []
            while !isAtEnd {
                let tag = try varint()
                let number = Int(tag >> 3)
                let wire = Int(tag & 0x7)
                // Field 0 does not exist in protobuf; hitting one means the prefix byte
                // was not skipped, i.e. we are out of sync with the frame start.
                guard number > 0 else { throw Failure.badWireType }

                switch wire {
                case 0:
                    out.append(Field(number: number, value: .varint(try varint())))

                case 1:
                    guard index + 8 <= bytes.count else { throw Failure.truncated }
                    var value: UInt64 = 0
                    for offset in 0..<8 {
                        value |= UInt64(bytes[index + offset]) << (8 * UInt64(offset))
                    }
                    index += 8
                    out.append(Field(number: number, value: .fixed64(value)))

                case 2:
                    let length = Int(try varint())
                    guard length >= 0, index + length <= bytes.count else { throw Failure.truncated }
                    let payload = Data(bytes[index..<index + length])
                    index += length
                    out.append(Field(number: number, value: classify(payload)))

                case 5:
                    guard index + 4 <= bytes.count else { throw Failure.truncated }
                    var value: UInt32 = 0
                    for offset in 0..<4 {
                        value |= UInt32(bytes[index + offset]) << (8 * UInt32(offset))
                    }
                    index += 4
                    out.append(Field(number: number, value: .fixed32(value)))

                default:
                    // Groups (3/4) never appear in practice; unknown wire types mean the
                    // frame is not protobuf at all, so stop rather than misread it.
                    throw Failure.badWireType
                }
            }
            return out
        }

        /// Length-delimited bytes are ambiguous: text, a nested message, or opaque data.
        /// Text wins first because a wrong nested parse is worse than a plain string.
        private func classify(_ payload: Data) -> Value {
            if let text = ProtoDecode.text(payload) { return .text(text) }
            if let nested = try? ProtoDecode.parse(payload), !nested.isEmpty {
                return .nested(nested)
            }
            return .raw(payload)
        }
    }

    // MARK: Rendering

    /// True when the bytes are printable ASCII and look like a real string.
    static func text(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        var scalars: [UInt8] = []
        for byte in data {
            if byte == 0x0A || byte == 0x09 || (byte >= 0x20 && byte < 0x7F) {
                scalars.append(byte)
            } else {
                return nil
            }
        }
        return String(decoding: scalars, as: UTF8.self)
    }

    /// One-line form for the journal: `f4{f1{f8{f1=1 f2=2 f3=1}}}`.
    static func compact(_ fields: [Field]) -> String {
        fields.map(compact).joined(separator: " ")
    }

    private static func compact(_ field: Field) -> String {
        let head = "f\(field.number)"
        switch field.value {
        case .varint(let value): return "\(head)=\(value)"
        case .fixed32(let value): return "\(head)=\(value)"
        case .fixed64(let value): return "\(head)=\(value)"
        case .text(let value): return "\(head)=\"\(value)\""
        case .raw(let data): return "\(head)=[\(data.count)B]"
        case .nested(let children): return "\(head){\(compact(children))}"
        }
    }

    /// Indented tree, one field per line, for the detail view.
    static func pretty(_ fields: [Field], indent: Int = 0) -> String {
        let pad = String(repeating: "  ", count: indent)
        return fields.map { field in
            let head = "\(pad)f\(field.number)"
            switch field.value {
            case .varint(let value): return "\(head) = \(value)"
            case .fixed32(let value): return "\(head) = \(value)"
            case .fixed64(let value): return "\(head) = \(value)"
            case .text(let value): return "\(head) = \"\(value)\""
            case .raw(let data):
                let hex = data.map { String(format: "%02X", $0) }.joined(separator: " ")
                return "\(head) = \(hex)"
            case .nested(let children):
                return "\(head) {\n\(pretty(children, indent: indent + 1))\n\(pad)}"
            }
        }.joined(separator: "\n")
    }

    /// The body of the envelope: every frame seen so far wraps its content in field 4,
    /// then field 1. Unwrapping those two levels makes the journal much easier to scan.
    static func body(_ frame: Frame) -> [Field] {
        guard let envelope = frame.fields.first(where: { $0.number == 4 }),
              case .nested(let inner) = envelope.value,
              let payload = inner.first(where: { $0.number == 1 }),
              case .nested(let body) = payload.value else {
            return frame.fields
        }
        return body
    }
}
