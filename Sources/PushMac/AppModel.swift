import CoreAudio
import Foundation
import PushAudio
import PushCore
import os

/// Connects the Push, the controller, and the sound engine.
///
/// The fast path is `receive`: it runs on the MIDI thread and starts the sound before all other work.
final class AppModel: ObservableObject {
    @Published private(set) var screen = SimulatedPush()
    @Published private(set) var pressures: [Pad: Int] = [:]
    @Published private(set) var connected = false
    @Published private(set) var midiError: String?
    @Published private(set) var sound = SoundEngine.Status()
    @Published private(set) var stats = LatencyStats()
    @Published private(set) var overloads = 0
    @Published private(set) var sawChannelPressure = false
    @Published private(set) var volume = 0.8
    @Published var bufferFrames = 64 { didSet { engine.setBufferFrames(bufferFrames); resetTest() } }
    @Published var onePadTest = false { didSet { setOnePadTest() } }

    /// `lock` protects the controller. It gives priority to the MIDI thread when that thread waits.
    private let lock = OSAllocatedUnfairLock()
    private let controller = PushController()
    private let engine = SoundEngine()
    private let connection = PushConnection()
    private let lightsQueue = DispatchQueue(label: "push.lights", qos: .userInitiated)
    private var timer: Timer?

    func start() {
        engine.onStatusChange = { [weak self] in self?.sound = $0 }
        engine.start(bufferFrames: bufferFrames, volume: volume)
        connection.onEvent = { [weak self] in self?.receive($0, time: $1) }
        connection.onConnectionChange = { [weak self] in self?.connectionChanged($0) }
        midiError = connection.start()
        updateLights()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.poll() }
    }

    func stop() {
        perform { $0.releaseAll() }
        lightsQueue.sync { connection.send(PushController.disconnectMessages()) }
        // Core MIDI needs a moment to send the last messages before the app closes.
        Thread.sleep(forTimeInterval: 0.1)
    }

    // MARK: Events

    /// Also used for the mouse, so that the app works without a Push.
    func receive(_ event: PushEvent, time: UInt64 = mach_absolute_time()) {
        let seconds = Double(AudioConvertHostTimeToNanos(time)) / 1_000_000_000
        perform(time: time) { $0.handle(event, time: seconds) }
    }

    func setVolume(_ value: Double) { perform { $0.setVolume(value) } }

    private func perform(time: UInt64 = mach_absolute_time(), _ action: (PushController) -> [SoundCommand]) {
        lock.lock()
        engine.perform(action(controller), pressTime: time)
        let needsUpdate = controller.needsUpdate
        lock.unlock()
        if needsUpdate { updateLights() }
    }

    private func updateLights() {
        lightsQueue.async { [self] in show(lock.withLockUnchecked { controller.updates() }) }
    }

    /// Runs on the lights queue.
    private func show(_ messages: [[UInt8]]) {
        guard !messages.isEmpty else { return }
        connection.send(messages)
        DispatchQueue.main.async { [self] in
            var next = screen
            for message in messages { next.receive(message) }
            screen = next
        }
    }

    private func connectionChanged(_ isConnected: Bool) {
        connected = isConnected
        perform { $0.releaseAll() }
        guard isConnected else { return }
        lightsQueue.async { [self] in show(lock.withLockUnchecked { controller.connectMessages() }) }
    }

    // MARK: Screen and test

    private func poll() {
        let (newPressures, channel, newVolume) = lock.withLockUnchecked {
            (controller.pressures, controller.sawChannelPressure, controller.volume)
        }
        if newPressures != pressures { pressures = newPressures }
        if channel != sawChannelPressure { sawChannelPressure = channel }
        if newVolume != volume { volume = newVolume }
        if engine.overloadCount != overloads { overloads = engine.overloadCount }
        if let latency = engine.takeLatency() { stats.add(latency) }
    }

    private func setOnePadTest() {
        perform { controller in
            let ended = controller.releaseAll()
            controller.onePadTest = onePadTest
            return ended
        }
        resetTest()
    }

    func resetTest() {
        stats = LatencyStats()
        engine.resetOverloads()
    }
}
