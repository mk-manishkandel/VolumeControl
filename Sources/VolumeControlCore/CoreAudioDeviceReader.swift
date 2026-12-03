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
