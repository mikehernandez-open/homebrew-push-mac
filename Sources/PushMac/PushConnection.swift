import CoreMIDI
import Foundation
import PushCore

/// The USB connection to the Push. It connects again automatically.
final class PushConnection {
    /// Called on the MIDI thread, with the time of the press in host ticks.
    var onEvent: ((PushEvent, UInt64) -> Void)?
    /// Called on the main queue.
    var onConnectionChange: ((Bool) -> Void)?

    private var client = MIDIClientRef()
    private var input = MIDIPortRef()
    private var output = MIDIPortRef()
    private var source = MIDIEndpointRef()
    private var destination = MIDIEndpointRef()

    /// Returns an error text, or nil.
    func start() -> String? {
        // Core MIDI sends notifications to the run loop of the thread that makes the client.
        var status = MIDIClientCreateWithBlock("Push Mac" as CFString, &client) { [weak self] message in
            if message.pointee.messageID == .msgSetupChanged {
                DispatchQueue.main.async { self?.scan() }
            }
        }
        guard status == noErr else { return "MIDI did not start (error \(status))." }
        status = MIDIInputPortCreateWithProtocol(client, "In" as CFString, ._1_0, &input) { [weak self] list, _ in
            self?.receive(list)
        }
        guard status == noErr else { return "MIDI input did not start (error \(status))." }
        status = MIDIOutputPortCreate(client, "Out" as CFString, &output)
        guard status == noErr else { return "MIDI output did not start (error \(status))." }
        scan()
        return nil
    }

    private func receive(_ list: UnsafePointer<MIDIEventList>) {
        for packet in list.unsafeSequence() {
            let time = packet.pointee.timeStamp == 0 ? mach_absolute_time() : packet.pointee.timeStamp
            for word in packet.words() {
                if let event = PushEvent(universalPacketWord: word) { onEvent?(event, time) }
            }
        }
    }

    private func scan() {
        let newSource = (0..<MIDIGetNumberOfSources()).map(MIDIGetSource).first(where: Self.isPush) ?? 0
        let newDestination = (0..<MIDIGetNumberOfDestinations()).map(MIDIGetDestination).first(where: Self.isPush) ?? 0
        guard newSource != source || newDestination != destination else { return }
        if source != 0 { MIDIPortDisconnectSource(input, source) }
        (source, destination) = (newSource, newDestination)
        if source != 0 { MIDIPortConnectSource(input, source, nil) }
        onConnectionChange?(source != 0 && destination != 0)
    }

    private static func isPush(_ endpoint: MIDIEndpointRef) -> Bool {
        var name: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name) == noErr, let name else { return false }
        return PushProtocol.isUserPort(name: name.takeRetainedValue() as String)
    }

    func send(_ messages: [[UInt8]]) {
        guard destination != 0 else { return }
        for message in messages {
            // A display line is the longest message, with 77 bytes. A list holds one packet of 256 bytes.
            var list = MIDIPacketList()
            withUnsafeMutablePointer(to: &list) { pointer in
                let packet = MIDIPacketListInit(pointer)
                _ = MIDIPacketListAdd(pointer, MemoryLayout<MIDIPacketList>.size, packet, 0, message.count, message)
                MIDISend(output, destination, pointer)
            }
        }
    }
}
