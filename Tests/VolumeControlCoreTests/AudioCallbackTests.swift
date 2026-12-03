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
        let block = CoreAudioSoftwareVolumeEngine.makeIOBlock(gainStore: store)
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
}
