import Foundation

/// Builds frames for the protobuf channel of the Drops.
///
/// Wire shape, confirmed byte-for-byte against captures:
///
///     00 | 22 <len> | 0A <len> | <event>
///     │    │          │          └─ the event message itself
///     │    │          └─ field 1 (length-delimited)
///     │    └─ field 4 (length-delimited)
///     └─ prefix byte, 0x00 in every frame seen so far
///
/// A real notification `00 22 06 0A 04 52 02 08 12` decodes as f4{f1{f10{f1=18}}},
/// and the encoder below reproduces exactly that layout.
///
/// This is a *synthesiser*, not a verified command set. Only the container is proven;
/// the event bodies are hypotheses being tested against the earbuds. Every write is
/// logged and its effect is checked against the status the earbuds send back, so a
/// wrong guess shows up as "no change" rather than as silent damage.
enum ProtoEncode {

    enum Value {
        case varint(UInt64)
        case bytes(Data)
    }

    struct Field {
        let number: Int
        let value: Value
    }

    /// Encodes fields into a protobuf message body.
    static func message(_ fields: [Field]) -> Data {
        var out = Data()
        for field in fields {
            switch field.value {
            case .varint(let value):
                out.append(varint(UInt64(field.number) << 3 | 0))
                out.append(varint(value))
            case .bytes(let payload):
                out.append(varint(UInt64(field.number) << 3 | 2))
                out.append(varint(UInt64(payload.count)))
                out.append(payload)
            }
        }
        return out
    }

    static func varint(_ value: UInt64) -> Data {
        var value = value
        var out = Data()
        repeat {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            out.append(byte)
        } while value != 0
        return out
    }

    /// Wraps an event body in the transport envelope the earbuds expect.
    static func frame(_ event: Data) -> Data {
        let inner = message([Field(number: 1, value: .bytes(event))])
        let outer = message([Field(number: 4, value: .bytes(inner))])
        return Data([0x00]) + outer
    }

    // MARK: Convenience builders

    /// `f<n>{ … }` — a nested message field.
    static func nested(_ number: Int, _ fields: [Field]) -> Field {
        Field(number: number, value: .bytes(message(fields)))
    }

    /// `f<n> = value`
    static func int(_ number: Int, _ value: Int) -> Field {
        Field(number: number, value: .varint(UInt64(value)))
    }
}

/// Candidate commands for the Drops, in order from most to least likely.
///
/// The earbuds *report* a noise-mode change as
/// `f3{ f1{f1=2 f2=1} f2{ f2{ f1=<mode> f2=[3B] f3=3 } } }`,
/// but a report is not necessarily the same as a request. Rather than pick one guess,
/// the app can send each candidate in turn and watch whether the earbuds' own status
/// changes — the earbuds are the judge, not us.
enum DropsCommand {

    /// The noise-mode frame exactly as the earbuds themselves send it, mode substituted.
    ///
    /// This is the strongest candidate, and the reason is the byte layout. Every other
    /// event on this channel wraps its content in `f4{f1{…}}` — buttons, case, pulse,
    /// status. The noise frame does not: it starts at field 3 straight after the prefix:
    ///
    ///     00 1A 13 0A 04 08 02 10 01 12 0B 12 09 08 02 12 03 02 01 03 18 03
    ///     │  └ f3 ┘ └─ f1{f1=2 f2=1} ─┘ └──── f2{f2{f1=2 f2=[02 01 03] f3=3}} ────┘
    ///
    /// Two things earlier attempts got wrong: they wrapped this in the `f4{f1}` envelope
    /// that does not belong here, and they dropped the three opaque bytes `02 01 03` in
    /// `f2`. Both are kept now, so the frame differs from a real one only in the mode.
    ///
    /// Whether the earbuds treat this as a command or as a report is still unproven —
    /// it is what they *send*, not what Alice *writes*. But if the device echoes the
    /// command it accepts, this is that command, byte for byte.
    static func noiseModeExact(_ mode: DropsProtocol.NoiseMode) -> Data {
        let inner = ProtoEncode.message([
            ProtoEncode.int(1, mode.rawValue),
            ProtoEncode.Field(number: 2, value: .bytes(Data([0x02, 0x01, 0x03]))),
            ProtoEncode.int(3, 3)
        ])
        let body = ProtoEncode.message([
            ProtoEncode.nested(1, [ProtoEncode.int(1, 2), ProtoEncode.int(2, 1)]),
            ProtoEncode.nested(2, [ProtoEncode.nested(2, inner)])
        ])
        // Deliberately no `frame()`: this event is not wrapped in f4{f1}.
        return Data([0x00]) + ProtoEncode.message([
            ProtoEncode.Field(number: 3, value: .bytes(body))
        ])
    }

    /// Just the mode, wrapped the same way as the report but without its decoration.
    static func noiseModeMinimal(_ mode: DropsProtocol.NoiseMode) -> Data {
        let body = ProtoEncode.message([
            ProtoEncode.nested(3, [
                ProtoEncode.nested(2, [
                    ProtoEncode.nested(2, [ProtoEncode.int(1, mode.rawValue)])
                ])
            ])
        ])
        return ProtoEncode.frame(body)
    }

    /// A verbatim echo of the report shape, with the mode substituted.
    static func noiseModeEcho(_ mode: DropsProtocol.NoiseMode) -> Data {
        let body = ProtoEncode.message([
            ProtoEncode.nested(3, [
                ProtoEncode.nested(1, [ProtoEncode.int(1, 2), ProtoEncode.int(2, 1)]),
                ProtoEncode.nested(2, [
                    ProtoEncode.nested(2, [
                        ProtoEncode.int(1, mode.rawValue),
                        ProtoEncode.Field(number: 2, value: .bytes(Data(repeating: 0, count: 0))),
                        ProtoEncode.int(3, 3)
                    ])
                ])
            ])
        ])
        return ProtoEncode.frame(body)
    }

    /// The mode placed where the status snapshot keeps it: `f2{ f1{ f2{ f1=mode } } }`.
    static func noiseModeAsState(_ mode: DropsProtocol.NoiseMode) -> Data {
        let body = ProtoEncode.message([
            ProtoEncode.nested(2, [
                ProtoEncode.nested(1, [
                    ProtoEncode.nested(2, [ProtoEncode.int(1, mode.rawValue)])
                ])
            ])
        ])
        return ProtoEncode.frame(body)
    }

    /// All three candidates, so the user can try them in order.
    static func noiseCandidates(_ mode: DropsProtocol.NoiseMode) -> [(name: String, data: Data)] {
        [
            ("точная", noiseModeExact(mode)),
            ("minimal", noiseModeMinimal(mode)),
            ("echo", noiseModeEcho(mode)),
            ("as state", noiseModeAsState(mode)),
        ]
    }
}