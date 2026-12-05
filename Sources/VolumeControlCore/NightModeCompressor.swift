import CoreAudio
import Foundation
import Synchronization

/// Audio switches the menu sets and the audio threads read. Lock-free, so the
/// audio thread never waits on the main thread.
public final class AudioEffects: Sendable {
    private let nightModeFlag = Atomic<Bool>(false)

    public init() {}

    /// Whether night mode (quieter loud scenes, clearer speech) is on.
    public var nightMode: Bool {
        nightModeFlag.load(ordering: .relaxed)
    }

    public func setNightMode(_ isOn: Bool) {
        nightModeFlag.store(isOn, ordering: .relaxed)
    }
}

/// Night mode, like a soundbar's: a gentle compressor that turns loud sound
/// down and then lifts everything back up, so quiet speech gets louder and
/// explosions get softer. A per-frame ceiling keeps the lift from clipping.
///
/// It works on the sound before the volume is applied, so it behaves the same
/// at every volume level. All channels share one gain, so the stereo image
/// doesn't shift. Each tap (the master and each mixed app) has its own
/// compressor; each stays under the ceiling, but two loud streams playing at
/// once can still add up past it, as they could without night mode.
///
/// Runs on the real-time audio thread: no allocation, no locks. One instance
/// per audio callback, used only by that callback's thread.
public final class NightModeCompressor: @unchecked Sendable {
    /// Sound louder than this (-30 dBFS) is compressed.
    static let thresholdDecibels: Float = -30
    /// Above the threshold, 4 dB louder input gives 1 dB louder output.
    static let ratio: Float = 4
    /// The lift applied after compressing, which is what brings speech up.
    static let makeupDecibels: Float = 9
    /// How fast the compressor reacts to a sudden loud sound.
    static let attackSeconds: Double = 0.010
    /// How fast it lets go once the loud sound is over.
    static let releaseSeconds: Double = 0.250
    /// How long night mode takes to fade in or out when switched, so
    /// switching never clicks.
    static let fadeSeconds: Double = 0.050
    /// How fast the ceiling limiter lets go after holding a peak down.
    static let limiterReleaseSeconds: Double = 0.050
    /// No output sample is ever louder than this.
    static let ceiling: Float = 0.98
    /// Any louder input is treated as this loud, so one wild sample from a
    /// misbehaving app can't throw the loudness reading off for long.
    static let loudestInput: Float = 4

    private let threshold: Float
    private let exponent: Float
    private let makeup: Float
    private let attack: Float
    private let release: Float
    private let fadeStep: Float
    private let limiterRelease: Float
    /// The smoothed loudness of recent frames, linear.
    private var envelope: Float = 0
    /// How much of the effect is applied: 0 is off, 1 is fully on.
    private var amount: Float = 0
    /// The ceiling limiter's gain: 1 when it isn't holding anything down.
    private var limiter: Float = 1

    /// Whether the compressor still changes the sound: on, or fading out.
    public var isActive: Bool { amount > 0 }

    public init(sampleRate: Double) {
        let rate = sampleRate > 0 ? sampleRate : 48_000
        threshold = Self.linear(Self.thresholdDecibels)
        exponent = 1 / Self.ratio - 1
        makeup = Self.linear(Self.makeupDecibels)
        attack = Float(exp(-1 / (Self.attackSeconds * rate)))
        release = Float(exp(-1 / (Self.releaseSeconds * rate)))
        fadeStep = Float(1 / (Self.fadeSeconds * rate))
        limiterRelease = Float(1 - exp(-1 / (Self.limiterReleaseSeconds * rate)))
    }

    /// Compresses Float32 audio in place, interleaved or one buffer per
    /// channel. `enabled` is night mode's switch: the effect fades in or out
    /// over `fadeSeconds` when it changes, and once faded out the sound is
    /// left exactly as it was.
    public func process(_ list: UnsafeMutableAudioBufferListPointer, enabled: Bool) {
        guard enabled || amount > 0 else { return }
        if enabled && amount == 0 {
            // Starting from off: forget the loudness from last time.
            envelope = 0
            limiter = 1
        }
        let frames = Self.shortestFrameCount(in: list)
        for frame in 0..<frames {
            amount = enabled ? min(amount + fadeStep, 1) : max(amount - fadeStep, 0)
            let peak = Self.sanitized(Self.peak(in: list, frame: frame))
            let coefficient = peak > envelope ? attack : release
            envelope = coefficient * envelope + (1 - coefficient) * peak
            let compression = envelope > threshold ? makeup * powf(envelope / threshold, exponent) : makeup
            let gain = 1 + amount * (compression - 1)
            Self.scale(list, frame: frame, by: gain * limiterGain(peak: peak, gain: gain))
        }
    }

    /// Holds the frame under the ceiling at once, then lets go smoothly, so
    /// peaks are caught without the harsh sound of a gain that jumps back
    /// up on every sample.
    private func limiterGain(peak: Float, gain: Float) -> Float {
        let needed = peak * gain > Self.ceiling ? Self.ceiling / (peak * gain) : 1
        limiter = min(needed, limiter + (1 - limiter) * limiterRelease)
        return limiter
    }

    /// A finite loudness no louder than `loudestInput`; NaN counts as silence.
    private static func sanitized(_ peak: Float) -> Float {
        peak.isFinite ? min(peak, loudestInput) : (peak.isNaN ? 0 : loudestInput)
    }

    private static func linear(_ decibels: Float) -> Float {
        powf(10, decibels / 20)
    }

    /// The loudest sample of one frame across every channel. NaN samples
    /// are skipped by `max`, and infinite ones are capped by `sanitized`.
    private static func peak(in list: UnsafeMutableAudioBufferListPointer, frame: Int) -> Float {
        var peak: Float = 0
        for buffer in list {
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for channel in 0..<channels {
                peak = max(peak, abs(data[frame * channels + channel]))
            }
        }
        return peak
    }

    private static func scale(_ list: UnsafeMutableAudioBufferListPointer, frame: Int, by gain: Float) {
        for buffer in list {
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for channel in 0..<channels {
                data[frame * channels + channel] *= gain
            }
        }
    }

    private static func shortestFrameCount(in list: UnsafeMutableAudioBufferListPointer) -> Int {
        var shortest = Int.max
        for buffer in list where buffer.mNumberChannels > 0 && buffer.mData != nil {
            shortest = min(shortest, Int(buffer.mDataByteSize) / (Int(buffer.mNumberChannels) * MemoryLayout<Float>.size))
        }
        return shortest == .max ? 0 : shortest
    }
}
