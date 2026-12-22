import AVFoundation

/// Apple's sampler with an instrument from the sound bank that is part of macOS.
public final class Instrument {
    public static let piano: UInt8 = 0
    public static let strings: UInt8 = 48

    static let soundBank = URL(
        fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")

    public let sampler = AVAudioUnitSampler()

    public init() {}

    /// Load after the sampler is attached to an engine.
    public func load(program: UInt8) throws {
        try sampler.loadSoundBankInstrument(
            at: Self.soundBank, program: program,
            bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB), bankLSB: UInt8(kAUSampler_DefaultBankLSB))
    }
}
