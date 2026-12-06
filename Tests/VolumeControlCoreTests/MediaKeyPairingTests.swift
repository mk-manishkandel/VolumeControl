import Testing
@testable import VolumeControlCore

@Suite("Volume key press and release pairing")
struct MediaKeyPairingTests {
    private func press(_ key: VolumeKey) -> MediaKeyEvent { MediaKeyEvent(key: key, isDown: true, isRepeat: false) }
    private func hold(_ key: VolumeKey) -> MediaKeyEvent { MediaKeyEvent(key: key, isDown: true, isRepeat: true) }
    private func release(_ key: VolumeKey) -> MediaKeyEvent { MediaKeyEvent(key: key, isDown: false, isRepeat: false) }

    @Test("a release whose press macOS got goes to macOS, so its key repeat stops")
    func unseenPressReleaseGoesToMacOS() {
        // The press slipped past while macOS had the key catcher switched off.
        var pairing = MediaKeyPairing()
        var handled: [MediaKeyEvent] = []

        let hidden = pairing.shouldHide(release(.up)) { handled.append($0); return true }

        #expect(hidden == false)
        #expect(handled.isEmpty)
    }

    @Test("a press the app handled hides its repeats and its release")
    func handledPressHidesItsRelease() {
        var pairing = MediaKeyPairing()
        var handled: [MediaKeyEvent] = []
        let handler: (MediaKeyEvent) -> Bool = { handled.append($0); return true }

        let results = [press(.up), hold(.up), release(.up)].map { pairing.shouldHide($0, handler) }

        #expect(results == [true, true, true])
        #expect(handled == [press(.up), hold(.up)])
    }

    @Test("a press left to macOS leaves its repeats and release to macOS too")
    func unhandledPressLeavesAllToMacOS() {
        var pairing = MediaKeyPairing()
        var handled: [MediaKeyEvent] = []

        let pressHidden = pairing.shouldHide(press(.down)) { handled.append($0); return false }
        // Even if the app would now take the key, mid-press it stays with macOS.
        let holdHidden = pairing.shouldHide(hold(.down)) { handled.append($0); return true }
        let releaseHidden = pairing.shouldHide(release(.down)) { handled.append($0); return true }

        #expect([pressHidden, holdHidden, releaseHidden] == [false, false, false])
        #expect(handled == [press(.down)])
    }

    @Test("each key is paired on its own")
    func keysArePairedSeparately() {
        var pairing = MediaKeyPairing()
        let take: (MediaKeyEvent) -> Bool = { _ in true }

        // The second release of up has no press left, so it goes to macOS.
        let results = [press(.up), release(.down), release(.up), release(.up)].map { pairing.shouldHide($0, take) }

        #expect(results == [true, false, true, false])
    }
}
