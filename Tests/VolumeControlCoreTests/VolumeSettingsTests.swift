import Foundation
import Testing
@testable import VolumeControlCore

@Suite("VolumeCurve with a configured step size")
struct ConfiguredStepTests {
    @Test("a 5% step moves from full volume to 95%")
    func fivePercentStep() {
        #expect(VolumeCurve.step(from: 1, key: .down, fine: false, stepCount: 20) == 0.95)
    }

    @Test("a 1% step moves from full volume to 99%")
    func onePercentStep() {
        #expect(VolumeCurve.step(from: 1, key: .down, fine: false, stepCount: 100) == 0.99)
    }

    @Test("a fine press is a quarter of the configured step")
    func fineIsQuarterStep() {
        #expect(VolumeCurve.step(from: 1, key: .down, fine: true, stepCount: 20) == 0.9875)
    }

    @Test("the default step is still the macOS 16 steps")
    func defaultStepUnchanged() {
        #expect(VolumeCurve.step(from: 1, key: .down, fine: false) == 0.9375)
    }
}

@Suite("VolumePreferences")
struct VolumePreferencesTests {
    @Test("defaults to the macOS step size with scrolling on")
    func defaults() {
        #expect(VolumePreferences.default.stepCount == 16)
        #expect(VolumePreferences.default.scrollToChangeVolume)
    }

    @Test("rejects a step size that isn't offered")
    func rejectsUnknownStepCount() {
        #expect(VolumePreferences(stepCount: 7, scrollToChangeVolume: true).stepCount == 16)
    }

    @Test("labels the macOS default")
    func labelsDefault() {
        #expect(VolumePreferences.label(forStepCount: 16).contains("macOS default"))
        #expect(VolumePreferences.label(forStepCount: 20) == "5%")
    }
}

@MainActor
@Suite("Maximum cap and scrolling")
struct MaximumCapTests {
    let tv = OutputDevice.fixture(id: 7, uid: "lg-tv", name: "LG TV", transport: .hdmi, hasVolumeControl: false)

    @Test("the slider cannot set a level above the cap")
    func sliderCapped() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        controller.update(for: .ready(tv, .software))
        controller.setMaximumLevel(0.8)

        controller.setLevel(1)

        #expect(controller.level == 0.8)
    }

    @Test("the volume keys cannot go above the cap")
    func keysCapped() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        controller.update(for: .ready(tv, .software))
        controller.setMaximumLevel(0.8)
        controller.setLevel(0.8)

        let changed = controller.press(.up, fine: false)

        #expect(changed == false)
        #expect(controller.level == 0.8)
    }

    @Test("lowering the cap lowers the level with it")
    func loweringCapLowersLevel() {
        let engine = FakeVolumeEngine()
        let controller = SoftwareVolumeController(engine: engine)
        controller.update(for: .ready(tv, .software))
        controller.setLevel(1)

        controller.setMaximumLevel(0.5)

        #expect(controller.level == 0.5)
        #expect(engine.gain == VolumeCurve.gain(for: 0.5))
    }

    @Test("the cap is remembered per device")
    func capRemembered() {
        let store = InMemoryVolumeStore()
        let first = SoftwareVolumeController(engine: FakeVolumeEngine(), store: store)
        first.update(for: .ready(tv, .software))
        first.setMaximumLevel(0.8)

        let second = SoftwareVolumeController(engine: FakeVolumeEngine(), store: store)
        second.update(for: .ready(tv, .software))

        #expect(second.maxLevel == 0.8)
        #expect(second.level == 0.8)
    }

    @Test("a volume saved before caps existed loads as uncapped")
    func oldVolumeLoadsUncapped() {
        let store = InMemoryVolumeStore()
        // Saved by an older version, with no maxLevel in it.
        store.save(DeviceVolume(level: 0.9, isMuted: false), forDeviceUID: "lg-tv")
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine(), store: store)

        controller.update(for: .ready(tv, .software))

        #expect(controller.maxLevel == 1)
        #expect(controller.level == 0.9)
    }

    @Test("scrolling up raises the volume by the configured step")
    func scrollUp() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        controller.update(for: .ready(tv, .software))
        controller.setLevel(0.5)

        let changed = controller.scroll(by: 10)

        #expect(changed)
        #expect(controller.level == 0.5625)
    }

    @Test("small scroll movements accumulate into a step")
    func scrollAccumulates() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        controller.update(for: .ready(tv, .software))
        controller.setLevel(0.5)

        #expect(controller.scroll(by: 4) == false)
        #expect(controller.scroll(by: 4) == false)
        #expect(controller.scroll(by: 4))
        #expect(controller.level == 0.5625)
    }

    @Test("scrolling does nothing when it is turned off")
    func scrollOff() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        controller.update(for: .ready(tv, .software))
        controller.setScrollToChangeVolume(false)

        #expect(controller.scroll(by: 100) == false)
        #expect(controller.level == 1)
    }

    @Test("scrolling over the slider works even with scroll-over-icon off")
    func sliderScrollIgnoresIconSetting() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        controller.update(for: .ready(tv, .software))
        controller.setScrollToChangeVolume(false)
        controller.setLevel(0.5)

        #expect(controller.scrollSlider(by: -10))
        #expect(controller.level == 0.4375)
    }

    @Test("the configured step size is used by the keys")
    func configuredStepUsed() {
        let controller = SoftwareVolumeController(engine: FakeVolumeEngine())
        controller.update(for: .ready(tv, .software))
        controller.setStepCount(20)
        controller.setLevel(1)

        controller.press(.down, fine: false)

        #expect(controller.level == 0.95)
    }
}
