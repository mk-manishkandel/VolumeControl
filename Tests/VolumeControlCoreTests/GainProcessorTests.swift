import CoreAudio
import Testing
@testable import VolumeControlCore

@Suite("GainProcessor")
struct GainProcessorTests {
    @Test("copies input unchanged at full gain")
    func copiesAtUnity() {
        let input = TestBuffers(interleaved: [[0.5, -0.5, 0.25, -0.25]], channels: [2])
        let output = TestBuffers(frames: 2, channels: [2])

        GainProcessor.process(input: input.list, output: output.list, startGain: 1, endGain: 1)

        #expect(output.samples(buffer: 0) == [0.5, -0.5, 0.25, -0.25])
    }

    @Test("scales every sample by a constant gain")
    func scales() {
        let input = TestBuffers(interleaved: [[1, 1, 1, 1]], channels: [2])
        let output = TestBuffers(frames: 2, channels: [2])

        GainProcessor.process(input: input.list, output: output.list, startGain: 0.5, endGain: 0.5)

        #expect(output.samples(buffer: 0) == [0.5, 0.5, 0.5, 0.5])
    }

    @Test("ramps the gain across the buffer to avoid clicks")
    func ramps() {
        let input = TestBuffers(interleaved: [[1, 1, 1, 1]], channels: [1])
        let output = TestBuffers(frames: 4, channels: [1])

        GainProcessor.process(input: input.list, output: output.list, startGain: 0, endGain: 1)

        #expect(output.samples(buffer: 0) == [0, 0.25, 0.5, 0.75])
    }

    @Test("repeats stereo input across extra output channels")
    func mapsChannels() {
        let input = TestBuffers(interleaved: [[1, 2]], channels: [2])
        let output = TestBuffers(frames: 1, channels: [4])

        GainProcessor.process(input: input.list, output: output.list, startGain: 1, endGain: 1)

        #expect(output.samples(buffer: 0) == [1, 2, 1, 2])
    }

    @Test("handles outputs split into one buffer per channel")
    func nonInterleavedOutput() {
        let input = TestBuffers(interleaved: [[1, 2, 3, 4]], channels: [2])
        let output = TestBuffers(frames: 2, channels: [1, 1])

        GainProcessor.process(input: input.list, output: output.list, startGain: 1, endGain: 1)

        #expect(output.samples(buffer: 0) == [1, 3])
        #expect(output.samples(buffer: 1) == [2, 4])
    }

    @Test("fills the rest with silence when input is shorter")
    func padsWithSilence() {
        let input = TestBuffers(interleaved: [[1]], channels: [1])
        let output = TestBuffers(frames: 3, channels: [1], fill: 9)

        GainProcessor.process(input: input.list, output: output.list, startGain: 1, endGain: 1)

        #expect(output.samples(buffer: 0) == [1, 0, 0])
    }

    @Test("outputs silence when there is no input")
    func silenceWithoutInput() {
        let input = TestBuffers(interleaved: [], channels: [])
        let output = TestBuffers(frames: 2, channels: [2], fill: 9)

        GainProcessor.process(input: input.list, output: output.list, startGain: 1, endGain: 1)

        #expect(output.samples(buffer: 0) == [0, 0, 0, 0])
    }
}

/// Float32 audio buffers laid out the way Core Audio passes them to an IO callback.
final class TestBuffers: @unchecked Sendable {
    let list: UnsafeMutableAudioBufferListPointer
    private let channels: [Int]

    init(interleaved buffers: [[Float]], channels: [Int]) {
        self.channels = channels
        list = AudioBufferList.allocate(maximumBuffers: max(buffers.count, 1))
        list.count = buffers.count
        for (index, samples) in buffers.enumerated() {
            list[index] = Self.makeBuffer(samples: samples, channels: channels[index])
        }
    }

    convenience init(frames: Int, channels: [Int], fill: Float = 0) {
        self.init(
            interleaved: channels.map { Array(repeating: fill, count: frames * $0) },
            channels: channels
        )
    }

    deinit {
        for buffer in list {
            buffer.mData?.deallocate()
        }
        free(list.unsafeMutablePointer)
    }

    func samples(buffer index: Int) -> [Float] {
        let buffer = list[index]
        let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { return [] }
        return Array(UnsafeBufferPointer(start: data, count: count))
    }

    private static func makeBuffer(samples: [Float], channels: Int) -> AudioBuffer {
        let data = UnsafeMutablePointer<Float>.allocate(capacity: max(samples.count, 1))
        data.initialize(from: samples, count: samples.count)
        return AudioBuffer(
            mNumberChannels: UInt32(channels),
            mDataByteSize: UInt32(samples.count * MemoryLayout<Float>.size),
            mData: UnsafeMutableRawPointer(data)
        )
    }
}
