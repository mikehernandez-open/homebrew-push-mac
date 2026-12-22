import CoreAudio
import Foundation

/// The sound output that is selected in macOS.
struct OutputDevice {
    let id: AudioObjectID

    static func current() -> OutputDevice? {
        var id = AudioObjectID(kAudioObjectUnknown)
        guard read(AudioObjectID(kAudioObjectSystemObject), address(kAudioHardwarePropertyDefaultOutputDevice), &id),
            id != kAudioObjectUnknown
        else { return nil }
        return OutputDevice(id: id)
    }

    var name: String {
        var name: Unmanaged<CFString>?
        guard Self.read(id, Self.address(kAudioObjectPropertyName), &name), let name else { return "Unknown" }
        return name.takeRetainedValue() as String
    }

    var bufferFrames: Int {
        var frames: UInt32 = 0
        _ = Self.read(id, Self.address(kAudioDevicePropertyBufferFrameSize), &frames)
        return Int(frames)
    }

    /// The device can refuse the size, so read `bufferFrames` after this call.
    func requestBufferFrames(_ frames: Int) {
        var value = UInt32(frames)
        var address = Self.address(kAudioDevicePropertyBufferFrameSize)
        AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: inout T) -> Bool {
        var address = address
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        } == noErr
    }
}
