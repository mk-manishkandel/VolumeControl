import Testing
@testable import VolumeControlCore

@Suite("MediaKeyDecoder")
struct MediaKeyDecoderTests {
    /// Builds the `data1` value macOS puts in a media key event.
    private func data1(key: Int, down: Bool, isRepeat: Bool = false) -> Int {
        (key << 16) | ((down ? 0x0A : 0x0B) << 8) | (isRepeat ? 1 : 0)
    }

    @Test("decodes volume up, down and mute", arguments: [
        (0, VolumeKey.up), (1, VolumeKey.down), (7, VolumeKey.mute),
    ])
    func decodesVolumeKeys(code: Int, key: VolumeKey) {
        let event = MediaKeyDecoder.decode(data1: data1(key: code, down: true))
        #expect(event == MediaKeyEvent(key: key, isDown: true, isRepeat: false))
    }

    @Test("tells key presses from key releases")
    func decodesRelease() {
        let event = MediaKeyDecoder.decode(data1: data1(key: 0, down: false))
        #expect(event?.isDown == false)
    }

    @Test("notices a key being held down")
    func decodesRepeat() {
        let event = MediaKeyDecoder.decode(data1: data1(key: 1, down: true, isRepeat: true))
        #expect(event?.isRepeat == true)
    }

    @Test("ignores other media keys such as play")
    func ignoresOtherKeys() {
        #expect(MediaKeyDecoder.decode(data1: data1(key: 16, down: true)) == nil)
    }
}

@Suite("Volume steps")
struct VolumeStepTests {
    @Test("moves one of 16 steps", arguments: [
        (0.5, VolumeKey.up, 0.5625), (0.5, VolumeKey.down, 0.4375),
    ])
    func normalSteps(start: Double, key: VolumeKey, expected: Double) {
        #expect(VolumeCurve.step(from: start, key: key, fine: false) == expected)
    }

    @Test("snaps to the nearest step when between steps")
    func snaps() {
        #expect(VolumeCurve.step(from: 0.53, key: .up, fine: false) == 0.5625)
        #expect(VolumeCurve.step(from: 0.53, key: .down, fine: false) == 0.5)
    }

    @Test("moves a quarter step for fine changes")
    func fineSteps() {
        #expect(VolumeCurve.step(from: 0.5, key: .up, fine: true) == 0.515625)
    }

    @Test("stays between 0 and 1")
    func staysInRange() {
        #expect(VolumeCurve.step(from: 1, key: .up, fine: false) == 1)
        #expect(VolumeCurve.step(from: 0, key: .down, fine: false) == 0)
    }

    @Test("leaves the level alone for mute")
    func muteKeepsLevel() {
        #expect(VolumeCurve.step(from: 0.3, key: .mute, fine: false) == 0.3)
    }
}
