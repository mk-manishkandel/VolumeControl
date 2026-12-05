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

    @Test("lists the real audio processes, each with a process ID")
    func listsRealAudioProcesses() throws {
        let processes = try CoreAudioProcessListing().audioProcesses()

        // coreaudiod's clients always include at least this test process.
        #expect(!processes.isEmpty)
        #expect(processes.allSatisfy { $0.pid > 0 })
        print("Audio processes: \(processes.count), playing now: "
            + processes.filter(\.isPlaying).map { $0.bundleID ?? "pid \($0.pid)" }.joined(separator: ", "))
    }
}
