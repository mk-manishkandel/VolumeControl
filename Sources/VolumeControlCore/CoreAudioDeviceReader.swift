import AudioToolbox
import CoreAudio

/// Reads the current sound output from Core Audio.
@MainActor
public struct CoreAudioDeviceReader: AudioDeviceReading {
    public init() {}

    public func defaultOutputDevice() throws(AudioDeviceError) -> OutputDevice? {
        let id: AudioDeviceID = try readValue(
            of: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyDefaultOutputDevice,
            step: "reading the default output"
        )
        guard id != kAudioObjectUnknown else { return nil }

        let transportCode: UInt32 = try readValue(
            of: id, selector: kAudioDevicePropertyTransportType, step: "reading the connection type"
        )
        return OutputDevice(
            id: id,
            uid: try readString(of: id, selector: kAudioDevicePropertyDeviceUID, step: "reading the device id"),
            name: try readString(of: id, selector: kAudioObjectPropertyName, step: "reading the device name"),
            transport: AudioTransport(coreAudioCode: transportCode),
            hasVolumeControl: try hasMainVolumeControl(id)
        )
    }

    /// Every output device currently available. A device that can't be read
    /// is skipped rather than hiding the rest.
    public func allOutputDevices() throws(AudioDeviceError) -> [OutputDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
        guard status == noErr else { throw .coreAudio(status: status, while: "listing the sound outputs") }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        // A raw buffer, not `&ids`: `&array` points at the array struct,
        // not at its elements, so Core Audio would write over the struct.
        let buffer = UnsafeMutablePointer<AudioDeviceID>.allocate(capacity: max(count, 1))
        defer { buffer.deallocate() }
        status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, buffer)
        guard status == noErr else { throw .coreAudio(status: status, while: "listing the sound outputs") }
        // A device can disappear between the two calls: Core Audio then fills
        // fewer entries and lowers `size`, so count only what it filled.
        let filled = min(count, Int(size) / MemoryLayout<AudioDeviceID>.size)
        return (0..<filled).compactMap { index in
            let id = buffer[index]
            guard id != kAudioObjectUnknown else { return nil }
            // Only sound outputs belong here. The device list also contains
            // input-only devices (microphones), which have no output streams
            // and must never appear as an output to switch to.
            guard hasOutputStreams(id) else { return nil }
            guard let device = try? device(for: id) else { return nil }
            // Never list VolumeControl's own private aggregate devices —
            // they are plumbing, not outputs the person can choose.
            guard !device.uid.hasPrefix("io.github.mk-manishkandel.VolumeControl.") else { return nil }
            return device
        }
    }

    /// Whether the device can play sound out: it has at least one output stream.
    /// Microphones and other input-only devices have none.
    private func hasOutputStreams(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr else { return false }
        return size > 0
    }

    private func device(for id: AudioDeviceID) throws(AudioDeviceError) -> OutputDevice {
        let transportCode: UInt32 = try readValue(
            of: id, selector: kAudioDevicePropertyTransportType, step: "reading the connection type"
        )
        return OutputDevice(
            id: id,
            uid: try readString(of: id, selector: kAudioDevicePropertyDeviceUID, step: "reading the device id"),
            name: try readString(of: id, selector: kAudioObjectPropertyName, step: "reading the device name"),
            transport: AudioTransport(coreAudioCode: transportCode),
            hasVolumeControl: try hasMainVolumeControl(id)
        )
    }

    /// Whether macOS shows a working volume slider for the device.
    private func hasMainVolumeControl(_ id: AudioDeviceID) throws(AudioDeviceError) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(id, &address) else { return false }

        var isSettable: DarwinBoolean = false
        let status = AudioObjectIsPropertySettable(id, &address, &isSettable)
        guard status == noErr else {
            throw .coreAudio(status: status, while: "checking the volume control")
        }
        return isSettable.boolValue
    }

    private func readValue<Value>(
        of object: AudioObjectID,
        selector: AudioObjectPropertySelector,
        step: String
    ) throws(AudioDeviceError) -> Value where Value: BitwiseCopyable {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<Value>.size)
        let pointer = UnsafeMutableRawPointer.allocate(
            byteCount: MemoryLayout<Value>.size, alignment: MemoryLayout<Value>.alignment
        )
        defer { pointer.deallocate() }

        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        guard status == noErr else { throw .coreAudio(status: status, while: step) }
        return pointer.load(as: Value.self)
    }

    private func readString(
        of object: AudioObjectID,
        selector: AudioObjectPropertySelector,
        step: String
    ) throws(AudioDeviceError) -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)

        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        guard status == noErr else { throw .coreAudio(status: status, while: step) }
        guard let value else { throw .coreAudio(status: kAudioHardwareUnspecifiedError, while: step) }
        return value.takeRetainedValue() as String
    }
}
