import Testing
@testable import VolumeControlCore

@MainActor
@Suite("SoftwareVolumeController")
struct SoftwareVolumeControllerTests {
    let tv = OutputDevice.fixture(id: 7, uid: "lg-tv", name: "LG TV", transport: .hdmi, hasVolumeControl: false)
    let speakers = OutputDevice.fixture(id: 3, uid: "speakers", name: "MacBook Pro Speakers")

    @Test("starts software volume for a device without volume control")
    func startsForTV() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)

        controller.update(for: .ready(tv, .software))

        #expect(engine.runningUID == "lg-tv")
        #expect(controller.status == .running("LG TV"))
    }

    @Test("night mode switches the shared audio effect and is saved")
    func nightModeSwitchesEffectAndSaves() {
        let effects = AudioEffects()
        let store = InMemoryVolumePreferencesStore()
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine(), preferencesStore: store, effects: effects)

        controller.setNightMode(true)

        #expect(effects.nightMode)
        #expect(controller.preferences.nightMode)
        #expect(store.preferences().nightMode)
        controller.setNightMode(false)
        #expect(effects.nightMode == false)
    }

    @Test("a saved night mode is applied at launch")
    func nightModeRestoredAtLaunch() {
        let effects = AudioEffects()
        let store = InMemoryVolumePreferencesStore()
        store.save(VolumePreferences(stepCount: 16, scrollToChangeVolume: true, nightMode: true))

        _ = SoftwareVolumeController(engine: FakeVolumeEngine(), preferencesStore: store, effects: effects)

        #expect(effects.nightMode)
    }

    @Test("changing the step size or scrolling keeps night mode")
    func otherPreferencesKeepNightMode() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        controller.setNightMode(true)

        controller.setStepCount(50)
        controller.setScrollToChangeVolume(false)

        #expect(controller.preferences.nightMode)
    }

    @Test("reports the master gain, including mute and cap, for mixed apps to follow")
    func reportsOutputGain() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        var reported: [Float] = []
        controller.onOutputGainChange = { reported.append($0) }
        controller.update(for: .ready(tv, .software))

        controller.setLevel(0.5)
        #expect(controller.outputGain == 0.125)
        controller.press(.mute, fine: false)
        #expect(controller.outputGain == 0)
        controller.press(.mute, fine: false)
        controller.setMaximumLevel(0.4)
        #expect(controller.outputGain == Float(0.4 * 0.4 * 0.4))

        #expect(reported.last == controller.outputGain)
        #expect(reported.contains(0))
    }

    @Test("reports full gain while software volume isn't running")
    func outputGainWhenNotRunning() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        var reported: [Float] = []
        controller.onOutputGainChange = { reported.append($0) }
        controller.update(for: .ready(tv, .software))
        controller.setLevel(0.5)

        controller.setEnabled(false)

        #expect(controller.outputGain == 1)
        #expect(reported.last == 1)
    }

    @Test("stays out of the way for devices macOS controls")
    func idleForSpeakers() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)

        controller.update(for: .ready(speakers, .system))

        #expect(engine.runningUID == nil)
        #expect(controller.status == .notNeeded)
    }

    @Test("stops when the output switches to a device macOS controls")
    func stopsOnSwitch() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        controller.update(for: .ready(speakers, .system))

        #expect(engine.runningUID == nil)
        #expect(controller.status == .notNeeded)
    }

    @Test("does not restart for the same device")
    func noRestartForSameDevice() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        controller.update(for: .ready(tv, .software))

        #expect(engine.startCount == 1)
    }

    @Test("restarts when the device reconnects with a new id")
    func restartsOnReconnect() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        let reconnected = OutputDevice.fixture(id: 9, uid: "lg-tv", name: "LG TV", transport: .hdmi, hasVolumeControl: false)
        controller.update(for: .ready(reconnected, .software))

        #expect(engine.startCount == 2)
        #expect(engine.runningUID == "lg-tv")
    }

    @Test("stops when there is no output")
    func stopsWithoutOutput() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        controller.update(for: .noOutput)

        #expect(engine.runningUID == nil)
    }

    @Test("starts at full volume so nothing changes when it takes over")
    func startsAtFullVolume() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)

        controller.update(for: .ready(tv, .software))

        #expect(controller.level == 1)
        #expect(engine.gain == 1)
    }

    @Test("sends the curved gain to the engine when the level changes")
    func setsGain() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        controller.setLevel(0.5)

        #expect(controller.level == 0.5)
        #expect(engine.gain == 0.125)
    }

    @Test("keeps the level between 0 and 1")
    func clampsLevel() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        controller.setLevel(3)
        #expect(controller.level == 1)
    }

    @Test("turning it off stops the engine and restores normal sound")
    func disable() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        controller.setEnabled(false)

        #expect(engine.runningUID == nil)
        #expect(controller.status == .off)
    }

    @Test("turning it back on starts the engine again")
    func reEnable() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))
        controller.setEnabled(false)

        controller.setEnabled(true)

        #expect(engine.runningUID == "lg-tv")
    }

    @Test("reports a readable error when the engine fails to start")
    func reportsFailure() {
        let engine = FakeVolumeEngine()
        engine.startError = .engine(status: -1, while: "creating the audio tap")
        let controller = SoftwareVolumeController(engine: engine)

        controller.update(for: .ready(tv, .software))

        #expect(controller.status == .failed("Couldn't start software volume (creating the audio tap, error -1)."))
    }

    @Test("tries again after a failure when the output changes")
    func retriesAfterFailure() {
        let engine = FakeVolumeEngine()
        engine.startError = .engine(status: -1, while: "creating the audio tap")
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        engine.startError = nil
        controller.update(for: .ready(tv, .software))

        #expect(controller.status == .running("LG TV"))
    }

    @Test("handles the volume keys only while software volume is running")
    func handlesKeysOnlyWhenRunning() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        #expect(controller.handlesVolumeKeys == false)

        controller.update(for: .ready(tv, .software))
        #expect(controller.handlesVolumeKeys == true)

        controller.setEnabled(false)
        #expect(controller.handlesVolumeKeys == false)
    }

    @Test("volume down lowers the level by one step")
    func volumeDown() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        controller.press(.down, fine: false)

        #expect(controller.level == 0.9375)
        #expect(engine.gain == VolumeCurve.gain(for: 0.9375))
    }

    @Test("mute silences the sound but keeps the level")
    func mute() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))
        controller.setLevel(0.5)

        controller.press(.mute, fine: false)

        #expect(controller.isMuted)
        #expect(controller.level == 0.5)
        #expect(engine.gain == 0)
    }

    @Test("pressing mute again brings the sound back")
    func unmute() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))
        controller.setLevel(0.5)
        controller.press(.mute, fine: false)

        controller.press(.mute, fine: false)

        #expect(controller.isMuted == false)
        #expect(engine.gain == 0.125)
    }

    @Test("volume up while muted unmutes, as in macOS")
    func upUnmutes() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))
        controller.setLevel(0.5)
        controller.press(.mute, fine: false)

        controller.press(.up, fine: false)

        #expect(controller.isMuted == false)
        #expect(controller.level == 0.5625)
    }

    @Test("moving the slider unmutes")
    func sliderUnmutes() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))
        controller.press(.mute, fine: false)

        controller.setLevel(0.5)

        #expect(controller.isMuted == false)
        #expect(engine.gain == 0.125)
    }

    @Test("ignores key presses while not running")
    func ignoresKeysWhenNotRunning() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)

        controller.press(.down, fine: false)

        #expect(controller.level == 1)
    }

    @Test("restores the saved volume when the device comes back")
    func restoresSavedVolume() {
        let engine = FakeVolumeEngine()
        let store = InMemoryVolumeStore()
        store.save(DeviceVolume(level: 0.5, isMuted: false), forDeviceUID: "lg-tv")
        let controller = SoftwareVolumeController(engine: engine, store: store)

        controller.update(for: .ready(tv, .software))

        #expect(controller.level == 0.5)
        #expect(engine.gain == 0.125)
    }

    @Test("restores a saved mute")
    func restoresMute() {
        let engine = FakeVolumeEngine()
        let store = InMemoryVolumeStore()
        store.save(DeviceVolume(level: 0.5, isMuted: true), forDeviceUID: "lg-tv")
        let controller = SoftwareVolumeController(engine: engine, store: store)

        controller.update(for: .ready(tv, .software))

        #expect(controller.isMuted)
        #expect(engine.gain == 0)
    }

    @Test("saves the level from the slider for the current device")
    func savesSliderLevel() {
        let store = InMemoryVolumeStore()
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine(), store: store)
        controller.update(for: .ready(tv, .software))

        controller.setLevel(0.25)

        #expect(store.volume(forDeviceUID: "lg-tv") == DeviceVolume(level: 0.25, isMuted: false))
    }

    @Test("saves key presses, including mute")
    func savesKeyPresses() {
        let store = InMemoryVolumeStore()
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine(), store: store)
        controller.update(for: .ready(tv, .software))

        controller.press(.down, fine: false)
        controller.press(.mute, fine: false)

        #expect(store.volume(forDeviceUID: "lg-tv") == DeviceVolume(level: 0.9375, isMuted: true))
    }

    @Test("starts a device it hasn't seen at full volume, not another device's level")
    func newDeviceStartsAtFull() {
        let store = InMemoryVolumeStore()
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine(), store: store)
        controller.update(for: .ready(tv, .software))
        controller.setLevel(0.25)

        let monitor = OutputDevice.fixture(id: 11, uid: "monitor", name: "Monitor", transport: .displayPort, hasVolumeControl: false)
        controller.update(for: .ready(monitor, .software))

        #expect(controller.level == 1)
        #expect(controller.isMuted == false)
    }

    @Test("doesn't save anything when the slider moves with no device running")
    func noSaveWithoutDevice() {
        let store = InMemoryVolumeStore()
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine(), store: store)

        controller.setLevel(0.25)

        #expect(store.volume(forDeviceUID: "lg-tv") == nil)
    }

    @Test("restarts the engine after the Mac wakes")
    func restartsAfterWake() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        controller.restartEngine()

        #expect(engine.startCount == 2)
        #expect(engine.runningUID == "lg-tv")
        #expect(controller.status == .running("LG TV"))
    }

    @Test("keeps the level when restarting")
    func restartKeepsLevel() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))
        controller.setLevel(0.5)

        controller.restartEngine()

        #expect(controller.level == 0.5)
        #expect(engine.gain == 0.125)
    }

    @Test("does nothing on wake when software volume isn't running")
    func noRestartWhenIdle() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(speakers, .system))

        controller.restartEngine()

        #expect(engine.startCount == 0)
    }

    @Test("stops the engine on shutdown")
    func shutdown() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))

        controller.shutdown()

        #expect(engine.runningUID == nil)
    }
}

@MainActor
final class FakeVolumeEngine: SoftwareVolumeEngine {
    var startError: AudioDeviceError?
    private(set) var runningUID: String?
    private(set) var startCount = 0
    private(set) var gain: Float = 1

    func start(outputUID: String) throws(AudioDeviceError) {
        if let startError { throw startError }
        startCount += 1
        runningUID = outputUID
    }

    func stop() {
        runningUID = nil
    }

    func setGain(_ gain: Float) {
        self.gain = gain
    }
}
