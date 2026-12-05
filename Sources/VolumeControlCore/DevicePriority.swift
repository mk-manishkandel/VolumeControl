import CoreAudio
import Foundation
import Observation
import os

/// A sound output the app has seen, remembered by its stable Core Audio UID
/// so the priority list survives unplugging it.
public struct KnownDevice: Codable, Equatable, Sendable {
    public let uid: String
    public let name: String
    public let transport: AudioTransport
    /// When the device was last connected. Nil for devices remembered
    /// before this was tracked — they are treated as recently seen, so
    /// the list is not wiped on upgrade.
    public var lastSeen: Date?

    public init(uid: String, name: String, transport: AudioTransport, lastSeen: Date? = nil) {
        self.uid = uid
        self.name = name
        self.transport = transport
        self.lastSeen = lastSeen
    }

    public init(device: OutputDevice, lastSeen: Date? = nil) {
        self.init(uid: device.uid, name: device.name, transport: device.transport, lastSeen: lastSeen)
    }
}

/// The auto-switching settings: the priority order, the devices seen so far,
/// and whether auto-switching is on.
public struct DevicePrioritySettings: Codable, Equatable, Sendable {
    /// Device UIDs in priority order, highest first. Devices not in the list
    /// rank by their connection type (see `DevicePriorityController.rank`).
    public var priorityUIDs: [String]
    /// Every device seen, by UID, so the list can show disconnected devices.
    public var knownDevices: [String: KnownDevice]
    /// Off until the person turns it on: switching changes the macOS sound
    /// output, which nobody should get without asking for it.
    public var autoSwitchEnabled: Bool
    /// Whether `autoSwitchEnabled` was set by the person in the menu. 1.3.0
    /// turned auto-switching on by default and saved that, so settings without
    /// this flag load with auto-switching off.
    public var autoSwitchChosen: Bool

    public init(priorityUIDs: [String] = [], knownDevices: [String: KnownDevice] = [:],
                autoSwitchEnabled: Bool = false, autoSwitchChosen: Bool = false) {
        self.priorityUIDs = priorityUIDs
        self.knownDevices = knownDevices
        self.autoSwitchEnabled = autoSwitchEnabled
        self.autoSwitchChosen = autoSwitchChosen
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let chosen = try container.decodeIfPresent(Bool.self, forKey: .autoSwitchChosen) ?? false
        let savedEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoSwitchEnabled) ?? false
        self.init(
            priorityUIDs: try container.decodeIfPresent([String].self, forKey: .priorityUIDs) ?? [],
            knownDevices: try container.decodeIfPresent([String: KnownDevice].self, forKey: .knownDevices) ?? [:],
            autoSwitchEnabled: chosen && savedEnabled,
            autoSwitchChosen: chosen
        )
    }

    public static let `default` = DevicePrioritySettings()
}

/// Reads and writes the auto-switching settings.
@MainActor
public protocol DevicePriorityStore {
    func settings() -> DevicePrioritySettings
    func save(_ settings: DevicePrioritySettings)
}

/// Keeps settings only while the app runs. Used in tests and as a safe default.
@MainActor
public final class InMemoryDevicePriorityStore: DevicePriorityStore {
    private var stored: DevicePrioritySettings = .default

    public init() {}

    public func settings() -> DevicePrioritySettings { stored }
    public func save(_ settings: DevicePrioritySettings) { stored = settings }
}

/// Keeps settings in the app's settings, as JSON.
@MainActor
public final class UserDefaultsDevicePriorityStore: DevicePriorityStore {
    static let key = "devicePriority"
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "settings")

    private let defaults: UserDefaults
    private var stored: DevicePrioritySettings

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stored = Self.load(from: defaults)
    }

    public func settings() -> DevicePrioritySettings { stored }

    public func save(_ settings: DevicePrioritySettings) {
        stored = settings
        do {
            defaults.set(try JSONEncoder().encode(settings), forKey: Self.key)
        } catch {
            Self.logger.error("Couldn't save device priority: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Damaged data is logged and ignored, so priority starts at the defaults.
    private static func load(from defaults: UserDefaults) -> DevicePrioritySettings {
        guard let data = defaults.data(forKey: key) else { return .default }
        do {
            var settings = try JSONDecoder().decode(DevicePrioritySettings.self, from: data)
            // Purge entries 1.3.0 stored by mistake: every engine start
            // creates a fresh private aggregate with a new UUID, and each
            // one was remembered — so the list grew by one device per start
            // and never shrank. Same for microphones, which are inputs.
            // Dropping them here cleans the list for good; remember(_:) no
            // longer stores them at all.
            let junk = settings.knownDevices.values.filter { device in
                device.uid.hasPrefix("io.github.mk-manishkandel.VolumeControl.")
                || device.name == "VolumeControl"
                || device.name.hasSuffix("Microphone")
            }
            if !junk.isEmpty {
                for device in junk { settings.knownDevices.removeValue(forKey: device.uid) }
                settings.priorityUIDs.removeAll { uid in junk.contains { $0.uid == uid } }
                // Save the cleaned settings so the junk never comes back.
                do {
                    defaults.set(try JSONEncoder().encode(settings), forKey: key)
                } catch {
                    logger.error("Couldn't save cleaned device priority: \(error.localizedDescription, privacy: .public)")
                }
            }
            return settings
        } catch {
            logger.error("Ignoring damaged device priority: \(error.localizedDescription, privacy: .public)")
            return .default
        }
    }
}

/// Changes the macOS default sound output. Setting the default output is a
/// public Core Audio call and needs no entitlement.
@MainActor
public protocol OutputSwitching {
    func setDefaultOutput(uid: String) throws(AudioDeviceError)
}

/// The Core Audio implementation: finds the device by UID and sets it as
/// the default output.
@MainActor
public final class CoreAudioOutputSwitcher: OutputSwitching {
    public init() {}

    public func setDefaultOutput(uid: String) throws(AudioDeviceError) {
        let id = try deviceID(forUID: uid)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = id
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &deviceID
        )
        guard status == noErr else { throw .coreAudio(status: status, while: "switching the sound output") }
    }

    private func deviceID(forUID uid: String) throws(AudioDeviceError) -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
        guard status == noErr else { throw .coreAudio(status: status, while: "listing the sound outputs") }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        // A raw buffer, not `&ids`: `&array` points at the array struct,
        // not at its elements, so Core Audio would write over the struct.
        let buffer = UnsafeMutablePointer<AudioDeviceID>.allocate(capacity: max(count, 1))
        defer { buffer.deallocate() }
        status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, buffer)
        guard status == noErr else { throw .coreAudio(status: status, while: "listing the sound outputs") }
        // A device can disappear between the two calls: Core Audio then fills
        // fewer entries and lowers `size`, so count only what it filled.
        let filled = min(count, Int(size) / MemoryLayout<AudioDeviceID>.size)
        for index in 0..<filled {
            let id = buffer[index]
            guard id != kAudioObjectUnknown else { continue }
            if (try? readUID(of: id)) == uid { return id }
        }
        throw .coreAudio(status: kAudioHardwareBadObjectError, while: "finding the sound output")
    }

    private func readUID(of id: AudioDeviceID) throws(AudioDeviceError) -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value)
        guard status == noErr, let value else { throw .coreAudio(status: status, while: "reading the device id") }
        return value.takeRetainedValue() as String
    }
}

/// Auto-switching: a priority list of outputs, with fallback when the
/// current output disappears.
///
/// Only switches on two events, so it never fights a choice the person just
/// made in System Settings or Control Centre:
/// - the current output disappears (unplugged, turned off) — switch to the
///   highest-priority output still available, so sound never blasts from
///   the speakers by surprise; the new output starts at its remembered
///   level, never above its maximum cap;
/// - a higher-priority output appears (headphones connected) — switch to it.
/// A manual output change, with no device appearing or disappearing, is left
/// alone. Default order for devices with no explicit priority: headphones
/// (Bluetooth, then USB), then HDMI, DisplayPort and Thunderbolt displays,
/// then the built-in speakers last.
@MainActor
@Observable
public final class DevicePriorityController {
    public private(set) var settings: DevicePrioritySettings
    /// A readable note when a switch failed, or nil.
    public private(set) var status: String?

    private let store: any DevicePriorityStore
    private let switcher: any OutputSwitching
    private var previousAvailableUIDs: Set<String> = []
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "priority")
    /// A device not connected for longer than this is dropped from the
    /// list, so a borrowed headset or a one-off display does not clutter
    /// it forever.
    private static let staleAfter: TimeInterval = 7 * 24 * 60 * 60

    public init(store: any DevicePriorityStore = InMemoryDevicePriorityStore(), switcher: any OutputSwitching) {
        self.store = store
        self.switcher = switcher
        self.settings = store.settings()
    }

    /// The priority order for display: available devices first, then known
    /// devices that are currently disconnected. A device not connected for
    /// more than 7 days is gone from the list.
    public func displayOrder(available: [OutputDevice]) -> [KnownDevice] {
        let known = settings.knownDevices
        let availableKnown = available.map { KnownDevice(device: $0) }
            .sorted { rank(of: $0.uid, transport: $0.transport) < rank(of: $1.uid, transport: $1.transport) }
        let disconnected = known.values.filter { device in
            !available.contains { $0.uid == device.uid }
            // Legacy entries from 1.3.0, when microphones and the app's own
            // aggregate were listed: they are not outputs, so drop them
            // instead of showing them as disconnected outputs.
            && !device.uid.hasPrefix("io.github.mk-manishkandel.VolumeControl.")
            && device.name != "VolumeControl"
            && !device.name.hasSuffix("Microphone")
            // A device not connected for more than 7 days is gone from
            // the list. One with no recorded lastSeen (remembered before
            // this was tracked) is kept until it connects again.
            && (device.lastSeen.map { Date().timeIntervalSince($0) <= Self.staleAfter } ?? true)
        }
            .sorted { rank(of: $0.uid, transport: $0.transport) < rank(of: $1.uid, transport: $1.transport) }
        return availableKnown + disconnected
    }

    /// Notes the devices currently available and the current output, and
    /// switches when the rules above say to. Returns the device switched to,
    /// or nil when no switch was needed. Call on every output change.
    @discardableResult
    public func noteDevices(_ available: [OutputDevice], currentUID: String?) -> OutputDevice? {
        remember(available)
        let availableUIDs = Set(available.map(\.uid))
        // On the first note, everything looks newly appeared. Treat the
        // first list as the baseline instead, or the app would switch away
        // from the output the person chose before it launched.
        let previous = previousAvailableUIDs.isEmpty ? availableUIDs : previousAvailableUIDs
        let target = targetDevice(available: available, currentUID: currentUID, previousAvailableUIDs: previous)
        previousAvailableUIDs = availableUIDs
        guard let target, settings.autoSwitchEnabled else { return nil }
        do throws(AudioDeviceError) {
            try switcher.setDefaultOutput(uid: target.uid)
            status = nil
            return target
        } catch {
            status = "Couldn't switch to \(target.name) (\(error.userMessage))"
            Self.logger.error("Couldn't switch output: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Turns auto-switching on or off and saves it.
    public func setAutoSwitch(_ enabled: Bool) {
        settings.autoSwitchEnabled = enabled
        settings.autoSwitchChosen = true
        store.save(settings)
    }

    /// Moves a device up the priority list. Devices not in the list yet are
    /// added at the end first, so moving them up is possible.
    public func moveUp(uid: String) {
        ensureListed(uid: uid)
        guard let index = settings.priorityUIDs.firstIndex(of: uid), index > 0 else { return }
        settings.priorityUIDs.swapAt(index, index - 1)
        store.save(settings)
    }

    public func moveDown(uid: String) {
        ensureListed(uid: uid)
        guard let index = settings.priorityUIDs.firstIndex(of: uid), index < settings.priorityUIDs.count - 1 else { return }
        settings.priorityUIDs.swapAt(index, index + 1)
        store.save(settings)
    }

    /// Removes a device from the list by hand. Only a disconnected device
    /// can be removed — a connected one is a real output and would
    /// reappear at once (and comes back if it is connected again later).
    public func remove(uid: String) {
        guard settings.knownDevices[uid] != nil || settings.priorityUIDs.contains(uid) else { return }
        settings.knownDevices.removeValue(forKey: uid)
        settings.priorityUIDs.removeAll { $0 == uid }
        store.save(settings)
    }

    // MARK: - Private

    private func remember(_ available: [OutputDevice]) {
        var changed = false
        let now = Date()
        for device in available {
            // Never remember the app's own private aggregates: each engine
            // start creates one with a fresh UUID, so remembering them made
            // the list grow by one device per start and never shrink.
            guard !device.uid.hasPrefix("io.github.mk-manishkandel.VolumeControl.") else { continue }
            guard device.name != "VolumeControl" else { continue }
            if var known = settings.knownDevices[device.uid] {
                // Refresh the last-seen date: this is how the 7-day rule
                // knows the device is still in use.
                known.lastSeen = now
                settings.knownDevices[device.uid] = known
            } else {
                settings.knownDevices[device.uid] = KnownDevice(device: device, lastSeen: now)
            }
            changed = true
        }
        // Drop devices not connected for more than 7 days: a borrowed
        // headset or a one-off display should not clutter the list
        // forever. Devices with no recorded lastSeen are kept — they were
        // remembered before this was tracked.
        let availableUIDs = Set(available.map(\.uid))
        let stale = settings.knownDevices.values.filter { device in
            !availableUIDs.contains(device.uid)
            && (device.lastSeen.map { now.timeIntervalSince($0) > Self.staleAfter } ?? false)
        }
        for device in stale {
            settings.knownDevices.removeValue(forKey: device.uid)
            settings.priorityUIDs.removeAll { $0 == device.uid }
            changed = true
        }
        if changed { store.save(settings) }
    }

    private func ensureListed(uid: String) {
        guard !settings.priorityUIDs.contains(uid) else { return }
        settings.priorityUIDs.append(uid)
        store.save(settings)
    }

    /// The device to switch to, or nil. Pure apart from the stored settings:
    /// the current output disappeared, or a higher-priority output appeared.
    private func targetDevice(available: [OutputDevice], currentUID: String?, previousAvailableUIDs: Set<String>) -> OutputDevice? {
        guard !available.isEmpty else { return nil }
        let sorted = available.sorted { rank(of: $0.uid, transport: $0.transport) < rank(of: $1.uid, transport: $1.transport) }
        guard let currentUID, let current = available.first(where: { $0.uid == currentUID }) else {
            // No current output, or it disappeared: take the best available.
            return sorted.first
        }
        let appeared = available.filter { !previousAvailableUIDs.contains($0.uid) }
        if let better = appeared.min(by: { rank(of: $0.uid, transport: $0.transport) < rank(of: $1.uid, transport: $1.transport) }),
           rank(of: better.uid, transport: better.transport) < rank(of: current.uid, transport: current.transport) {
            return better
        }
        return nil
    }

    /// Lower is higher priority. An explicit list position beats everything;
    /// unlisted devices rank by connection type, built-in speakers last.
    private func rank(of uid: String, transport: AudioTransport) -> Int {
        if let index = settings.priorityUIDs.firstIndex(of: uid) { return index }
        let base = settings.priorityUIDs.count
        switch transport {
        case .bluetooth: return base
        case .usb: return base + 1
        case .hdmi: return base + 2
        case .displayPort: return base + 3
        case .thunderbolt: return base + 4
        case .builtIn: return base + 5
        case .airPlay: return base + 6
        case .virtual: return base + 7
        case .aggregate: return base + 8
        case .other: return base + 9
        }
    }
}
