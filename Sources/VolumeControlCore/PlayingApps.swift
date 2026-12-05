import CoreAudio
import Foundation

/// A running app that could be added to the mixer.
public struct MixerCandidate: Identifiable, Equatable, Sendable {
    public let bundleID: String
    public let displayName: String
    public var id: String { bundleID }

    public init(bundleID: String, displayName: String) {
        self.bundleID = bundleID
        self.displayName = displayName
    }
}

/// One process Core Audio knows about, and whether it is playing sound now.
public struct AudioProcessInfo: Equatable, Sendable {
    public let pid: pid_t
    public let bundleID: String?
    public let isPlaying: Bool

    public init(pid: pid_t, bundleID: String?, isPlaying: Bool) {
        self.pid = pid
        self.bundleID = bundleID
        self.isPlaying = isPlaying
    }
}

/// Lists the processes Core Audio knows about.
public protocol AudioProcessListing {
    func audioProcesses() throws(AudioDeviceError) -> [AudioProcessInfo]
}

/// Which running apps are playing sound now, so the mixer can offer them
/// without the person having to add them one by one.
public enum PlayingApps {
    /// The apps in `runningApps` that are playing sound, in the same order,
    /// leaving out apps already in the mixer, excluded apps and this app.
    /// Sound from a helper process counts as its app's, using the same
    /// grouping as the mixer's taps (`AppProcessGrouper`).
    public static func suggestions(
        audioProcesses: [AudioProcessInfo],
        runningApps: [MixerCandidate],
        inMixer: Set<String>,
        excluded: Set<String>,
        ownBundleID: String?
    ) -> [MixerCandidate] {
        let candidates = runningApps.filter { app in
            app.bundleID != ownBundleID && !inMixer.contains(app.bundleID) && !excluded.contains(app.bundleID)
        }
        let playing = audioProcesses
            .filter(\.isPlaying)
            .map { DiscoveredProcess(pid: $0.pid, bundleIdentifier: $0.bundleID) }
        let groups = AppProcessGrouper.assign(candidates.map(\.bundleID), in: playing)
        return candidates.filter { !(groups[$0.bundleID] ?? []).isEmpty }
    }
}

extension DiscoveredProcess {
    /// The processes the mixer may tap: the apps AppKit lists, plus every
    /// process Core Audio knows as an audio client. AppKit misses many
    /// helper processes — Chrome plays its sound from an audio-service
    /// helper that `NSRunningApplication` doesn't return — so tapping only
    /// what AppKit lists left those apps' sound untouched. Each process ID
    /// appears once, AppKit's first.
    public static func merging(workspace: [DiscoveredProcess], audio: [AudioProcessInfo]) -> [DiscoveredProcess] {
        var seen = Set(workspace.map(\.pid))
        var merged = workspace
        for process in audio {
            guard let bundleID = process.bundleID, !seen.contains(process.pid) else { continue }
            seen.insert(process.pid)
            merged.append(DiscoveredProcess(pid: process.pid, bundleIdentifier: bundleID))
        }
        return merged
    }
}

/// The "Playing now" list as it changes between refreshes. An app stays
/// listed through a short pause (a gap between tracks, a quiet moment), and
/// for as long as its slider is being dragged, so a row never disappears
/// under the pointer. Rows keep their place; new apps join at the end.
public struct PlayingAppsList: Equatable, Sendable {
    /// How many refreshes in a row an app may be silent and stay listed.
    public static let graceRefreshes = 3

    public let apps: [MixerCandidate]
    /// Refreshes in a row each listed app has been silent.
    private let silentRefreshes: [String: Int]

    public init() {
        self.init(apps: [], silentRefreshes: [:])
    }

    private init(apps: [MixerCandidate], silentRefreshes: [String: Int]) {
        self.apps = apps
        self.silentRefreshes = silentRefreshes
    }

    /// The list after a refresh. `current` is what is playing now (from
    /// `PlayingApps.suggestions`), `held` the apps whose slider is being
    /// dragged, and `removed` apps that must go at once: added to the mixer,
    /// excluded, or this app.
    public func updated(with current: [MixerCandidate], held: Set<String>, removed: Set<String>) -> PlayingAppsList {
        let playingNow = Set(current.map(\.bundleID))
        var kept: [MixerCandidate] = []
        var silent: [String: Int] = [:]
        for app in apps where !removed.contains(app.bundleID) {
            let count = playingNow.contains(app.bundleID) || held.contains(app.bundleID)
                ? 0
                : (silentRefreshes[app.bundleID] ?? 0) + 1
            guard count <= Self.graceRefreshes else { continue }
            kept.append(app)
            silent[app.bundleID] = count
        }
        let keptIDs = Set(kept.map(\.bundleID))
        for app in current where !keptIDs.contains(app.bundleID) && !removed.contains(app.bundleID) {
            kept.append(app)
            silent[app.bundleID] = 0
        }
        return PlayingAppsList(apps: kept, silentRefreshes: silent)
    }
}

/// Reads Core Audio's list of audio processes, with each one's process ID,
/// bundle ID and whether it is sending sound to an output right now.
public struct CoreAudioProcessListing: AudioProcessListing {
    public init() {}

    public func audioProcesses() throws(AudioDeviceError) -> [AudioProcessInfo] {
        try Self.processObjects().compactMap { object in
            // A process can quit between the list and these reads; skip it.
            guard let pid: pid_t = try? Self.read(kAudioProcessPropertyPID, of: object) else { return nil }
            let running: UInt32 = (try? Self.read(kAudioProcessPropertyIsRunningOutput, of: object)) ?? 0
            return AudioProcessInfo(pid: pid, bundleID: Self.bundleID(of: object), isPlaying: running != 0)
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func processObjects() throws(AudioDeviceError) -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size)
        guard status == noErr else { throw .coreAudio(status: status, while: "listing the apps playing sound") }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var objects = [AudioObjectID](repeating: kAudioObjectUnknown, count: count)
        status = objects.withUnsafeMutableBufferPointer { buffer in
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, buffer.baseAddress!)
        }
        guard status == noErr else { throw .coreAudio(status: status, while: "listing the apps playing sound") }
        // A process can quit between the two calls: count only what was filled.
        let filled = min(count, Int(size) / MemoryLayout<AudioObjectID>.size)
        return Array(objects.prefix(filled))
    }

    private static func read<Value>(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) throws(AudioDeviceError) -> Value {
        var address = address(selector)
        var size = UInt32(MemoryLayout<Value>.size)
        let pointer = UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<Value>.size, alignment: MemoryLayout<Value>.alignment)
        defer { pointer.deallocate() }
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        guard status == noErr else { throw .coreAudio(status: status, while: "reading an audio process") }
        return pointer.load(as: Value.self)
    }

    private static func bundleID(of object: AudioObjectID) -> String? {
        var address = address(kAudioProcessPropertyBundleID)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        let bundleID = value.takeRetainedValue() as String
        return bundleID.isEmpty ? nil : bundleID
    }
}
