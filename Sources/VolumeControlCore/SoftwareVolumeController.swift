import Observation

/// Runs software volume for the current output when it needs it, and holds the volume level.
@MainActor
@Observable
public final class SoftwareVolumeController {
    public enum Status: Equatable, Sendable {
        /// The current output has its own volume control, or there is none.
        case notNeeded
        /// The output needs software volume, but it has been turned off.
        case off
        /// Software volume is running for the device with this name.
        case running(String)
        case failed(String)
    }

    public private(set) var status: Status = .notNeeded
    /// The current device's level: its saved level, or full volume for a device not seen before.
    public private(set) var level: Double = 1
    public private(set) var isEnabled = true
    /// Muted sound is silent, but the level is kept for when it is unmuted.
    public private(set) var isMuted = false

    /// Whether the app, rather than macOS, should act on the volume keys right now.
    public var handlesVolumeKeys: Bool {
        if case .running = status { return true }
        return false
    }

    private let engine: any SoftwareVolumeEngine
    private var outputState: OutputDeviceMonitor.State = .idle
    private var engineDevice: OutputDevice?

    private let store: any VolumeStore

    public init(engine: any SoftwareVolumeEngine, store: any VolumeStore = InMemoryVolumeStore()) {
        self.engine = engine
        self.store = store
    }

    /// Stops and starts the engine for the same device, keeping the level. Used after the
    /// Mac wakes, when Core Audio may have reset the tap or the output.
    public func restartEngine() {
        guard let device = engineDevice else { return }
        stopEngine()
        startEngine(for: device)
    }

    public func update(for state: OutputDeviceMonitor.State) {
        outputState = state
        apply()
    }

    /// Sets the level from the slider. Like macOS, moving the slider unmutes.
    public func setLevel(_ newLevel: Double) {
        level = VolumeCurve.clamp(newLevel)
        isMuted = false
        sendGain()
        saveVolume()
    }

    /// Acts on a volume key. Up and down unmute, as in macOS; mute toggles.
    public func press(_ key: VolumeKey, fine: Bool) {
        guard handlesVolumeKeys else { return }
        switch key {
        case .mute:
            isMuted.toggle()
        case .up, .down:
            level = VolumeCurve.step(from: level, key: key, fine: fine)
            isMuted = false
        }
        sendGain()
        saveVolume()
    }

    private func sendGain() {
        engine.setGain(isMuted ? 0 : VolumeCurve.gain(for: level))
    }

    /// Remembers the level for the device software volume is running on.
    private func saveVolume() {
        guard let device = engineDevice else { return }
        store.save(DeviceVolume(level: level, isMuted: isMuted), forDeviceUID: device.uid)
    }

    /// A device seen before gets its last volume; a new one starts at full volume,
    /// so sound doesn't change when software volume takes over.
    private func restoreVolume(for device: OutputDevice) {
        let saved = store.volume(forDeviceUID: device.uid)
        level = saved?.level ?? 1
        isMuted = saved?.isMuted ?? false
    }

    public func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        apply()
    }

    public func shutdown() {
        stopEngine()
    }

    private func apply() {
        guard case let .ready(device, .software) = outputState else {
            stopEngine()
            status = .notNeeded
            return
        }
        guard isEnabled else {
            stopEngine()
            status = .off
            return
        }
        if engineDevice == device { return }
        startEngine(for: device)
    }

    private func startEngine(for device: OutputDevice) {
        stopEngine()
        restoreVolume(for: device)
        sendGain()
        do throws(AudioDeviceError) {
            try engine.start(outputUID: device.uid)
            engineDevice = device
            status = .running(device.name)
        } catch {
            status = .failed(error.userMessage)
        }
    }

    private func stopEngine() {
        guard engineDevice != nil else { return }
        engine.stop()
        engineDevice = nil
    }
}
