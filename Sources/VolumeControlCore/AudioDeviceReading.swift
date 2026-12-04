import CoreAudio

/// A Core Audio call that failed.
public enum AudioDeviceError: Error, Sendable, Equatable {
    /// Reading devices or listening for changes failed.
    case coreAudio(status: Int32, while: String)
    /// Setting up or running software volume failed.
    case engine(status: Int32, while: String)

    /// A message suitable for showing in the menu.
    public var userMessage: String {
        switch self {
        case let .coreAudio(status, step):
            "Couldn't read the sound output (\(step), error \(status))."
        case let .engine(status, step):
            "Couldn't start software volume (\(step), error \(status))."
        }
    }
}

/// Lowers the sound on the Mac before it reaches one output device.
@MainActor
public protocol SoftwareVolumeEngine: AnyObject {
    /// Starts sending all system sound to the device with this Core Audio UID, scaled by the gain.
    func start(outputUID: String) throws(AudioDeviceError)
    /// Stops and lets sound go straight to the device again. Safe to call when not running.
    func stop()
    /// Sets the gain (0 to 1). Takes effect on the next audio buffer.
    func setGain(_ gain: Float)
    /// Processes the global tap must leave alone, because they have their own
    /// per-app tap. The next `start` excludes them; engines without per-app
    /// support ignore this.
    func setExcludedProcesses(_ processIDs: [AudioObjectID])
}

extension SoftwareVolumeEngine {
    public func setExcludedProcesses(_ processIDs: [AudioObjectID]) {}
}

/// Reads the current sound output. Real code talks to Core Audio; tests use a fake.
@MainActor
public protocol AudioDeviceReading {
    /// The device macOS is sending sound to, or nil if there is none.
    func defaultOutputDevice() throws(AudioDeviceError) -> OutputDevice?
    /// Every output device currently available. Used by auto-switching to
    /// see what it can fall back to; defaults to just the default output.
    func allOutputDevices() throws(AudioDeviceError) -> [OutputDevice]
}

extension AudioDeviceReading {
    public func allOutputDevices() throws(AudioDeviceError) -> [OutputDevice] {
        guard let device = try defaultOutputDevice() else { return [] }
        return [device]
    }
}

/// Tells the app when the sound output, or the list of devices, changes.
@MainActor
public protocol OutputChangeNotifying {
    func start(onChange: @escaping @MainActor () -> Void) throws(AudioDeviceError)
    func stop()
}
