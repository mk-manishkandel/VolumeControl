import CoreAudio

/// Copies Float32 audio from input buffers to output buffers, applying a gain.
///
/// Runs on the real-time audio thread: no memory allocation, no locks.
public enum GainProcessor {
    /// The gain moves in a straight line from `startGain` to `endGain` across the buffer,
    /// so a volume change never causes a click. Input channels repeat across extra output
    /// channels, and any output frames without input are filled with silence.
    public static func process(
        input: UnsafeMutableAudioBufferListPointer,
        output: UnsafeMutableAudioBufferListPointer,
        startGain: Float,
        endGain: Float
    ) {
        let inputChannels = totalChannels(in: input)
        let inputFrames = shortestFrameCount(in: input)
        var firstChannel = 0

        for buffer in output {
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let frames = Int(buffer.mDataByteSize) / (channels * MemoryLayout<Float>.size)
            let gainStep = frames > 0 ? (endGain - startGain) / Float(frames) : 0

            for frame in 0..<frames {
                let gain = startGain + gainStep * Float(frame)
                for channel in 0..<channels {
                    let sample: Float = (inputChannels > 0 && frame < inputFrames)
                        ? read(input, frame: frame, channel: (firstChannel + channel) % inputChannels)
                        : 0
                    data[frame * channels + channel] = sample * gain
                }
            }
            firstChannel += channels
        }
    }

    /// Scales audio already in `buffers` in place, with the same straight-line
    /// ramp as `process`. Used after night mode, which works before the volume.
    public static func applyGain(
        to buffers: UnsafeMutableAudioBufferListPointer,
        startGain: Float,
        endGain: Float
    ) {
        for buffer in buffers {
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let frames = Int(buffer.mDataByteSize) / (channels * MemoryLayout<Float>.size)
            let gainStep = frames > 0 ? (endGain - startGain) / Float(frames) : 0
            for frame in 0..<frames {
                let gain = startGain + gainStep * Float(frame)
                for channel in 0..<channels {
                    data[frame * channels + channel] *= gain
                }
            }
        }
    }

    private static func totalChannels(in list: UnsafeMutableAudioBufferListPointer) -> Int {
        list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func shortestFrameCount(in list: UnsafeMutableAudioBufferListPointer) -> Int {
        var shortest = Int.max
        for buffer in list where buffer.mNumberChannels > 0 {
            let frames = Int(buffer.mDataByteSize) / (Int(buffer.mNumberChannels) * MemoryLayout<Float>.size)
            shortest = min(shortest, frames)
        }
        return shortest == .max ? 0 : shortest
    }

    /// Reads one sample, treating all input buffers as one list of channels.
    private static func read(_ list: UnsafeMutableAudioBufferListPointer, frame: Int, channel: Int) -> Float {
        var remaining = channel
        for buffer in list {
            let channels = Int(buffer.mNumberChannels)
            if remaining < channels {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { return 0 }
                return data[frame * channels + remaining]
            }
            remaining -= channels
        }
        return 0
    }
}
