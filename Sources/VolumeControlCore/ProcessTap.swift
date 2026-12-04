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
