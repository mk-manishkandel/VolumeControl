import Foundation
import Synchronization

/// Turns a volume level (0 to 1, as on a slider) into a gain applied to audio samples.
public enum VolumeCurve {
    /// Keeps a level between 0 and 1; anything that isn't a number counts as 0.
    public static func clamp(_ level: Double) -> Double {
        guard !level.isNaN else { return 0 }
        return min(max(level, 0), 1)
    }

    /// Volume keys move one of 16 steps, as in macOS.
    public static let stepCount = 16
    /// Shift+Option+volume key moves a quarter step.
    public static let fineStepCount = 64
    /// Allows for rounding errors when deciding which step a level sits on.
    private static let stepTolerance = 1e-9

    /// The level after pressing a volume key. Levels between steps snap to the
    /// next step in the key's direction. Mute leaves the level unchanged.
    public static func step(from level: Double, key: VolumeKey, fine: Bool) -> Double {
        step(from: level, key: key, fine: fine, stepCount: stepCount)
    }

    /// The same, with a configured number of steps from 0 to 100%. A fine press
    /// (Shift+Option) moves a quarter of the configured step, as in macOS.
    public static func step(from level: Double, key: VolumeKey, fine: Bool, stepCount: Int) -> Double {
        // Bounded, so a strange step count can't overflow when multiplied.
        let count = min(max(stepCount, 1), maxStepCount)
        let steps = Double(fine ? count * 4 : count)
        let position = clamp(level) * steps
        switch key {
        case .up: return clamp((floor(position + stepTolerance) + 1) / steps)
        case .down: return clamp((ceil(position - stepTolerance) - 1) / steps)
        case .mute: return clamp(level)
        }
    }

    /// The most steps from 0 to 100% that `step` accepts.
    static let maxStepCount = 1_000

    /// Cubic curve: each step on the slider sounds like an even change.
    /// The result is never above 1, so sound is never made louder than the original.
    public static func gain(for level: Double) -> Float {
        Float(pow(clamp(level), 3))
    }
}

/// The current gain, shared between the main thread (writes) and the audio thread (reads)
/// without locks, so the audio thread never waits.
public final class GainStore: Sendable {
    private let bits = Atomic<UInt32>(Float(1).bitPattern)

    public init() {}

    public var gain: Float {
        Float(bitPattern: bits.load(ordering: .relaxed))
    }

    public func set(_ gain: Float) {
        bits.store(gain.bitPattern, ordering: .relaxed)
    }
}
