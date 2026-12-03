import CoreAudio
import Testing
@testable import VolumeControlCore

@Suite("AudioTransport")
struct AudioTransportTests {
    @Test("maps Core Audio transport codes to transports", arguments: [
        (kAudioDeviceTransportTypeBuiltIn, AudioTransport.builtIn),
        (kAudioDeviceTransportTypeHDMI, AudioTransport.hdmi),
        (kAudioDeviceTransportTypeDisplayPort, AudioTransport.displayPort),
        (kAudioDeviceTransportTypeUSB, AudioTransport.usb),
        (kAudioDeviceTransportTypeBluetooth, AudioTransport.bluetooth),
        (kAudioDeviceTransportTypeBluetoothLE, AudioTransport.bluetooth),
        (kAudioDeviceTransportTypeAirPlay, AudioTransport.airPlay),
        (kAudioDeviceTransportTypeThunderbolt, AudioTransport.thunderbolt),
        (kAudioDeviceTransportTypeVirtual, AudioTransport.virtual),
        (kAudioDeviceTransportTypeAggregate, AudioTransport.aggregate),
    ])
    func mapsKnownCodes(code: UInt32, expected: AudioTransport) {
        #expect(AudioTransport(coreAudioCode: code) == expected)
    }

    @Test("maps an unknown code to other")
    func mapsUnknownCode() {
        #expect(AudioTransport(coreAudioCode: 0x1234_5678) == .other)
    }

    @Test("gives each transport a readable name")
    func readableNames() {
        #expect(AudioTransport.hdmi.displayName == "HDMI")
        #expect(AudioTransport.builtIn.displayName == "Built-in")
        #expect(AudioTransport.displayPort.displayName == "DisplayPort")
    }
}
