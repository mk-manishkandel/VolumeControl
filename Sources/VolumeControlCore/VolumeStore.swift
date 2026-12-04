import Foundation
import os

/// The volume remembered for one device.
public struct DeviceVolume: Codable, Equatable, Sendable {
    public let level: Double
    public let isMuted: Bool
    /// The highest level this device is allowed to reach (0 to 1). 1 means no
    /// cap: keys, slider, scroll and presets can all reach full volume.
    public let maxLevel: Double

    public init(level: Double, isMuted: Bool, maxLevel: Double = 1) {
        self.level = VolumeCurve.clamp(level)
        self.isMuted = isMuted
        self.maxLevel = VolumeCurve.clamp(maxLevel)
    }

    /// Decoding goes through `init` so saved levels are always kept between 0
    /// and 1. Volumes saved before the cap existed have no `maxLevel`, so they
    /// decode as uncapped rather than failing.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            level: try container.decode(Double.self, forKey: .level),
            isMuted: try container.decode(Bool.self, forKey: .isMuted),
            maxLevel: try container.decodeIfPresent(Double.self, forKey: .maxLevel) ?? 1
        )
    }
}

/// Remembers the volume for each device, by its Core Audio UID.
@MainActor
public protocol VolumeStore {
    func volume(forDeviceUID uid: String) -> DeviceVolume?
    func save(_ volume: DeviceVolume, forDeviceUID uid: String)
}

/// Keeps volumes only while the app runs. Used in tests and as a safe default.
@MainActor
public final class InMemoryVolumeStore: VolumeStore {
    private var volumes: [String: DeviceVolume] = [:]

    public init() {}

    public func volume(forDeviceUID uid: String) -> DeviceVolume? {
        volumes[uid]
    }

    public func save(_ volume: DeviceVolume, forDeviceUID uid: String) {
        volumes = volumes.merging([uid: volume]) { _, new in new }
    }
}

/// Keeps volumes in the app's settings, as JSON: `{"<device UID>": {"level": 0.5, "isMuted": false}}`.
@MainActor
public final class UserDefaultsVolumeStore: VolumeStore {
    static let key = "deviceVolumes"
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "settings")

    private let defaults: UserDefaults
    private var volumes: [String: DeviceVolume]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        volumes = Self.load(from: defaults)
    }

    public func volume(forDeviceUID uid: String) -> DeviceVolume? {
        volumes[uid]
    }

    public func save(_ volume: DeviceVolume, forDeviceUID uid: String) {
        volumes = volumes.merging([uid: volume]) { _, new in new }
        do {
            defaults.set(try JSONEncoder().encode(volumes), forKey: Self.key)
        } catch {
            Self.logger.error("Couldn't save device volumes: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Damaged data is logged and ignored, so every device starts fresh at full volume.
    private static func load(from defaults: UserDefaults) -> [String: DeviceVolume] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        do {
            return try JSONDecoder().decode([String: DeviceVolume].self, from: data)
        } catch {
            logger.error("Ignoring damaged device volumes: \(error.localizedDescription, privacy: .public)")
            return [:]
        }
    }
}
