import Observation

/// Keeps track of the current sound output and the volume method for it.
@MainActor
@Observable
public final class OutputDeviceMonitor {
    public enum State: Equatable, Sendable {
        case idle
        case noOutput
        case ready(OutputDevice, VolumeMethod)
        case failed(String)
    }

    public private(set) var state: State = .idle {
        didSet { onStateChange?(state) }
    }

    /// Called after every new state, for example to start or stop software volume.
    public var onStateChange: (@MainActor (State) -> Void)?

    private let reader: any AudioDeviceReading
    private let notifier: any OutputChangeNotifying

    public init(reader: any AudioDeviceReading, notifier: any OutputChangeNotifying) {
        self.reader = reader
        self.notifier = notifier
    }

    public func start() {
        do throws(AudioDeviceError) {
            try notifier.start { [weak self] in self?.refresh() }
        } catch {
            state = .failed(error.userMessage)
            return
        }
        refresh()
    }

    public func stop() {
        notifier.stop()
    }

    public func refresh() {
        state = Self.readState(using: reader)
    }

    private static func readState(using reader: any AudioDeviceReading) -> State {
        do throws(AudioDeviceError) {
            guard let device = try reader.defaultOutputDevice() else { return .noOutput }
            return .ready(device, VolumeStrategy.method(for: device))
        } catch {
            return .failed(error.userMessage)
        }
    }
}
