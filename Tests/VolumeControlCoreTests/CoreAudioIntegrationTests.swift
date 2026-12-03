import Testing
@testable import VolumeControlCore

/// Talks to the real Core Audio on this Mac. Every Mac has at least one output.
@MainActor
@Suite("Core Audio integration")
struct CoreAudioIntegrationTests {
    @Test("reads the real default output")
    func readsRealOutput() throws {
        let device = try #require(try CoreAudioDeviceReader().defaultOutputDevice())

        #expect(!device.uid.isEmpty)
        #expect(!device.name.isEmpty)
        print("Default output: \(device.name), \(device.transport.displayName), "
            + "volume control: \(device.hasVolumeControl), method: \(VolumeStrategy.method(for: device).displayName)")
    }

    @Test("starts and stops listening for output changes")
    func listensAndStops() throws {
        let notifier = CoreAudioOutputChangeNotifier()
        try notifier.start {}
        notifier.stop()
    }
}
