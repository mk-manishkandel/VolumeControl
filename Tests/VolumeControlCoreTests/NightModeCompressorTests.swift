import CoreAudio
import Testing
@testable import VolumeControlCore

@Suite("Night mode compressor")
struct NightModeCompressorTests {
    private static let sampleRate = 48_000.0

    /// Runs `seconds` of a steady stereo tone at `amplitude` through the
    /// compressor and returns the peak of the last buffer, once it settled.
    private func settledPeak(amplitude: Float, seconds: Double = 1) -> Float {
        let compressor = NightModeCompressor(sampleRate: Self.sampleRate)
        let frames = 512
        var peak: Float = 0
        let buffers = max(Int(seconds * Self.sampleRate) / frames, 1)
        for _ in 0..<buffers {
            var samples = [Float](repeating: amplitude, count: frames * 2)
            for index in stride(from: 1, to: samples.count, by: 4) { samples[index] = -amplitude }
            peak = samples.withUnsafeMutableBufferPointer { pointer in
                var list = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 2,
                        mDataByteSize: UInt32(frames * 2 * MemoryLayout<Float>.size),
                        mData: pointer.baseAddress
                    )
                )
                compressor.process(UnsafeMutableAudioBufferListPointer(&list), enabled: true)
                return pointer.reduce(0) { max($0, abs($1)) }
            }
        }
        return peak
    }

    private func decibels(_ value: Float) -> Float { 20 * log10(value) }

    @Test("makes quiet sound louder")
    func boostsQuietSound() {
        let input: Float = 0.01 // -40 dBFS, quiet speech
        #expect(settledPeak(amplitude: input) > input * 2)
    }

    @Test("makes loud sound quieter")
    func reducesLoudSound() {
        let input: Float = 0.9 // about -1 dBFS, an explosion
        #expect(settledPeak(amplitude: input) < input / 2)
    }

    @Test("narrows the gap between quiet and loud sound")
    func narrowsDynamicRange() {
        let quiet = settledPeak(amplitude: 0.01)
        let loud = settledPeak(amplitude: 0.9)
        let inputRange = decibels(0.9) - decibels(0.01)
        let outputRange = decibels(loud) - decibels(quiet)
        #expect(outputRange < inputRange / 2)
    }

    @Test("never makes a sample clip")
    func neverClips() {
        #expect(settledPeak(amplitude: 1, seconds: 0) <= NightModeCompressor.ceiling)
        #expect(settledPeak(amplitude: 1) <= NightModeCompressor.ceiling)
    }

    @Test("leaves silence silent")
    func silenceStaysSilent() {
        #expect(settledPeak(amplitude: 0) == 0)
    }

    @Test("treats one buffer per channel as one linked signal")
    func nonInterleavedBuffers() {
        let compressor = NightModeCompressor(sampleRate: Self.sampleRate)
        let frames = 256
        let list = AudioBufferList.allocate(maximumBuffers: 2)
        defer { free(list.unsafeMutablePointer) }
        let left = UnsafeMutableBufferPointer<Float>.allocate(capacity: frames)
        let right = UnsafeMutableBufferPointer<Float>.allocate(capacity: frames)
        defer { left.deallocate(); right.deallocate() }
        let bytes = UInt32(frames * MemoryLayout<Float>.size)
        list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: left.baseAddress)
        list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: right.baseAddress)
        for _ in 0..<200 {
            left.initialize(repeating: 0.9)
            right.initialize(repeating: 0.9)
            compressor.process(list, enabled: true)
        }
        #expect(left[frames - 1] < 0.45)
        #expect(left[frames - 1] == right[frames - 1])
    }
}


@Suite("Night mode compressor, edge cases")
struct NightModeCompressorEdgeTests {
    /// Runs one interleaved stereo buffer of `samples` through `compressor`.
    private func run(_ compressor: NightModeCompressor, _ samples: [Float], enabled: Bool = true) -> [Float] {
        var samples = samples
        samples.withUnsafeMutableBufferPointer { pointer in
            var list = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: 2,
                    mDataByteSize: UInt32(pointer.count * MemoryLayout<Float>.size),
                    mData: pointer.baseAddress
                )
            )
            compressor.process(UnsafeMutableAudioBufferListPointer(&list), enabled: enabled)
        }
        return samples
    }

    @Test("a NaN or infinite sample doesn't break compression afterwards")
    func recoversFromBadSamples() {
        let compressor = NightModeCompressor(sampleRate: 48_000)
        _ = run(compressor, [.nan, .infinity, -.infinity, .nan])
        var output: [Float] = []
        for _ in 0..<100 { output = run(compressor, [Float](repeating: 0.9, count: 1_024)) }
        #expect(output.allSatisfy { $0.isFinite })
        #expect(output.last! < 0.45)
        #expect(output.last! > 0.05)
    }

    @Test("switching on fades the effect in instead of jumping")
    func fadesIn() {
        let compressor = NightModeCompressor(sampleRate: 48_000)
        let output = run(compressor, [Float](repeating: 0.01, count: 2 * 480))
        // The first frame is almost untouched; 10 ms later the lift is under way.
        #expect(output[0] < 0.0102)
        #expect(output[output.count - 1] > output[0] * 1.2)
    }

    @Test("switched off and faded out, the sound is left exactly as it was")
    func offIsUntouched() {
        let compressor = NightModeCompressor(sampleRate: 48_000)
        for _ in 0..<50 { _ = run(compressor, [Float](repeating: 0.5, count: 1_024)) }
        for _ in 0..<50 { _ = run(compressor, [Float](repeating: 0.5, count: 1_024), enabled: false) }
        #expect(compressor.isActive == false)
        #expect(run(compressor, [0.5, -0.25], enabled: false) == [0.5, -0.25])
    }
}

@Suite("Audio effects switch")
struct AudioEffectsTests {
    @Test("night mode starts off and can be switched")
    func nightModeSwitch() {
        let effects = AudioEffects()
        #expect(effects.nightMode == false)
        effects.setNightMode(true)
        #expect(effects.nightMode)
    }
}
