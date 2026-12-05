import CoreAudio
import Dispatch
import Testing
@testable import VolumeControlCore

@Suite("Audio callback")
struct AudioCallbackTests {
    /// Regression: the callback used to be tied to the main thread and crashed the app
    /// the moment Core Audio called it on its audio thread.
    @Test("runs on the audio thread and applies the gain")
    func runsOffMainThread() async {
        let store = GainStore()
        store.set(0.5)
        let block = CoreAudioSoftwareVolumeEngine.makeIOBlock(gainStore: store, effects: AudioEffects(), sampleRate: 48_000)
        let input = TestBuffers(interleaved: [[1, 1]], channels: [2])
        let output = TestBuffers(frames: 1, channels: [2])

        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue(label: "test.audio").async {
                var time = AudioTimeStamp()
                block(&time, input.list.unsafePointer, &time, output.list.unsafeMutablePointer, &time)
                done.resume()
            }
        }

        #expect(output.samples(buffer: 0) == [0.5, 0.5])
    }

    @Test("night mode lifts quiet sound, then applies the volume")
    func nightModeRunsBeforeVolume() {
        let store = GainStore()
        store.set(0.5)
        let effects = AudioEffects()
        effects.setNightMode(true)
        let block = CoreAudioSoftwareVolumeEngine.makeIOBlock(gainStore: store, effects: effects, sampleRate: 48_000)
        // 100 ms of quiet sound: night mode fades in over the first 50 ms.
        let frames = 4_800
        let input = TestBuffers(interleaved: [[Float](repeating: 0.01, count: frames * 2)], channels: [2])
        let output = TestBuffers(frames: frames, channels: [2])

        var time = AudioTimeStamp()
        block(&time, input.list.unsafePointer, &time, output.list.unsafeMutablePointer, &time)

        // Without night mode this would be 0.01 × 0.5 = 0.005.
        let sample = output.samples(buffer: 0).last!
        #expect(sample > 0.01)
        #expect(sample < 0.02)
    }

    @Test("night mode off leaves the sound as the volume alone makes it")
    func nightModeOffIsPlainVolume() {
        let store = GainStore()
        store.set(0.5)
        let block = CoreAudioSoftwareVolumeEngine.makeIOBlock(gainStore: store, effects: AudioEffects(), sampleRate: 48_000)
        let input = TestBuffers(interleaved: [[0.01, 0.01]], channels: [2])
        let output = TestBuffers(frames: 1, channels: [2])

        var time = AudioTimeStamp()
        block(&time, input.list.unsafePointer, &time, output.list.unsafeMutablePointer, &time)

        #expect(output.samples(buffer: 0) == [0.005, 0.005])
    }
}
