/// A pad position. Row 0 is the bottom row and column 0 is the left column.
public struct Pad: Hashable, Sendable {
    public let row: Int
    public let column: Int

    public init(row: Int, column: Int) {
        precondition((0..<8).contains(row) && (0..<8).contains(column))
        self.row = row
        self.column = column
    }

    /// 0 to 63, from the bottom left.
    public var index: Int { row * 8 + column }

    public init(index: Int) { self.init(row: index / 8, column: index % 8) }

    public static let all = (0..<64).map(Pad.init(index:))
}

public enum PadRole: Equatable, Sendable { case root, inScale, outOfScale, silent }

/// How the notes go across the pads. The names are the same as in Live.
public enum Arrangement: String, CaseIterable, Sendable {
    case fourthUp = "4th ^"
    case fourthRight = "4th >"
    case thirdUp = "3rd ^"
    case thirdRight = "3rd >"
    case sequentUp = "Seq ^"
    case sequentRight = "Seq >"

    /// True when the next note is on the pad to the right, and the larger interval is one row up.
    var nextNoteIsRight: Bool { self == .fourthUp || self == .thirdUp || self == .sequentUp }

    /// The larger interval, in scale steps for In Key and in semitones for Chromatic.
    /// Sequent uses all 8 pads of a line before the next line, so no note is on two pads.
    func interval(inKey: Bool) -> Int {
        switch self {
        case .fourthUp, .fourthRight: inKey ? 3 : 5
        case .thirdUp, .thirdRight: inKey ? 2 : 4
        case .sequentUp, .sequentRight: 8
        }
    }
}

/// Gives the note for each pad.
public struct PadLayout: Equatable, Sendable {
    public var root = 0
    public var scale = Scale.all[0]
    /// In Key shows only the notes of the scale. Chromatic shows all notes.
    public var inKey = true
    /// Fixed keeps the pads near C when the key changes. Otherwise the bottom-left pad is the root.
    public var fixed = false
    public var octave = 0
    public var arrangement = Arrangement.fourthUp

    public static let octaveRange = -3...4
    /// The bottom-left note in C at octave 0 (C1 in Live, where middle C is C3).
    static let baseNote = 36

    public init() {}

    /// Nil when the note is outside the MIDI range.
    public func note(for pad: Pad) -> Int? {
        let base = Self.baseNote + 12 * octave
        let (small, large) = arrangement.nextNoteIsRight ? (pad.column, pad.row) : (pad.row, pad.column)
        let position = small + arrangement.interval(inKey: inKey) * large
        let note: Int
        if inKey {
            let degree = firstDegree + position
            let size = scale.steps.count
            let octaves = Int((Double(degree) / Double(size)).rounded(.down))
            note = base + root + 12 * octaves + scale.steps[degree - octaves * size]
        } else {
            note = base + (fixed ? 0 : root) + position
        }
        return (0...127).contains(note) ? note : nil
    }

    /// In Fixed mode, the first scale degree at or above C. It is zero or negative.
    private var firstDegree: Int {
        guard fixed else { return 0 }
        let below = scale.steps.filter { root + $0 >= 12 }.count
        return root == 0 ? 0 : -below
    }

    public func role(of pad: Pad) -> PadRole {
        guard let note = note(for: pad) else { return .silent }
        let interval = ((note - root) % 12 + 12) % 12
        if interval == 0 { return .root }
        return scale.steps.contains(interval) ? .inScale : .outOfScale
    }
}
