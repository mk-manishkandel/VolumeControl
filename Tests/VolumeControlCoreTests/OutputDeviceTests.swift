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

@Suite("OutputDevice kind")
struct OutputDeviceKindTests {
    private func device(_ name: String, _ transport: AudioTransport) -> OutputDevice {
        OutputDevice(id: 1, uid: name, name: name, transport: transport, hasVolumeControl: false)
    }

    @Test("an HDMI device with TV in its name is a TV")
    func recognisesTV() {
        #expect(device("LG TV", .hdmi).isLikelyTV)
        #expect(device("SAMSUNG TV", .hdmi).isLikelyTV)
    }

    @Test("monitors, and names that only contain the letters, are not TVs")
    func recognisesMonitors() {
        #expect(!device("DELL U2723QE", .displayPort).isLikelyTV)
        #expect(!device("LG HDR 4K", .hdmi).isLikelyTV)
        #expect(!device("ASUS TVX27", .hdmi).isLikelyTV)
    }
}
