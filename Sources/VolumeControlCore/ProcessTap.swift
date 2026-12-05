import CoreAudio
import Foundation

/// One running process, as the app layer sees it. The mixer only needs the
/// process ID and the bundle ID; the app layer finds both (see
/// `RunningAppDiscovery` in the app target).
public struct DiscoveredProcess: Sendable, Equatable {
    public let pid: pid_t
    public let bundleIdentifier: String?

    public init(pid: pid_t, bundleIdentifier: String?) {
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
    }
}

/// Groups a process with the app it belongs to, so one tap covers an app and
/// its audio helper processes.
///
/// Browsers and media apps play sound from helper processes, not from the
/// app process itself: Chrome's audio helper shares Chrome's bundle-ID
/// prefix, Safari's sound comes from WebKit processes, and so on. Tapping
/// only the main process would leave those apps at master volume, so the
/// mixer taps the whole group. There is no per-tab volume: taps are per
/// process, and a browser mixes its tabs in one helper process.
public enum AppProcessGrouper {
    /// Helper bundle IDs that belong to an app but don't share its prefix.
    /// Safari's audio comes from WebKit processes; most other apps' helpers
    /// share their bundle-ID prefix and need no entry here.
    public static let helperBundlePrefixes: [String: [String]] = [
        "com.apple.Safari": ["com.apple.WebKit"],
    ]

    /// The helper bundle IDs to look up for an app, in addition to processes
    /// whose bundle ID is the app's own or starts with it plus a dot.
    public static func helperBundleIDs(for bundleID: String) -> [String] {
        var ids = [bundleID + ".helper", bundleID + ".Helper"]
        ids.append(contentsOf: helperBundlePrefixes[bundleID] ?? [])
        return ids
    }

    /// Splits the processes between the apps in `bundleIDs`, giving each
    /// process to one app only, so no process is tapped twice (it would play
    /// twice). A process goes to the app it matches most specifically: its
    /// own bundle ID, then the longest bundle-ID prefix (so
    /// `com.foo.bar.helper` goes to `com.foo.bar`, not `com.foo`), and only
    /// then a known helper rule such as Safari's WebKit processes. Apps with
    /// no running processes are left out.
    ///
    /// WebKit processes are shared by every app that shows web pages, so
    /// Safari's group can include another app's web content. Taps are per
    /// process, so that can't be split further.
    public static func assign(_ bundleIDs: [String], in processes: [DiscoveredProcess]) -> [String: [pid_t]] {
        var groups: [String: [pid_t]] = [:]
        for process in processes {
            guard let id = process.bundleIdentifier, let owner = bestOwner(of: id, among: bundleIDs) else { continue }
            groups[owner, default: []].append(process.pid)
        }
        return groups
    }

    /// The app in `bundleIDs` that a process with bundle ID `id` belongs to,
    /// or nil. Lower scores are more specific.
    private static func bestOwner(of id: String, among bundleIDs: [String]) -> String? {
        let scored: [(owner: String, score: Int)] = bundleIDs.compactMap { bundleID in
            if id == bundleID { return (bundleID, 0) }
            // A longer prefix is a closer match, so it scores lower.
            if id.hasPrefix(bundleID + ".") { return (bundleID, 1_000 - bundleID.count) }
            for prefix in helperBundlePrefixes[bundleID] ?? [] where id == prefix || id.hasPrefix(prefix + ".") {
                return (bundleID, 10_000)
            }
            return nil
        }
        return scored.min { $0.score < $1.score }?.owner
    }

    /// The process IDs in `processes` that belong to the app with this bundle
    /// ID: the app process itself, helpers sharing its bundle-ID prefix
    /// (e.g. `com.google.Chrome.helper` belongs to `com.google.Chrome`),
    /// and the known helpers in `helperBundlePrefixes` (e.g. Safari's
    /// `com.apple.WebKit.WebContent`).
    public static func processIDs(for bundleID: String, in processes: [DiscoveredProcess]) -> [pid_t] {
        processes.compactMap { process in
            guard let id = process.bundleIdentifier else { return nil }
            if id == bundleID || id.hasPrefix(bundleID + ".") { return process.pid }
            for prefix in helperBundlePrefixes[bundleID] ?? [] {
                if id == prefix || id.hasPrefix(prefix + ".") { return process.pid }
            }
            return nil
        }
    }
}

/// Turns a Unix process ID into the Core Audio process object a tap needs.
/// The same call is used by the master engine for its own process.
public enum CoreAudioProcessTranslator {
    public static func processObjectID(forPID pid: pid_t) throws(AudioDeviceError) -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid = pid
        var processID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address,
            UInt32(MemoryLayout<pid_t>.size), &pid, &size, &processID
        )
        guard status == noErr else { throw .engine(status: status, while: "finding an app's audio process") }
        guard processID != kAudioObjectUnknown else {
            throw .engine(status: kAudioHardwareBadObjectError, while: "finding an app's audio process")
        }
        return processID
    }
}
