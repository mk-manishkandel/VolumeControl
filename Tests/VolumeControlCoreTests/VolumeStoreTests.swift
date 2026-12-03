import Foundation
import Testing
@testable import VolumeControlCore

@MainActor
@Suite("InMemoryVolumeStore")
struct InMemoryVolumeStoreTests {
    @Test("returns nothing for a device it hasn't seen")
    func unknownDevice() {
        #expect(InMemoryVolumeStore().volume(forDeviceUID: "tv") == nil)
    }

    @Test("returns the saved volume for a device")
    func roundTrips() {
        let store = InMemoryVolumeStore()
        store.save(DeviceVolume(level: 0.4, isMuted: true), forDeviceUID: "tv")
        #expect(store.volume(forDeviceUID: "tv") == DeviceVolume(level: 0.4, isMuted: true))
    }
}

@MainActor
@Suite("UserDefaultsVolumeStore")
struct UserDefaultsVolumeStoreTests {
    /// A throwaway settings domain, removed after each test.
    private final class TestDefaults {
        let name = "VolumeControlTests.\(UUID().uuidString)"
        let defaults: UserDefaults

        init() {
            defaults = UserDefaults(suiteName: name)!
        }

        deinit {
            defaults.removePersistentDomain(forName: name)
        }
    }

    @Test("keeps volumes for each device")
    func roundTrips() {
        let test = TestDefaults()
        let store = UserDefaultsVolumeStore(defaults: test.defaults)

        store.save(DeviceVolume(level: 0.25, isMuted: false), forDeviceUID: "tv")
        store.save(DeviceVolume(level: 0.75, isMuted: true), forDeviceUID: "monitor")

        #expect(store.volume(forDeviceUID: "tv") == DeviceVolume(level: 0.25, isMuted: false))
        #expect(store.volume(forDeviceUID: "monitor") == DeviceVolume(level: 0.75, isMuted: true))
    }

    @Test("survives the app restarting")
    func persists() {
        let test = TestDefaults()
        UserDefaultsVolumeStore(defaults: test.defaults)
            .save(DeviceVolume(level: 0.5, isMuted: false), forDeviceUID: "tv")

        let reopened = UserDefaultsVolumeStore(defaults: test.defaults)

        #expect(reopened.volume(forDeviceUID: "tv") == DeviceVolume(level: 0.5, isMuted: false))
    }

    @Test("ignores damaged saved data")
    func ignoresCorruptData() {
        let test = TestDefaults()
        test.defaults.set(Data("not json".utf8), forKey: UserDefaultsVolumeStore.key)

        let store = UserDefaultsVolumeStore(defaults: test.defaults)

        #expect(store.volume(forDeviceUID: "tv") == nil)
    }

    @Test("keeps a saved level between 0 and 1")
    func clampsSavedLevel() {
        let test = TestDefaults()
        let json = #"{"tv":{"level":7,"isMuted":false}}"#
        test.defaults.set(Data(json.utf8), forKey: UserDefaultsVolumeStore.key)

        let store = UserDefaultsVolumeStore(defaults: test.defaults)

        #expect(store.volume(forDeviceUID: "tv")?.level == 1)
    }
}
