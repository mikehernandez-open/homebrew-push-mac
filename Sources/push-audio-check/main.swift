// Checks the sampler without a sound output, so that it can run on a cloud Mac.
// The checks marked "Info" answer open questions in the plan. They do not make the run fail.
import AVFoundation
import PushAudio

let sampleRate = 48_000.0
let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
let bufferFrames: AVAudioFrameCount = 64

/// Renders `seconds` of sound. `actions` run at their time, in seconds, between buffers.
func render(
    program: UInt8, seconds: Double, actions: [(time: Double, run: (AVAudioUnitSampler) -> Void)]
) throws -> (samples: [Float], slowestBuffer: Double) {
    let engine = AVAudioEngine()
    let instrument = Instrument()
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: bufferFrames)
    engine.attach(instrument.sampler)
    engine.connect(instrument.sampler, to: engine.mainMixerNode, format: format)
    try engine.start()
    try instrument.load(program: program)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: bufferFrames)!
    var samples: [Float] = []
    var waiting = actions.sorted { $0.time < $1.time }
    var slowest = 0.0
    while Double(samples.count) < seconds * sampleRate {
        while let next = waiting.first, next.time * sampleRate <= Double(samples.count) {
            next.run(instrument.sampler)
            waiting.removeFirst()
        }
        let start = DispatchTime.now().uptimeNanoseconds
        guard try engine.renderOffline(bufferFrames, to: buffer) == .success else { break }
        slowest = max(slowest, Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        samples += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
    }
    engine.stop()
    return (samples, slowest)
}

func level(_ samples: [Float], from: Double, to: Double) -> Double {
    let part = samples[Int(from * sampleRate)..<min(samples.count, Int(to * sampleRate))]
    return (part.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(1, part.count))).squareRoot()
}

/// Average change between samples, divided by the level. It is larger for a brighter sound.
func brightness(_ samples: [Float], from: Double, to: Double) -> Double {
    let part = Array(samples[Int(from * sampleRate)..<Int(to * sampleRate)])
    let steps = zip(part, part.dropFirst()).map { $1 - $0 }
    return level(steps, from: 0, to: Double(steps.count) / sampleRate) / max(1e-9, level(part, from: 0, to: to - from))
}

func text(_ value: Double) -> String { String(format: "%.4f", value) }

var failures = 0
func check(_ name: String, _ passed: Bool, _ detail: String) {
    print("\(passed ? "PASS" : "FAIL")  \(name): \(detail)")
    if !passed { failures += 1 }
}

func note(_ note: UInt8, _ velocity: UInt8) -> (AVAudioUnitSampler) -> Void {
    { $0.startNote(note, withVelocity: velocity, onChannel: 0) }
}

// Piano
let loud = try render(program: Instrument.piano, seconds: 1, actions: [(0, note(60, 120))]).samples
let soft = try render(program: Instrument.piano, seconds: 1, actions: [(0, note(60, 30))]).samples
let peak = loud.map(abs).max() ?? 0
check("Piano makes a sound", peak > 0.01, "peak \(text(Double(peak)))")
check("A harder hit is louder", level(loud, from: 0, to: 1) > 1.5 * level(soft, from: 0, to: 1),
    "level \(text(level(soft, from: 0, to: 1))) at 30, \(text(level(loud, from: 0, to: 1))) at 120")
if let onset = loud.firstIndex(where: { abs($0) > peak / 10 }) {
    print("Info  Silence and rise at the start of the piano sound: \(text(Double(onset) / sampleRate * 1000)) ms to 10% of the peak")
}

let released = try render(
    program: Instrument.piano, seconds: 3,
    actions: [(0, note(60, 100)), (0.5, { $0.stopNote(60, onChannel: 0) })]).samples
check("A released note stops", level(released, from: 2.5, to: 3) < 0.05 * level(released, from: 0, to: 0.5),
    "level \(text(level(released, from: 2.5, to: 3))) after release")

// Ten strings notes together. Each one must add its own frequency.
let chord: [UInt8] = [48, 52, 55, 59, 62, 65, 69, 72, 76, 79]
func strength(_ samples: [Float], note: UInt8) -> Double {
    let step = 2 * Double.pi * 440 * pow(2, (Double(note) - 69) / 12) / sampleRate
    var real = 0.0, imaginary = 0.0
    for (index, sample) in samples.enumerated() {
        real += Double(sample) * cos(step * Double(index))
        imaginary += Double(sample) * sin(step * Double(index))
    }
    return (real * real + imaginary * imaginary).squareRoot() / Double(samples.count)
}
let all = try render(program: Instrument.piano, seconds: 1, actions: chord.map { (0, note($0, 90)) })
var missing: [UInt8] = []
for missingNote in chord {
    let without = try render(
        program: Instrument.piano, seconds: 1, actions: chord.filter { $0 != missingNote }.map { (0, note($0, 90)) })
    if strength(all.samples, note: missingNote) < 1.2 * strength(without.samples, note: missingNote) { missing.append(missingNote) }
}
check("Ten notes play together", missing.isEmpty, "notes not found: \(missing)")
print("Info  Slowest 64-sample buffer with ten notes: \(text(all.slowestBuffer)) ms of 1.3333 ms")

// Controls that the plan needs in a later phase
func compare(_ name: String, from: Double, to: Double, _ change: @escaping (AVAudioUnitSampler) -> Void, at time: Double = 0) throws {
    let plain = try render(program: Instrument.strings, seconds: 2, actions: [(0.01, note(60, 90))]).samples
    let changed = try render(
        program: Instrument.strings, seconds: 2, actions: [(time, change), (0.01, note(60, 90))]).samples
    let levels = (level(plain, from: from, to: to), level(changed, from: from, to: to))
    let bright = (brightness(plain, from: from, to: to), brightness(changed, from: from, to: to))
    let differs = abs(levels.1 / levels.0 - 1) > 0.05 || abs(bright.1 / bright.0 - 1) > 0.05
    print("Info  \(name): \(differs ? "CHANGES the sound" : "no clear change"), level \(text(levels.0)) to \(text(levels.1)), brightness \(text(bright.0)) to \(text(bright.1))")
}
try compare("Strings, no change (control)", from: 1.2, to: 2, { _ in })
try compare("Strings, pressure for one note", from: 1.2, to: 2, { $0.sendPressure(forKey: 60, withValue: 127, onChannel: 0) }, at: 1)
try compare("Strings, pressure for all notes", from: 1.2, to: 2, { $0.sendPressure(127, onChannel: 0) }, at: 1)
try compare("Strings, expression (controller 11)", from: 1.2, to: 2, { $0.sendController(11, withValue: 40, onChannel: 0) }, at: 1)
try compare("Strings, attack (controller 73)", from: 0.01, to: 0.4, { $0.sendController(73, withValue: 127, onChannel: 0) })
try compare("Strings, brightness (controller 74)", from: 1.2, to: 2, { $0.sendController(74, withValue: 10, onChannel: 0) })

exit(failures == 0 ? 0 : 1)
