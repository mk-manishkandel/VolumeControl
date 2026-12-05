import Foundation
import os

/// The volume remembered for one app in the per-app mixer.
///
/// The app is identified by its bundle ID, which stays the same when the
/// app quits and relaunches (its process ID does not). The level is a fraction
/// of the master volume: an app at 50% with the master at 80% plays at 40%
/// of the original, so the master maximum cap is never exceeded.
public struct AppVolume: Codable, Equatable, Sendable {
    public let bundleID: String
    public let displayName: String
    public let level: Double
    public let isMuted: Bool
    /// Whether this app is actually tapped and mixed separately. Off means
    /// the app plays through the master volume only.
    public let isEnabled: Bool

    public init(bundleID: String, displayName: String, level: Double = 1, isMuted: Bool = false, isEnabled: Bool = true) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.level = VolumeCurve.clamp(level)
        self.isMuted = isMuted
        self.isEnabled = isEnabled
    }

    /// Decoding goes through `init`, so a saved level is always kept between 0 and 1.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            bundleID: try container.decode(String.self, forKey: .bundleID),
            displayName: try container.decode(String.self, forKey: .displayName),
            level: try container.decode(Double.self, forKey: .level),
            isMuted: try container.decode(Bool.self, forKey: .isMuted),
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        )
    }
}

/// Remembers per-app volumes, and which apps are never tapped.
@MainActor
public protocol AppVolumeStore {
    func apps() -> [AppVolume]
    func save(_ apps: [AppVolume])
    func excludedBundleIDs() -> Set<String>
    func setExcluded(_ bundleID: String, isExcluded: Bool)
}

/// Keeps per-app volumes only while the app runs. Used in tests and as a safe default.
@MainActor
public final class InMemoryAppVolumeStore: AppVolumeStore {
    private var stored: [AppVolume] = []
    private var excluded: Set<String> = []

    public init() {}

    public func apps() -> [AppVolume] { stored }
    public func save(_ apps: [AppVolume]) { stored = apps }
    public func excludedBundleIDs() -> Set<String> { excluded }
    public func setExcluded(_ bundleID: String, isExcluded: Bool) {
        if isExcluded { excluded.insert(bundleID) } else { excluded.remove(bundleID) }
    }
}

/// Keeps per-app volumes and the exclusion list in the app's settings, as JSON.
@MainActor
public final class UserDefaultsAppVolumeStore: AppVolumeStore {
    static let appsKey = "appVolumes"
    static let excludedKey = "excludedAppBundleIDs"
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "settings")

    private let defaults: UserDefaults
    private var stored: [AppVolume]
    private var excluded: Set<String>

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stored = Self.loadApps(from: defaults)
        excluded = Self.loadExcluded(from: defaults)
    }

    public func apps() -> [AppVolume] { stored }

    public func save(_ apps: [AppVolume]) {
        stored = apps
        do {
            defaults.set(try JSONEncoder().encode(apps), forKey: Self.appsKey)
        } catch {
            Self.logger.error("Couldn't save per-app volumes: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func excludedBundleIDs() -> Set<String> { excluded }

    public func setExcluded(_ bundleID: String, isExcluded: Bool) {
        if isExcluded { excluded.insert(bundleID) } else { excluded.remove(bundleID) }
        do {
            defaults.set(try JSONEncoder().encode(Array(excluded)), forKey: Self.excludedKey)
        } catch {
            Self.logger.error("Couldn't save excluded apps: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Damaged data is logged and ignored, so the mixer starts empty.
    private static func loadApps(from defaults: UserDefaults) -> [AppVolume] {
        guard let data = defaults.data(forKey: appsKey) else { return [] }
        do {
            return try JSONDecoder().decode([AppVolume].self, from: data)
        } catch {
            logger.error("Ignoring damaged per-app volumes: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private static func loadExcluded(from defaults: UserDefaults) -> Set<String> {
        guard let data = defaults.data(forKey: excludedKey) else { return [] }
        do {
            return Set(try JSONDecoder().decode([String].self, from: data))
        } catch {
            logger.error("Ignoring damaged excluded apps: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }
}
