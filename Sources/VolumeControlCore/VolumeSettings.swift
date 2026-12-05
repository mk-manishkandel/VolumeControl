import Foundation
import os

/// Global volume preferences: the key-press step size, scroll-over-icon and night mode.
/// The per-device maximum cap lives on `DeviceVolume` instead, because a loud
/// TV and quiet headphones need different caps.
public struct VolumePreferences: Codable, Equatable, Sendable {
    /// How many steps the volume keys move through from 0 to 100%.
    /// 16 steps is macOS behaviour (about 6% a press); 100 steps is 1% a press.
    public var stepCount: Int
    /// Whether scrolling over the menu bar icon changes the volume.
    public var scrollToChangeVolume: Bool
    /// Night mode: quieter loud scenes and clearer speech. Off by default.
    public var nightMode: Bool

    public init(stepCount: Int, scrollToChangeVolume: Bool, nightMode: Bool = false) {
        // Only the offered step sizes are valid; anything else falls back
        // to the macOS default instead of producing a strange step.
        self.stepCount = Self.stepCountOptions.contains(stepCount) ? stepCount : 16
        self.scrollToChangeVolume = scrollToChangeVolume
        self.nightMode = nightMode
    }

    /// Decoding goes through `init`, so a saved step size that isn't offered
    /// (for example from a hand-edited settings file) falls back to the default.
    /// Preferences saved before night mode existed load with it off.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            stepCount: try container.decode(Int.self, forKey: .stepCount),
            scrollToChangeVolume: try container.decode(Bool.self, forKey: .scrollToChangeVolume),
            nightMode: try container.decodeIfPresent(Bool.self, forKey: .nightMode) ?? false
        )
    }

    /// The offered key-press step sizes, as step counts from 0 to 100%.
    public static let stepCountOptions = [100, 50, 20, 16, 10]

    /// The size of one key press, as a percentage, for the current step count.
    public var stepPercent: Double {
        100 / Double(max(stepCount, 1))
    }

    /// The label shown in Settings for a step count, e.g. "5%".
    /// Rounded to a whole percent: 16 steps is 6.25% a press, shown as 6%.
    /// Kept short on purpose — the picker menu truncates long labels.
    public static func label(forStepCount stepCount: Int) -> String {
        let shown = Int((100 / Double(max(stepCount, 1))).rounded())
        return stepCount == 16 ? "\(shown)% · macOS default" : "\(shown)%"
    }

    public static let `default` = VolumePreferences(stepCount: 16, scrollToChangeVolume: true)
}

/// Reads and writes the global volume preferences.
@MainActor
public protocol VolumePreferencesStore {
    func preferences() -> VolumePreferences
    func save(_ preferences: VolumePreferences)
}

/// Keeps preferences only while the app runs. Used in tests and as a safe default.
@MainActor
public final class InMemoryVolumePreferencesStore: VolumePreferencesStore {
    private var stored: VolumePreferences = .default

    public init() {}

    public func preferences() -> VolumePreferences { stored }

    public func save(_ preferences: VolumePreferences) { stored = preferences }
}

/// Keeps preferences in the app's settings, as JSON.
@MainActor
public final class UserDefaultsVolumePreferencesStore: VolumePreferencesStore {
    static let key = "volumePreferences"
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "settings")

    private let defaults: UserDefaults
    private var stored: VolumePreferences

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stored = Self.load(from: defaults)
    }

    public func preferences() -> VolumePreferences { stored }

    public func save(_ preferences: VolumePreferences) {
        stored = preferences
        do {
            defaults.set(try JSONEncoder().encode(preferences), forKey: Self.key)
        } catch {
            Self.logger.error("Couldn't save volume preferences: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Damaged data is logged and ignored, so preferences start at the defaults.
    private static func load(from defaults: UserDefaults) -> VolumePreferences {
        guard let data = defaults.data(forKey: key) else { return .default }
        do {
            return try JSONDecoder().decode(VolumePreferences.self, from: data)
        } catch {
            logger.error("Ignoring damaged volume preferences: \(error.localizedDescription, privacy: .public)")
            return .default
        }
    }
}
