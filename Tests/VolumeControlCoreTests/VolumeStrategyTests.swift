import Testing
@testable import VolumeControlCore

@Suite("VolumeStrategy")
struct VolumeStrategyTests {
    @Test("leaves devices with their own volume control to macOS")
    func systemForControllableDevice() {
        let speakers = OutputDevice.fixture(transport: .builtIn, hasVolumeControl: true)
        #expect(VolumeStrategy.method(for: speakers) == .system)
    }

    @Test("uses software volume for an HDMI TV with no volume control")
    func softwareForHDMI() {
        let tv = OutputDevice.fixture(transport: .hdmi, hasVolumeControl: false)
        #expect(VolumeStrategy.method(for: tv) == .software)
    }

    @Test("uses software volume for any device without volume control")
    func softwareForOtherUncontrollable() {
        let device = OutputDevice.fixture(transport: .usb, hasVolumeControl: false)
        #expect(VolumeStrategy.method(for: device) == .software)
    }

    @Test("gives each method a readable label")
    func labels() {
        #expect(VolumeMethod.system.displayName == "System")
        #expect(VolumeMethod.software.displayName == "Software")
    }
}

extension OutputDevice {
    static func fixture(
        id: UInt32 = 42,
        uid: String = "test-device",
        name: String = "Test Device",
        transport: AudioTransport = .builtIn,
        hasVolumeControl: Bool = true
    ) -> OutputDevice {
        OutputDevice(id: id, uid: uid, name: name, transport: transport, hasVolumeControl: hasVolumeControl)
    }
}
