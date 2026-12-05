import Foundation
import Testing
@testable import VolumeControlCore

/// A fresh, empty UserDefaults for one test, removed afterwards.
@MainActor
private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
    let name = "VolumeControlTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    try body(defaults)
}

@MainActor
@Suite("Auto-switching default")
struct AutoSwitchDefaultTests {
    @Test("is off until the person turns it on")
    func offByDefault() {
        #expect(DevicePrioritySettings.default.autoSwitchEnabled == false)
        #expect(DevicePriorityController(switcher: FakeOutputSwitcher()).settings.autoSwitchEnabled == false)
    }

    @Test("doesn't switch while off")
    func noSwitchWhileOff() {
        let switcher = FakeOutputSwitcher()
        let controller = DevicePriorityController(switcher: switcher)
        let tv = OutputDevice.fixture(id: 2, uid: "tv", name: "LG TV", transport: .hdmi, hasVolumeControl: false)
        let speakers = OutputDevice.fixture(id: 3, uid: "speakers", name: "Speakers", transport: .builtIn, hasVolumeControl: true)
        controller.noteDevices([speakers], currentUID: "speakers")

        controller.noteDevices([speakers, tv], currentUID: "speakers")

        #expect(switcher.switchedTo == nil)
    }

    @Test("1.3.0 turned it on without asking, so those settings load as off")
    func migratesUnchosenSettingsToOff() throws {
        let saved = #"{"priorityUIDs":["tv"],"knownDevices":{},"autoSwitchEnabled":true}"#
        let settings = try JSONDecoder().decode(DevicePrioritySettings.self, from: Data(saved.utf8))
        #expect(settings.autoSwitchEnabled == false)
        #expect(settings.priorityUIDs == ["tv"])
    }

    @Test("a choice made in the menu is kept across launches")
    func keepsExplicitChoice() {
        withDefaults { defaults in
            let first = DevicePriorityController(store: UserDefaultsDevicePriorityStore(defaults: defaults), switcher: FakeOutputSwitcher())
            first.setAutoSwitch(true)

            let second = DevicePriorityController(store: UserDefaultsDevicePriorityStore(defaults: defaults), switcher: FakeOutputSwitcher())

            #expect(second.settings.autoSwitchEnabled)
        }
    }
}

@MainActor
@Suite("Settings stores")
struct SettingsStoreTests {
    @Test("volume preferences are saved and read back")
    func preferencesRoundTrip() {
        withDefaults { defaults in
            UserDefaultsVolumePreferencesStore(defaults: defaults)
                .save(VolumePreferences(stepCount: 50, scrollToChangeVolume: false))

            let loaded = UserDefaultsVolumePreferencesStore(defaults: defaults).preferences()

            #expect(loaded == VolumePreferences(stepCount: 50, scrollToChangeVolume: false))
        }
    }

    @Test("a saved step size that isn't offered falls back to the macOS default")
    func rejectsUnknownStepCount() {
        withDefaults { defaults in
            defaults.set(Data(#"{"stepCount":9223372036854775807,"scrollToChangeVolume":true}"#.utf8), forKey: UserDefaultsVolumePreferencesStore.key)

            let loaded = UserDefaultsVolumePreferencesStore(defaults: defaults).preferences()

            #expect(loaded.stepCount == 16)
            #expect(VolumeCurve.step(from: 0.5, key: .up, fine: true, stepCount: loaded.stepCount) > 0.5)
        }
    }

    @Test("night mode is saved and read back")
    func nightModeRoundTrip() {
        withDefaults { defaults in
            let saved = VolumePreferences(stepCount: 20, scrollToChangeVolume: true, nightMode: true)
            UserDefaultsVolumePreferencesStore(defaults: defaults).save(saved)

            #expect(UserDefaultsVolumePreferencesStore(defaults: defaults).preferences() == saved)
        }
    }

    @Test("preferences saved before night mode existed load with it off")
    func nightModeMissingLoadsOff() {
        withDefaults { defaults in
            defaults.set(Data(#"{"stepCount":20,"scrollToChangeVolume":false}"#.utf8), forKey: UserDefaultsVolumePreferencesStore.key)

            let loaded = UserDefaultsVolumePreferencesStore(defaults: defaults).preferences()

            #expect(loaded == VolumePreferences(stepCount: 20, scrollToChangeVolume: false, nightMode: false))
        }
    }

    @Test("damaged preferences load as the defaults")
    func damagedPreferences() {
        withDefaults { defaults in
            defaults.set(Data("not json".utf8), forKey: UserDefaultsVolumePreferencesStore.key)
            #expect(UserDefaultsVolumePreferencesStore(defaults: defaults).preferences() == .default)
        }
    }

    @Test("per-app volumes and exclusions are saved and read back")
    func appVolumesRoundTrip() {
        withDefaults { defaults in
            let store = UserDefaultsAppVolumeStore(defaults: defaults)
            store.save([AppVolume(bundleID: "com.apple.Music", displayName: "Music", level: 0.4, isMuted: true)])
            store.setExcluded("us.zoom.xos", isExcluded: true)

            let loaded = UserDefaultsAppVolumeStore(defaults: defaults)

            #expect(loaded.apps() == [AppVolume(bundleID: "com.apple.Music", displayName: "Music", level: 0.4, isMuted: true)])
            #expect(loaded.excludedBundleIDs() == ["us.zoom.xos"])
            loaded.setExcluded("us.zoom.xos", isExcluded: false)
            #expect(UserDefaultsAppVolumeStore(defaults: defaults).excludedBundleIDs().isEmpty)
        }
    }

    @Test("a saved app level outside 0–100% is brought back into range")
    func clampsSavedAppLevel() throws {
        let saved = #"[{"bundleID":"a","displayName":"A","level":7,"isMuted":false,"isEnabled":true}]"#
        let apps = try JSONDecoder().decode([AppVolume].self, from: Data(saved.utf8))
        #expect(apps.first?.level == 1)
    }

    @Test("damaged per-app data loads as an empty mixer")
    func damagedAppVolumes() {
        withDefaults { defaults in
            defaults.set(Data("[".utf8), forKey: UserDefaultsAppVolumeStore.appsKey)
            defaults.set(Data("{".utf8), forKey: UserDefaultsAppVolumeStore.excludedKey)

            let store = UserDefaultsAppVolumeStore(defaults: defaults)

            #expect(store.apps().isEmpty)
            #expect(store.excludedBundleIDs().isEmpty)
        }
    }

    @Test("an app saved twice appears in the mixer once")
    func mixerDropsDuplicateApps() {
        let store = InMemoryAppVolumeStore()
        store.save([
            AppVolume(bundleID: "com.apple.Music", displayName: "Music", level: 0.3),
            AppVolume(bundleID: "com.apple.Music", displayName: "Music", level: 0.9),
        ])

        let mixer = PerAppMixer(engine: FakePerAppEngine(), store: store)

        #expect(mixer.apps.map(\.level) == [0.3])
    }

    @Test("device priority is saved and read back, and junk entries are cleaned out")
    func devicePriorityRoundTrip() {
        withDefaults { defaults in
            UserDefaultsDevicePriorityStore(defaults: defaults).save(DevicePrioritySettings(
                priorityUIDs: ["tv", "io.github.mk-manishkandel.VolumeControl.123"],
                knownDevices: [
                    "tv": KnownDevice(uid: "tv", name: "LG TV", transport: .hdmi),
                    "io.github.mk-manishkandel.VolumeControl.123": KnownDevice(uid: "io.github.mk-manishkandel.VolumeControl.123", name: "VolumeControl", transport: .aggregate),
                ]
            ))

            let loaded = UserDefaultsDevicePriorityStore(defaults: defaults).settings()

            #expect(loaded.priorityUIDs == ["tv"])
            #expect(Array(loaded.knownDevices.keys) == ["tv"])
        }
    }

    @Test("damaged device priority loads as the defaults")
    func damagedDevicePriority() {
        withDefaults { defaults in
            defaults.set(Data("nope".utf8), forKey: UserDefaultsDevicePriorityStore.key)
            #expect(UserDefaultsDevicePriorityStore(defaults: defaults).settings() == .default)
        }
    }
}
