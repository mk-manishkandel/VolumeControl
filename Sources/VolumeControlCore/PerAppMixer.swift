import CoreAudio
import Observation
import os

/// The per-app volume mixer: a slider and mute per app, remembered per app.
///
/// Opt-in per app, and off by default — an app that isn't in the mixer
/// plays through the master volume only, exactly as before. A tapped app's
/// gain is a fraction of the master gain, so per-app volumes can never make
/// sound louder than the master level, and the master cap still applies.
///
/// Why a tap can fail, and what happens then: an app that hasn't played
/// sound yet has no Core Audio process object, and some apps (notably
/// DAWs and calling apps) break under a tap — their echo cancellation stops
/// working. A failed tap is logged, the app is left untapped at master
/// volume, and `status` explains it in the menu. Excluded apps are never
/// tapped at all.
@MainActor
@Observable
public final class PerAppMixer {
    public private(set) var apps: [AppVolume] = []
    /// A readable note when a tap failed, or nil when the mixer is working.
    public private(set) var status: String?
    /// The process IDs of the apps currently tapped. The master engine must
    /// exclude these from its global tap, or those apps would play twice.
    public private(set) var tappedProcessIDs: [pid_t] = []

    /// Called whenever the tapped processes change, so the master engine can
    /// rebuild its tap excluding them. Set by the app target.
    public var onTappedProcessesChange: (([pid_t]) -> Void)?

    private let engine: any PerAppVolumeEngine
    private let store: any AppVolumeStore
    private let translatePID: (pid_t) throws(AudioDeviceError) -> AudioObjectID
    private var outputUID: String?
    /// The master volume's gain, including its mute and cap. Mixed apps are left
    /// out of the master tap, so their gain must include it here, or they would
    /// ignore the master slider, mute and cap.
    private var masterGain: Float = 1
    private var runningProcesses: [DiscoveredProcess] = []
    /// The apps whose tap failed last time, so a failure is logged once, not
    /// on every periodic refresh.
    private var lastFailures: Set<String> = []
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "per-app")

    /// `translatePID` turns a process ID into the Core Audio process object
    /// a tap needs. It is a parameter (rather than a direct call) so tests
    /// can pass a fake instead of talking to Core Audio.
    public init(
        engine: any PerAppVolumeEngine,
        store: any AppVolumeStore = InMemoryAppVolumeStore(),
        translatePID: @escaping (pid_t) throws(AudioDeviceError) -> AudioObjectID = { try CoreAudioProcessTranslator.processObjectID(forPID: $0) }
    ) {
        self.engine = engine
        self.store = store
        self.translatePID = translatePID
        // Each app once: damaged saved data could list one twice.
        var seen = Set<String>()
        self.apps = store.apps().filter { seen.insert($0.bundleID).inserted }
    }

    /// Whether any app is mixed separately right now.
    public var isActive: Bool {
        apps.contains { $0.isEnabled }
    }

    public var excludedBundleIDs: Set<String> {
        store.excludedBundleIDs()
    }

    // MARK: - App list

    /// Adds an app to the mixer, at full volume unless told otherwise.
    /// Ignored when the app is already there or is excluded. The level and
    /// mute are set before its tap starts, so an app added muted never
    /// plays at full volume first.
    public func addApp(bundleID: String, displayName: String, level: Double = 1, isMuted: Bool = false) {
        guard !apps.contains(where: { $0.bundleID == bundleID }) else { return }
        guard !store.excludedBundleIDs().contains(bundleID) else { return }
        apps.append(AppVolume(bundleID: bundleID, displayName: displayName, level: level, isMuted: isMuted))
        save()
        rebuild()
    }

    public func removeApp(bundleID: String) {
        apps.removeAll { $0.bundleID == bundleID }
        save()
        rebuild()
    }

    /// Never tap this app, and remove it from the mixer if it is there.
    /// For DAWs and calling apps, whose echo cancellation breaks under a tap.
    public func excludeApp(bundleID: String) {
        store.setExcluded(bundleID, isExcluded: true)
        apps.removeAll { $0.bundleID == bundleID }
        save()
        rebuild()
    }

    public func unexcludeApp(bundleID: String) {
        store.setExcluded(bundleID, isExcluded: false)
    }

    // MARK: - Levels

    public func setLevel(_ level: Double, forBundleID bundleID: String) {
        updateApp(bundleID) { AppVolume(bundleID: $0.bundleID, displayName: $0.displayName, level: level, isMuted: false, isEnabled: $0.isEnabled) }
        engine.setGain(gain(for: bundleID), forBundleID: bundleID)
    }

    /// Moves an app's level by whole steps (positive is up), as scrolling
    /// over its slider does, snapping to the step grid. Unmutes, like
    /// moving the slider.
    public func nudgeLevel(steps: Int, stepCount: Int, forBundleID bundleID: String) {
        guard steps != 0, stepCount > 0, let app = apps.first(where: { $0.bundleID == bundleID }) else { return }
        let grid = Double(stepCount)
        let level = ((app.level * grid).rounded() + Double(steps)) / grid
        setLevel(min(max(level, 0), 1), forBundleID: bundleID)
    }

    public func setMuted(_ muted: Bool, forBundleID bundleID: String) {
        updateApp(bundleID) { AppVolume(bundleID: $0.bundleID, displayName: $0.displayName, level: $0.level, isMuted: muted, isEnabled: $0.isEnabled) }
        engine.setGain(gain(for: bundleID), forBundleID: bundleID)
    }

    /// Turns separate mixing on or off for one app. Off means the app plays
    /// through the master volume only; its level is kept for later.
    public func setEnabled(_ enabled: Bool, forBundleID bundleID: String) {
        updateApp(bundleID) { AppVolume(bundleID: $0.bundleID, displayName: $0.displayName, level: $0.level, isMuted: $0.isMuted, isEnabled: enabled) }
        rebuild()
    }

    /// Called whenever the master gain changes (level, mute, cap, or software
    /// volume starting or stopping). Updates every mixed app's tap at once.
    public func setMasterGain(_ gain: Float) {
        let clamped = gain.isNaN ? 0 : min(max(gain, 0), 1)
        guard clamped != masterGain else { return }
        masterGain = clamped
        for app in apps where app.isEnabled {
            engine.setGain(self.gain(for: app.bundleID), forBundleID: app.bundleID)
        }
    }

    // MARK: - Output and processes

    /// Called when the sound output changes: taps run only while software
    /// volume is running for a device, and are rebuilt for a new device.
    public func updateOutput(uid: String?) {
        outputUID = uid
        rebuild()
    }

    /// Called with the processes currently running, e.g. when the menu opens.
    /// An app that relaunched gets new process IDs, so its tap is rebuilt.
    public func refreshRunningProcesses(_ processes: [DiscoveredProcess]) {
        runningProcesses = processes
        rebuild()
    }

    /// Tears every tap down and builds them again, for after the Mac wakes,
    /// when Core Audio may have reset devices and taps.
    public func restart() {
        engine.stop()
        rebuild()
    }

    public func shutdown() {
        engine.stop()
        tappedProcessIDs = []
    }

    // MARK: - Private

    /// The gain sent to the engine for one app: 0 when muted or off, else the
    /// app's own gain times the master gain, so it is never above the master.
    private func gain(for bundleID: String) -> Float {
        guard let app = apps.first(where: { $0.bundleID == bundleID }), app.isEnabled, !app.isMuted else { return 0 }
        return VolumeCurve.gain(for: app.level) * masterGain
    }

    private func updateApp(_ bundleID: String, _ change: (AppVolume) -> AppVolume) {
        guard let index = apps.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        apps[index] = change(apps[index])
        save()
    }

    private func save() {
        store.save(apps)
    }

    /// Builds the tap requests for the enabled apps that are actually running,
    /// and tells the master engine which processes are tapped.
    private func rebuild() {
        guard let outputUID else {
            engine.stop()
            setTappedProcesses([])
            return
        }
        var requests: [PerAppTapRequest] = []
        var tapped: [pid_t] = []
        var failures: [String] = []
        var failedIDs: Set<String> = []
        let enabled = apps.filter(\.isEnabled)
        let groups = AppProcessGrouper.assign(enabled.map(\.bundleID), in: runningProcesses)
        for app in enabled {
            guard let pids = groups[app.bundleID], !pids.isEmpty else { continue }
            do throws(AudioDeviceError) {
                // Explicit loop, not map: a throwing closure passed to map
                // loses the typed AudioDeviceError and the compiler rejects it.
                var objectIDs: [AudioObjectID] = []
                for pid in pids {
                    objectIDs.append(try translatePID(pid))
                }
                requests.append(PerAppTapRequest(bundleID: app.bundleID, processObjectIDs: objectIDs, gain: gain(for: app.bundleID)))
                tapped.append(contentsOf: pids)
            } catch {
                failures.append(app.displayName)
                failedIDs.insert(app.bundleID)
                if !lastFailures.contains(app.bundleID) {
                    Self.logger.error("Couldn't tap \(app.displayName, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        lastFailures = failedIDs
        do throws(AudioDeviceError) {
            try engine.rebuild(taps: requests, outputUID: outputUID)
            status = failures.isEmpty ? nil : "Couldn't control \(failures.joined(separator: ", ")) separately — they play at master volume."
            setTappedProcesses(tapped)
        } catch {
            // The master volume still works; only the per-app taps are down.
            // Stop any half-built taps and exclude nothing from the master
            // tap, or the failed apps would go silent instead of playing
            // at master volume.
            engine.stop()
            setTappedProcesses([])
            status = "Per-app volume couldn't start (\(error.userMessage)) — apps play at master volume."
            Self.logger.error("Couldn't rebuild per-app taps: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func setTappedProcesses(_ pids: [pid_t]) {
        guard pids != tappedProcessIDs else { return }
        tappedProcessIDs = pids
        onTappedProcessesChange?(pids)
    }
}
