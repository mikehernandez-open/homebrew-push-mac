import AVFoundation
import CoreAudio
import PushCore
import Synchronization

/// Plays the sound commands with the smallest delay that the output device permits.
public final class SoundEngine {
    public struct Status: Equatable, Sendable {
        public var running = false
        public var deviceName = "No output"
        public var bufferFrames = 0
        public var sampleRate = 0.0
        /// The delay that macOS reports for the output device, in milliseconds.
        public var outputDelay = 0.0
        public var error: String?

        public init() {}
    }

    public static let bufferChoices = [32, 64, 128, 256]

    /// Called on the main queue when the output changes, for example when headphones are connected.
    public var onStatusChange: ((Status) -> Void)?

    private let engine = AVAudioEngine()
    private let instrument = Instrument()
    private let probe = LatencyProbe()
    private let overloads = Atomic<Int>(0)
    private let overloadQueue = DispatchQueue(label: "push.overload")
    private var overloadListener: (device: AudioObjectID, block: AudioObjectPropertyListenerBlock)?
    private var requestedFrames = 64
    private var configurationObserver: NSObjectProtocol?

    public init() {
        engine.attach(instrument.sampler)
        engine.connect(instrument.sampler, to: engine.mainMixerNode, format: nil)
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in self?.restart() }
    }

    // MARK: Fast path

    /// Call this on the thread that receives the MIDI message. `pressTime` is in host ticks.
    public func perform(_ commands: [SoundCommand], pressTime: UInt64) {
        for command in commands {
            switch command {
            case .noteOn(let note, let velocity):
                instrument.sampler.startNote(UInt8(note), withVelocity: UInt8(velocity), onChannel: 0)
                // After the note, so that the result is never too small.
                probe.noteStarted(pressTime: pressTime)
            case .noteOff(let note):
                instrument.sampler.stopNote(UInt8(note), onChannel: 0)
            case .pressure(let note, let value):
                instrument.sampler.sendPressure(forKey: UInt8(note), withValue: UInt8(value), onChannel: 0)
            case .volume(let volume):
                engine.mainMixerNode.outputVolume = Float(volume)
            }
        }
    }

    // MARK: Control, on the main queue

    public func start(bufferFrames: Int, volume: Double) {
        requestedFrames = bufferFrames
        engine.mainMixerNode.outputVolume = Float(volume)
        restart()
    }

    public func setBufferFrames(_ frames: Int) {
        requestedFrames = frames
        restart()
    }

    private func restart() {
        engine.stop()
        var status = Status()
        defer { onStatusChange?(status) }
        guard let device = OutputDevice.current() else {
            status.error = "macOS has no sound output."
            return
        }
        device.requestBufferFrames(requestedFrames)
        listenForOverloads(on: device)
        do {
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: nil)
            probe.attach(to: engine.outputNode)
            engine.prepare()
            try engine.start()
            try instrument.load(program: Instrument.piano)
            status.running = true
        } catch {
            status.error = error.localizedDescription
        }
        status.deviceName = device.name
        status.bufferFrames = device.bufferFrames
        status.sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        status.outputDelay = engine.outputNode.presentationLatency * 1000
    }

    /// The delay of the newest hit in milliseconds: from the MIDI message to the sound at the output.
    /// It does not include the time that the Push needs to find the press.
    public func takeLatency() -> Double? {
        probe.takeResult().map { $0 + engine.outputNode.presentationLatency * 1000 }
    }

    /// How many times the Mac was too slow to fill the sound buffer. Each time can make a click.
    public var overloadCount: Int { overloads.load(ordering: .relaxed) }

    public func resetOverloads() { overloads.store(0, ordering: .relaxed) }

    private func listenForOverloads(on device: OutputDevice) {
        var address = OutputDevice.address(kAudioDeviceProcessorOverload)
        if let old = overloadListener {
            AudioObjectRemovePropertyListenerBlock(old.device, &address, overloadQueue, old.block)
        }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.overloads.add(1, ordering: .relaxed)
        }
        AudioObjectAddPropertyListenerBlock(device.id, &address, overloadQueue, block)
        overloadListener = (device.id, block)
    }
}

/// Finds the first sound buffer that starts after a note, and the time when the Mac plays that buffer.
/// The sound thread uses only atomic values, so it never waits.
private final class LatencyProbe {
    private let pressTime = Atomic<UInt64>(0)
    /// Host ticks from the press to the start of the buffer. Zero means that there is no new result.
    private let result = Atomic<UInt64>(0)
    private var unit: AudioUnit?

    func noteStarted(pressTime time: UInt64) {
        // Keep the oldest press if two notes start in the same buffer.
        _ = pressTime.compareExchange(expected: 0, desired: time, ordering: .relaxed)
    }

    func takeResult() -> Double? {
        let ticks = result.exchange(0, ordering: .relaxed)
        return ticks == 0 ? nil : Double(AudioConvertHostTimeToNanos(ticks)) / 1_000_000
    }

    func attach(to node: AVAudioOutputNode) {
        guard let new = node.audioUnit, new != unit else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let unit { AudioUnitRemoveRenderNotify(unit, Self.callback, context) }
        AudioUnitAddRenderNotify(new, Self.callback, context)
        unit = new
    }

    private static let callback: AURenderCallback = { context, flags, time, _, _, _ in
        guard flags.pointee.contains(.unitRenderAction_PreRender), time.pointee.mFlags.contains(.hostTimeValid) else {
            return noErr
        }
        let probe = Unmanaged<LatencyProbe>.fromOpaque(context).takeUnretainedValue()
        let press = probe.pressTime.exchange(0, ordering: .relaxed)
        if press != 0, time.pointee.mHostTime > press {
            probe.result.store(time.pointee.mHostTime - press, ordering: .relaxed)
        }
        return noErr
    }
}
