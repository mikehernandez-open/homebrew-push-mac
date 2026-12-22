/// A scale, as semitone offsets from its root. The list and its order follow Push 1 in Live.
public struct Scale: Equatable, Sendable {
    public let name: String
    public let steps: [Int]

    public static let all: [Scale] = [
        Scale(name: "Major", steps: [0, 2, 4, 5, 7, 9, 11]),
        Scale(name: "Minor", steps: [0, 2, 3, 5, 7, 8, 10]),
        Scale(name: "Dorian", steps: [0, 2, 3, 5, 7, 9, 10]),
        Scale(name: "Mixolydian", steps: [0, 2, 4, 5, 7, 9, 10]),
        Scale(name: "Lydian", steps: [0, 2, 4, 6, 7, 9, 11]),
        Scale(name: "Phrygian", steps: [0, 1, 3, 5, 7, 8, 10]),
        Scale(name: "Locrian", steps: [0, 1, 3, 5, 6, 8, 10]),
        Scale(name: "Diminished", steps: [0, 1, 3, 4, 6, 7, 9, 10]),
        Scale(name: "Whole-half", steps: [0, 2, 3, 5, 6, 8, 9, 11]),
        Scale(name: "Whole Tone", steps: [0, 2, 4, 6, 8, 10]),
        Scale(name: "Minor Blues", steps: [0, 3, 5, 6, 7, 10]),
        Scale(name: "Minor Pentatonic", steps: [0, 3, 5, 7, 10]),
        Scale(name: "Major Pentatonic", steps: [0, 2, 4, 7, 9]),
        Scale(name: "Harmonic Minor", steps: [0, 2, 3, 5, 7, 8, 11]),
        Scale(name: "Melodic Minor", steps: [0, 2, 3, 5, 7, 9, 11]),
        Scale(name: "Super Locrian", steps: [0, 1, 3, 4, 6, 8, 10]),
        Scale(name: "Bhairav", steps: [0, 1, 4, 5, 7, 8, 11]),
        Scale(name: "Hungarian Minor", steps: [0, 2, 3, 6, 7, 8, 11]),
        Scale(name: "Minor Gypsy", steps: [0, 1, 4, 5, 7, 8, 10]),
        Scale(name: "Hirojoshi", steps: [0, 2, 3, 7, 8]),
        Scale(name: "In-Sen", steps: [0, 1, 5, 7, 10]),
        Scale(name: "Iwato", steps: [0, 1, 5, 6, 10]),
        Scale(name: "Kumoi", steps: [0, 2, 3, 7, 9]),
        Scale(name: "Pelog", steps: [0, 1, 3, 4, 7, 8]),
        Scale(name: "Spanish", steps: [0, 1, 3, 4, 5, 6, 8, 10]),
    ]
}

/// The twelve keys, with 0 = C.
public enum Key {
    public static let names = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

    /// Keys on the two rows of buttons below the display (buttons 2 to 7), in circle-of-fifths order.
    public static let topRow = [0, 7, 2, 9, 4, 11]
    public static let bottomRow = [5, 10, 3, 8, 1, 6]
}
