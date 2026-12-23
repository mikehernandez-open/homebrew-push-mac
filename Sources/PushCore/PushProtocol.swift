/// MIDI messages of the Push 1. There is no official list, so each value needs a test on a real device.
public enum PushButton: UInt8, CaseIterable, Sendable {
    case shift = 49
    case octaveDown = 54
    case octaveUp = 55
    case accent = 57
    case scales = 58
}

/// Something that the user did on the Push.
public enum PushEvent: Equatable, Sendable {
    case padDown(Pad, velocity: Int)
    case padUp(Pad)
    case padPressure(Pad, Int)
    /// One pressure value for all the pads. It means that the Push did not accept the separate-pressure mode.
    case channelPressure(Int)
    case button(PushButton, down: Bool)
    /// The two rows of eight buttons below the display. Row 0 is nearest to the display.
    case displayButton(row: Int, column: Int, down: Bool)
    /// The knobs above the display, 0 to 7. Positive is clockwise.
    case knob(Int, delta: Int)
    case volumeKnob(delta: Int)

    /// Returns nil for messages that the app does not use, such as a touch on a knob (notes 0 to 12).
    public init?(status: UInt8, data1: UInt8, data2: UInt8) {
        let value = Int(data2)
        switch status & 0xF0 {
        case 0x90, 0x80:
            guard let pad = PushProtocol.pad(note: data1) else { return nil }
            self = status & 0xF0 == 0x90 && data2 > 0 ? .padDown(pad, velocity: value) : .padUp(pad)
        case 0xA0:
            guard let pad = PushProtocol.pad(note: data1) else { return nil }
            self = .padPressure(pad, value)
        case 0xD0:
            self = .channelPressure(Int(data1))
        case 0xB0:
            switch data1 {
            case 20...27: self = .displayButton(row: 0, column: Int(data1) - 20, down: value > 0)
            case 102...109: self = .displayButton(row: 1, column: Int(data1) - 102, down: value > 0)
            case 71...78: self = .knob(Int(data1) - 71, delta: PushProtocol.delta(data2))
            case 79: self = .volumeKnob(delta: PushProtocol.delta(data2))
            default:
                guard let button = PushButton(rawValue: data1) else { return nil }
                self = .button(button, down: value > 0)
            }
        default:
            return nil
        }
    }

    /// Reads one word of the Universal MIDI Packet format. Only MIDI 1.0 channel messages are used.
    public init?(universalPacketWord word: UInt32) {
        guard word >> 28 == 0x2 else { return nil }
        self.init(
            status: UInt8(truncatingIfNeeded: word >> 16),
            data1: UInt8(truncatingIfNeeded: word >> 8),
            data2: UInt8(truncatingIfNeeded: word))
    }
}

public enum PushProtocol {
    static let header: [UInt8] = [0xF0, 0x47, 0x7F, 0x15]
    public static let displayLines = 4
    public static let displayWidth = 68
    /// The display has four groups of 17 characters, with a gap between them.
    public static let segmentWidth = 17

    static func pad(note: UInt8) -> Pad? {
        (36...99).contains(note) ? Pad(index: Int(note) - 36) : nil
    }

    public static func note(for pad: Pad) -> UInt8 { UInt8(36 + pad.index) }

    /// Knobs send 1 to 63 clockwise and 127 to 64 counterclockwise.
    static func delta(_ value: UInt8) -> Int { value < 64 ? Int(value) : Int(value) - 128 }

    public static func userMode(_ on: Bool) -> [UInt8] {
        header + [0x62, 0x00, 0x01, on ? 0x01 : 0x00, 0xF7]
    }

    public static func separatePadPressure(_ on: Bool) -> [UInt8] {
        header + [0x5C, 0x00, 0x01, on ? 0x00 : 0x01, 0xF7]
    }

    public static func display(line: Int, text: String) -> [UInt8] {
        precondition((0..<displayLines).contains(line))
        var bytes = text.unicodeScalars.prefix(displayWidth).map { scalar -> UInt8 in
            (32...126).contains(scalar.value) ? UInt8(scalar.value) : UInt8(ascii: "?")
        }
        bytes += [UInt8](repeating: 32, count: displayWidth - bytes.count)
        return header + [0x18 + UInt8(line), 0x00, 0x45, 0x00] + bytes + [0xF7]
    }

    public static func padLight(_ pad: Pad, color: UInt8) -> [UInt8] { [0x90, note(for: pad), color] }

    public static func controlLight(_ controller: UInt8, value: UInt8) -> [UInt8] { [0xB0, controller, value] }

    public static func displayButtonController(row: Int, column: Int) -> UInt8 {
        UInt8((row == 0 ? 20 : 102) + column)
    }

    /// True for the USB connection that the app uses. The Push also has a Live Port, which we leave alone.
    public static func isUserPort(name: String) -> Bool {
        name.contains("Ableton Push") && !name.contains("Push 2") && !name.contains("Push 3")
            && name.hasSuffix("User Port")
    }
}

/// Light values. Pads and the second button row use the 128-color palette.
public enum Light {
    public static let off: UInt8 = 0
    public static let padWhite: UInt8 = 3
    public static let padGreen: UInt8 = 21
    public static let padBlue: UInt8 = 45
    public static let padDimWhite: UInt8 = 1

    public static let buttonDim: UInt8 = 1
    public static let buttonBright: UInt8 = 4

    /// The first row below the display has only red, amber, yellow and green.
    public static let topRowDim: UInt8 = 7
    public static let topRowGreen: UInt8 = 22
}
