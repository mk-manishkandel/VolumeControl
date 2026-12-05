import Foundation

/// Turns scroll-wheel and trackpad movement into volume steps.
///
/// A trackpad sends many small, precise movements, which add up until they
/// reach one step. A click wheel sends one movement per notch, of a size
/// that varies by mouse and setting, so each notch counts as exactly one
/// step (see `points(deltaY:isPrecise:)`).
public struct ScrollStepper: Equatable, Sendable {
    /// Scroll movement, in points, that makes one step.
    public static let pointsPerStep: Double = 10

    /// Movement not yet turned into a step, in points.
    private var remainder: Double = 0

    public init() {}

    /// The movement to count for one scroll event, positive when the fingers
    /// or the wheel move up: the event's own movement from a trackpad or
    /// precise wheel, one whole step per notch otherwise.
    ///
    /// `isDirectionInverted` is the event's `isDirectionInvertedFromDevice`.
    /// Natural scrolling (the macOS default) flips the reported movement so
    /// that content follows the fingers; a volume control follows the
    /// gesture instead, so up is louder whatever the setting.
    public static func points(deltaY: Double, isPrecise: Bool, isDirectionInverted: Bool = false) -> Double {
        let upward = isDirectionInverted ? -deltaY : deltaY
        guard !isPrecise, upward != 0 else { return upward }
        return upward > 0 ? pointsPerStep : -pointsPerStep
    }

    /// Adds movement (positive is up) and returns how many whole steps it
    /// completed: positive up, negative down, 0 while still adding up.
    public mutating func add(_ points: Double) -> Int {
        remainder += points
        let steps = Int((remainder / Self.pointsPerStep).rounded(.towardZero))
        remainder -= Double(steps) * Self.pointsPerStep
        return steps
    }
}
