import Testing
@testable import VolumeControlCore

@Suite("MenuBarIconPolicy")
struct MenuBarIconPolicyTests {
    private let tv = OutputDevice(id: 7, uid: "tv", name: "LG TV", transport: .hdmi, hasVolumeControl: false)
    private let speakers = OutputDevice(id: 3, uid: "speakers", name: "MacBook Pro Speakers", transport: .builtIn, hasVolumeControl: true)

    @Test("shows the icon while a device needs software volume")
    func showsForSoftwareVolume() {
        #expect(MenuBarIconPolicy.isNeeded(for: .ready(tv, .software)))
    }

    @Test("shows the icon when something went wrong, so the error can be seen")
    func showsForErrors() {
        #expect(MenuBarIconPolicy.isNeeded(for: .failed("Couldn't read the sound output")))
    }

    @Test("hides the icon when macOS controls the volume or there is no output")
    func hidesOtherwise() {
        #expect(!MenuBarIconPolicy.isNeeded(for: .ready(speakers, .system)))
        #expect(!MenuBarIconPolicy.isNeeded(for: .noOutput))
        #expect(!MenuBarIconPolicy.isNeeded(for: .idle))
    }
}
