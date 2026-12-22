/// Delays from the press to the sound, in milliseconds.
public struct LatencyStats: Equatable, Sendable {
    public private(set) var values: [Double] = []

    /// The limits come from the plan: 10 ms or less, with a variation of approximately 1 ms.
    public static let hitsNeeded = 50
    public static let maximumAverage = 10.0
    public static let maximumVariation = 1.0

    public init() {}

    public mutating func add(_ milliseconds: Double) { values.append(milliseconds) }

    public var average: Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
    public var slowest: Double? { values.max() }

    /// The standard deviation.
    public var variation: Double? {
        guard let average, values.count > 1 else { return nil }
        let sum = values.reduce(0) { $0 + ($1 - average) * ($1 - average) }
        return (sum / Double(values.count - 1)).squareRoot()
    }

    /// Nil until there are enough hits.
    public var passes: Bool? {
        guard values.count >= Self.hitsNeeded, let average, let variation else { return nil }
        return average <= Self.maximumAverage && variation <= Self.maximumVariation
    }
}
