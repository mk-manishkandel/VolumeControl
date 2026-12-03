import Testing
@testable import VolumeControlCore

@MainActor
@Suite("OutputDeviceMonitor")
struct OutputDeviceMonitorTests {
    @Test("reads the current output when started")
    func readsOnStart() {
        let tv = OutputDevice.fixture(name: "LG TV", transport: .hdmi, hasVolumeControl: false)
        let reader = FakeDeviceReader(result: .success(tv))
        let monitor = OutputDeviceMonitor(reader: reader, notifier: FakeChangeNotifier())

        monitor.start()

        #expect(monitor.state == .ready(tv, .software))
    }

    @Test("is idle before it is started")
    func idleBeforeStart() {
        let monitor = OutputDeviceMonitor(
            reader: FakeDeviceReader(result: .success(.fixture())),
            notifier: FakeChangeNotifier()
        )
        #expect(monitor.state == .idle)
    }

    @Test("updates when macOS reports a new output")
    func updatesOnChange() {
        let speakers = OutputDevice.fixture(name: "MacBook Pro Speakers")
        let tv = OutputDevice.fixture(id: 7, name: "LG TV", transport: .hdmi, hasVolumeControl: false)
        let reader = FakeDeviceReader(result: .success(speakers))
        let notifier = FakeChangeNotifier()
        let monitor = OutputDeviceMonitor(reader: reader, notifier: notifier)
        monitor.start()

        reader.result = .success(tv)
        notifier.fire()

        #expect(monitor.state == .ready(tv, .software))
    }

    @Test("reports no output when there is none")
    func noOutput() {
        let monitor = OutputDeviceMonitor(
            reader: FakeDeviceReader(result: .success(nil)),
            notifier: FakeChangeNotifier()
        )
        monitor.start()
        #expect(monitor.state == .noOutput)
    }

    @Test("reports a readable error when Core Audio fails")
    func reportsError() {
        let failure = AudioDeviceError.coreAudio(status: -50, while: "reading the default output")
        let monitor = OutputDeviceMonitor(
            reader: FakeDeviceReader(result: .failure(failure)),
            notifier: FakeChangeNotifier()
        )
        monitor.start()
        #expect(monitor.state == .failed("Couldn't read the sound output (reading the default output, error -50)."))
    }

    @Test("reports a failure to listen for changes")
    func reportsListenFailure() {
        let notifier = FakeChangeNotifier()
        notifier.startError = AudioDeviceError.coreAudio(status: -1, while: "listening for output changes")
        let monitor = OutputDeviceMonitor(
            reader: FakeDeviceReader(result: .success(.fixture())),
            notifier: notifier
        )
        monitor.start()
        #expect(monitor.state == .failed("Couldn't read the sound output (listening for output changes, error -1)."))
    }

    @Test("tells its listener about every new state")
    func notifiesListener() {
        let tv = OutputDevice.fixture(name: "LG TV", transport: .hdmi, hasVolumeControl: false)
        let notifier = FakeChangeNotifier()
        let reader = FakeDeviceReader(result: .success(.fixture()))
        let monitor = OutputDeviceMonitor(reader: reader, notifier: notifier)
        var received: [OutputDeviceMonitor.State] = []
        monitor.onStateChange = { received.append($0) }

        monitor.start()
        reader.result = .success(tv)
        notifier.fire()

        #expect(received == [.ready(.fixture(), .system), .ready(tv, .software)])
    }

    @Test("stops listening when stopped")
    func stopsListening() {
        let notifier = FakeChangeNotifier()
        let monitor = OutputDeviceMonitor(
            reader: FakeDeviceReader(result: .success(.fixture())),
            notifier: notifier
        )
        monitor.start()
        monitor.stop()
        #expect(notifier.isListening == false)
    }
}

@MainActor
final class FakeDeviceReader: AudioDeviceReading {
    var result: Result<OutputDevice?, AudioDeviceError>

    init(result: Result<OutputDevice?, AudioDeviceError>) {
        self.result = result
    }

    func defaultOutputDevice() throws(AudioDeviceError) -> OutputDevice? {
        try result.get()
    }
}

@MainActor
final class FakeChangeNotifier: OutputChangeNotifying {
    var startError: AudioDeviceError?
    private(set) var isListening = false
    private var handler: (@MainActor () -> Void)?

    func start(onChange: @escaping @MainActor () -> Void) throws(AudioDeviceError) {
        if let startError { throw startError }
        handler = onChange
        isListening = true
    }

    func stop() {
        handler = nil
        isListening = false
    }

    func fire() {
        handler?()
    }
}
