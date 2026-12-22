/// A Push in software. It reads the same bytes as the real Push and remembers what it would show.
/// The tests use it, and the app uses it to draw the Push on the Mac screen.
public struct SimulatedPush: Equatable, Sendable {
    public private(set) var pads = [UInt8](repeating: 0, count: 64)
    public private(set) var controls: [UInt8: UInt8] = [:]
    public private(set) var lines = [String](
        repeating: String(repeating: " ", count: PushProtocol.displayWidth), count: PushProtocol.displayLines)
    public private(set) var userMode = false
    public private(set) var separatePressure = false

    public init() {}

    /// Returns false if a real Push would probably not understand the message.
    @discardableResult
    public mutating func receive(_ message: [UInt8]) -> Bool {
        guard let first = message.first else { return false }
        if first == 0xF0 { return receiveSysEx(message) }
        guard message.count == 3, message[1] < 128, message[2] < 128 else { return false }
        switch first {
        case 0x90:
            guard (36...99).contains(message[1]) else { return false }
            pads[Int(message[1]) - 36] = message[2]
        case 0xB0:
            controls[message[1]] = message[2]
        default:
            return false
        }
        return true
    }

    private mutating func receiveSysEx(_ message: [UInt8]) -> Bool {
        guard message.count >= 8, Array(message[1...3]) == [0x47, 0x7F, 0x15], message.last == 0xF7,
            message[1..<(message.count - 1)].allSatisfy({ $0 < 128 })
        else { return false }
        let length = Int(message[5]) << 7 | Int(message[6])
        let body = Array(message[7..<(message.count - 1)])
        guard body.count == length else { return false }
        switch message[4] {
        case 0x18...0x1B where length == 1 + PushProtocol.displayWidth && body[0] == 0:
            lines[Int(message[4]) - 0x18] = String(decoding: body.dropFirst(), as: UTF8.self)
        case 0x62 where length == 1:
            userMode = body[0] == 1
        case 0x5C where length == 1:
            separatePressure = body[0] == 0
        default:
            return false
        }
        return true
    }
}
