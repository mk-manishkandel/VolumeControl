import Foundation
import Testing
@testable import VolumeControlCore

@MainActor
@Suite("DevicePriorityController")
struct DevicePriorityTests {
    let headphones = OutputDevice.fixture(id: 1, uid: "headphones", name: "AirPods", transport: .bluetooth, hasVolumeControl: true)
    let tv = OutputDevice.fixture(id: 2, uid: "lg-tv", name: "LG TV", transport: .hdmi, hasVolumeControl: false)
    let speakers = OutputDevice.fixture(id: 3, uid: "speakers", name: "MacBook Pro Speakers", transport: .builtIn, hasVolumeControl: true)

    private func makeController() -> (DevicePriorityController, FakeOutputSwitcher) {
        let switcher = FakeOutputSwitcher()
        let controller = DevicePriorityController(switcher: switcher)
        // Auto-switching is off until the person turns it on.
        controller.setAutoSwitch(true)
        return (controller, switcher)
    }

    @Test("does not switch on the first note, when the current output is already set")
    func noSwitchOnFirstNote() {
        let (controller, switcher) = makeController()

        let switched = controller.noteDevices([headphones, tv, speakers], currentUID: "lg-tv")

        #expect(switched == nil)
        #expect(switcher.switchedTo == nil)
    }

    @Test("falls back to the TV when the headphones disappear")
    func fallsBackWhenHeadphonesUnplug() {
        let (controller, switcher) = makeController()
        _ = controller.noteDevices([headphones, tv, speakers], currentUID: "headphones")

        let switched = controller.noteDevices([tv, speakers], currentUID: "headphones")

        #expect(switched?.uid == "lg-tv")
        #expect(switcher.switchedTo == "lg-tv")
    }

    @Test("falls back to the speakers only when nothing better is left")
    func fallsBackToSpeakersLast() {
        let (controller, switcher) = makeController()
        _ = controller.noteDevices([headphones, tv, speakers], currentUID: "headphones")

        let switched = controller.noteDevices([speakers], currentUID: "headphones")

        #expect(switched?.uid == "speakers")
        #expect(switcher.switchedTo == "speakers")
    }

    @Test("switches to headphones when they are connected")
    func switchesToNewHeadphones() {
        let (controller, switcher) = makeController()
        _ = controller.noteDevices([tv, speakers], currentUID: "lg-tv")

        let switched = controller.noteDevices([headphones, tv, speakers], currentUID: "lg-tv")

        #expect(switched?.uid == "headphones")
        #expect(switcher.switchedTo == "headphones")
    }

    @Test("does not switch to a lower-priority device that appears")
    func noSwitchToLowerPriority() {
        let (controller, switcher) = makeController()
        _ = controller.noteDevices([headphones, speakers], currentUID: "headphones")

        let switched = controller.noteDevices([headphones, tv, speakers], currentUID: "headphones")

        #expect(switched == nil)
        #expect(switcher.switchedTo == nil)
    }

    @Test("leaves a manual output change alone")
    func leavesManualChangeAlone() {
        let (controller, switcher) = makeController()
        _ = controller.noteDevices([headphones, tv, speakers], currentUID: "headphones")

        // The person switched to the TV in Control Centre; no device
        // appeared or disappeared.
        let switched = controller.noteDevices([headphones, tv, speakers], currentUID: "lg-tv")

        #expect(switched == nil)
        #expect(switcher.switchedTo == nil)
    }

    @Test("does nothing when auto-switching is off")
    func offDoesNothing() {
        let (controller, switcher) = makeController()
        controller.setAutoSwitch(false)
        _ = controller.noteDevices([headphones, tv, speakers], currentUID: "headphones")

        let switched = controller.noteDevices([tv, speakers], currentUID: "headphones")

        #expect(switched == nil)
        #expect(switcher.switchedTo == nil)
    }

    @Test("an explicit priority order beats the connection type")
    func explicitOrderWins() {
        let (controller, switcher) = makeController()
        _ = controller.noteDevices([headphones, tv, speakers], currentUID: "headphones")
        controller.moveUp(uid: "lg-tv")
        controller.moveUp(uid: "lg-tv")

        let switched = controller.noteDevices([tv, speakers], currentUID: "headphones")

        // The TV is now above the headphones in the explicit list, but the
        // headphones are gone, so the TV is still the fallback either way.
        // The order shows in the display list instead.
        #expect(switched?.uid == "lg-tv")
        #expect(controller.displayOrder(available: [headphones, tv, speakers]).first?.uid == "lg-tv")
        #expect(switcher.switchedTo == "lg-tv")
    }

    @Test("remembers devices it has seen, even when disconnected")
    func remembersSeenDevices() {
        let (controller, _) = makeController()
        _ = controller.noteDevices([headphones, tv], currentUID: "headphones")

        let order = controller.displayOrder(available: [tv])

        #expect(order.map(\.uid) == ["lg-tv", "headphones"])
    }

    private func makeController(knownDevices: [String: KnownDevice]) -> DevicePriorityController {
        let store = InMemoryDevicePriorityStore()
        store.save(DevicePrioritySettings(knownDevices: knownDevices))
        return DevicePriorityController(store: store, switcher: FakeOutputSwitcher())
    }

    @Test("removes a device not connected for more than 7 days")
    func removesDeviceGoneForMoreThanSevenDays() {
        let eightDaysAgo = Date().addingTimeInterval(-8 * 24 * 60 * 60)
        let controller = makeController(knownDevices: [
            "headphones": KnownDevice(uid: "headphones", name: "AirPods", transport: .bluetooth, lastSeen: eightDaysAgo),
            "lg-tv": KnownDevice(uid: "lg-tv", name: "LG TV", transport: .hdmi, lastSeen: Date()),
        ])

        let order = controller.displayOrder(available: [tv])

        #expect(order.map(\.uid) == ["lg-tv"])
    }

    @Test("purges a device not connected for more than 7 days from storage")
    func purgesStaleDeviceFromStorage() {
        let eightDaysAgo = Date().addingTimeInterval(-8 * 24 * 60 * 60)
        let controller = makeController(knownDevices: [
            "headphones": KnownDevice(uid: "headphones", name: "AirPods", transport: .bluetooth, lastSeen: eightDaysAgo),
            "lg-tv": KnownDevice(uid: "lg-tv", name: "LG TV", transport: .hdmi, lastSeen: Date()),
        ])
        _ = controller.noteDevices([tv], currentUID: "lg-tv")

        #expect(controller.settings.knownDevices["headphones"] == nil)
        #expect(controller.displayOrder(available: [tv]).map(\.uid) == ["lg-tv"])
    }

    @Test("keeps a device disconnected for less than 7 days")
    func keepsRecentlyDisconnectedDevice() {
        let sixDaysAgo = Date().addingTimeInterval(-6 * 24 * 60 * 60)
        let controller = makeController(knownDevices: [
            "headphones": KnownDevice(uid: "headphones", name: "AirPods", transport: .bluetooth, lastSeen: sixDaysAgo),
            "lg-tv": KnownDevice(uid: "lg-tv", name: "LG TV", transport: .hdmi, lastSeen: Date()),
        ])

        let order = controller.displayOrder(available: [tv])

        #expect(order.map(\.uid) == ["lg-tv", "headphones"])
    }

    @Test("keeps a device that is connected, however old its last-seen date is")
    func keepsConnectedDeviceWithOldLastSeen() {
        let thirtyDaysAgo = Date().addingTimeInterval(-30 * 24 * 60 * 60)
        let controller = makeController(knownDevices: [
            "headphones": KnownDevice(uid: "headphones", name: "AirPods", transport: .bluetooth, lastSeen: thirtyDaysAgo),
            "lg-tv": KnownDevice(uid: "lg-tv", name: "LG TV", transport: .hdmi, lastSeen: Date()),
        ])

        let order = controller.displayOrder(available: [headphones, tv])

        #expect(order.map(\.uid) == ["headphones", "lg-tv"])
    }

    @Test("keeps a device with no recorded last-seen date")
    func keepsDeviceWithNoLastSeen() {
        let controller = makeController(knownDevices: [
            "headphones": KnownDevice(uid: "headphones", name: "AirPods", transport: .bluetooth),
            "lg-tv": KnownDevice(uid: "lg-tv", name: "LG TV", transport: .hdmi, lastSeen: Date()),
        ])

        let order = controller.displayOrder(available: [tv])

        #expect(order.map(\.uid) == ["lg-tv", "headphones"])
    }

    @Test("removes a device from the list when asked")
    func removesDeviceOnRequest() {
        let (controller, _) = makeController()
        _ = controller.noteDevices([headphones, tv], currentUID: "headphones")

        controller.remove(uid: "headphones")

        #expect(controller.settings.knownDevices["headphones"] == nil)
        #expect(controller.displayOrder(available: [tv]).map(\.uid) == ["lg-tv"])
    }

    @Test("a removed device comes back when it is connected again")
    func removedDeviceReturnsWhenConnected() {
        let (controller, _) = makeController()
        _ = controller.noteDevices([headphones, tv], currentUID: "headphones")
        controller.remove(uid: "headphones")

        _ = controller.noteDevices([headphones, tv], currentUID: "headphones")

        #expect(controller.displayOrder(available: [headphones, tv]).map(\.uid) == ["headphones", "lg-tv"])
    }
}

@MainActor
final class FakeOutputSwitcher: OutputSwitching {
    private(set) var switchedTo: String?

    func setDefaultOutput(uid: String) throws(AudioDeviceError) {
        switchedTo = uid
    }
}
