import CoreAudio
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
    /// Never above the device's maximum cap (see `maxLevel`).
    public private(set) var level: Double = 1
    public private(set) var isEnabled = true
    /// Muted sound is silent, but the level is kept for when it is unmuted.
    public private(set) var isMuted = false
    /// The current device's maximum cap, as a level from 0 to 1. 1 means no cap.
    public private(set) var maxLevel: Double = 1
    /// Global preferences: key-press step size, scroll-over-icon and night mode.
    public private(set) var preferences: VolumePreferences
    /// Scroll movement over the menu bar icon or the slider, not yet a step.
    private var scrollStepper = ScrollStepper()

    /// Whether the app, rather than macOS, should act on the volume keys right now.
    public var handlesVolumeKeys: Bool {
        if case .running = status { return true }
        return false
    }

    private let engine: any SoftwareVolumeEngine
    private var outputState: OutputDeviceMonitor.State = .idle
    private var engineDevice: OutputDevice?

    private let store: any VolumeStore

    /// Called with `outputGain` whenever it may have changed. Per-app taps are
    /// left out of the master tap, so the mixer applies this gain itself.
    public var onOutputGainChange: ((Float) -> Void)?

    /// The master gain mixed apps must follow: the level on the volume curve,
    /// 0 when muted, and 1 while software volume isn't running (sound then
    /// goes to the device unchanged).
    public var outputGain: Float {
        guard case .running = status else { return 1 }
        return isMuted ? 0 : VolumeCurve.gain(for: level)
    }
    private let preferencesStore: any VolumePreferencesStore
    /// Shared with the audio engines, which read night mode on every buffer.
    private let effects: AudioEffects

    public init(
        engine: any SoftwareVolumeEngine,
        store: any VolumeStore = InMemoryVolumeStore(),
        preferencesStore: any VolumePreferencesStore = InMemoryVolumePreferencesStore(),
        effects: AudioEffects = AudioEffects()
    ) {
        self.engine = engine
        self.store = store
        self.preferencesStore = preferencesStore
        self.effects = effects
        self.preferences = preferencesStore.preferences()
        effects.setNightMode(preferences.nightMode)
    }

    /// Changes the key-press step size and saves it. The fine (Shift+Option)
    /// step follows automatically: a quarter of the configured step.
    public func setStepCount(_ stepCount: Int) {
        savePreferences(VolumePreferences(
            stepCount: stepCount, scrollToChangeVolume: preferences.scrollToChangeVolume, nightMode: preferences.nightMode
        ))
    }

    /// Turns scroll-over-icon on or off and saves it.
    public func setScrollToChangeVolume(_ enabled: Bool) {
        savePreferences(VolumePreferences(
            stepCount: preferences.stepCount, scrollToChangeVolume: enabled, nightMode: preferences.nightMode
        ))
    }

    /// Turns night mode on or off for all sound this app controls, and saves it.
    /// Takes effect on the next audio buffer, without restarting the engine.
    public func setNightMode(_ isOn: Bool) {
        effects.setNightMode(isOn)
        savePreferences(VolumePreferences(
            stepCount: preferences.stepCount, scrollToChangeVolume: preferences.scrollToChangeVolume, nightMode: isOn
        ))
    }

    private func savePreferences(_ newPreferences: VolumePreferences) {
        preferences = newPreferences
        preferencesStore.save(newPreferences)
    }

    /// Sets the current device's maximum cap (0 to 1), lowers the level to it
    /// when the level is above it, and saves both. 1 removes the cap.
    public func setMaximumLevel(_ cap: Double) {
        maxLevel = VolumeCurve.clamp(cap)
        level = min(level, maxLevel)
        sendGain()
        saveVolume()
    }

    /// Scrolls the volume over the menu bar icon: one configured step per
    /// `ScrollStepper.pointsPerStep` of movement. Positive movement (scrolling
    /// up) raises the volume, as with the volume keys. Returns true when the
    /// level actually changed. Ignored while software volume is not running
    /// or scroll-over-icon is off.
    public func scroll(by deltaY: Double) -> Bool {
        guard preferences.scrollToChangeVolume else { return false }
        return scrollSlider(by: deltaY)
    }

    /// Scrolls the volume with the pointer over the menu's volume slider.
    /// Works whether or not scroll-over-icon is on: scrolling a slider
    /// you're pointing at is expected to move it.
    public func scrollSlider(by deltaY: Double) -> Bool {
        guard handlesVolumeKeys else { return false }
        let steps = scrollStepper.add(deltaY)
        guard steps != 0 else { return false }
        var changed = false
        for _ in 0..<abs(steps) {
            changed = press(steps > 0 ? .up : .down, fine: false) || changed
        }
        return changed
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
    /// The level is never set above the device's maximum cap.
    public func setLevel(_ newLevel: Double) {
        level = min(VolumeCurve.clamp(newLevel), maxLevel)
        isMuted = false
        sendGain()
        saveVolume()
    }

    /// Acts on a volume key. Up and down unmute, as in macOS; mute toggles.
    /// Steps use the configured step size, and the level never goes above the
    /// device's maximum cap. Returns true when anything actually changed.
    @discardableResult
    public func press(_ key: VolumeKey, fine: Bool) -> Bool {
        guard handlesVolumeKeys else { return false }
        let oldLevel = level
        let oldMuted = isMuted
        switch key {
        case .mute:
            isMuted.toggle()
        case .up, .down:
            level = min(VolumeCurve.step(from: level, key: key, fine: fine, stepCount: preferences.stepCount), maxLevel)
            isMuted = false
        }
        sendGain()
        saveVolume()
        return level != oldLevel || isMuted != oldMuted
    }

    private func sendGain() {
        engine.setGain(isMuted ? 0 : VolumeCurve.gain(for: level))
        onOutputGainChange?(outputGain)
    }

    /// Remembers the level, mute and maximum cap for the device software volume is running on.
    private func saveVolume() {
        guard let device = engineDevice else { return }
        store.save(DeviceVolume(level: level, isMuted: isMuted, maxLevel: maxLevel), forDeviceUID: device.uid)
    }

    /// A device seen before gets its last volume and cap; a new one starts at
    /// full volume with no cap, so sound doesn't change when software volume
    /// takes over. A saved level above the saved cap is lowered to the cap.
    private func restoreVolume(for device: OutputDevice) {
        let saved = store.volume(forDeviceUID: device.uid)
        maxLevel = saved?.maxLevel ?? 1
        level = min(saved?.level ?? 1, maxLevel)
        isMuted = saved?.isMuted ?? false
    }

    public func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        apply()
    }

    /// Tells the engine which processes have their own per-app tap, so the
    /// global tap leaves them alone. Restarts the engine when it is running,
    /// so the new exclusion takes effect.
    public func setExcludedProcesses(_ processIDs: [AudioObjectID]) {
        engine.setExcludedProcesses(processIDs)
        restartEngine()
    }

    public func shutdown() {
        stopEngine()
    }

    private func apply() {
        defer { onOutputGainChange?(outputGain) }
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
