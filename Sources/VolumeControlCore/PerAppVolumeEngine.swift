import CoreAudio
import Dispatch
import Foundation
import os

/// One app's tap: the processes to tap and the gain to apply to them.
/// The gain is a fraction of the master volume, never above 1.
public struct PerAppTapRequest: Sendable, Equatable {
    public let bundleID: String
    public let processObjectIDs: [AudioObjectID]
    public let gain: Float

    public init(bundleID: String, processObjectIDs: [AudioObjectID], gain: Float) {
        self.bundleID = bundleID
        self.processObjectIDs = processObjectIDs
        self.gain = min(max(gain, 0), 1)
    }
}

/// Runs one Core Audio tap per app in the mixer.
///
/// Each tap captures only its app's processes, muted while tapped, and a
/// private aggregate device sends that app's sound on to the real output,
/// scaled by the app's gain. The master tap must exclude these processes,
/// or the app would play twice — once through the master tap and once
/// through its own. That exclusion is the master controller's job, via
/// `SoftwareVolumeController.setExcludedProcesses`.
@MainActor
public protocol PerAppVolumeEngine: AnyObject {
    /// Starts taps for the requested apps, stops taps for apps no longer
    /// requested, and updates the gain of taps already running. Safe to call
    /// with an empty list or when not running.
    func rebuild(taps: [PerAppTapRequest], outputUID: String) throws(AudioDeviceError)
    /// Changes one app's gain without rebuilding its tap.
    func setGain(_ gain: Float, forBundleID bundleID: String)
    /// Stops every tap and lets sound go straight to the device again.
    func stop()
}

/// The Core Audio implementation: one tap + one private aggregate device +
/// one audio callback per app, mirroring `CoreAudioSoftwareVolumeEngine`.
@MainActor
public final class CoreAudioPerAppVolumeEngine: PerAppVolumeEngine {
    private struct RunningTap {
        let tapID: AudioObjectID
        let aggregateID: AudioObjectID
        let ioProcID: AudioDeviceIOProcID
        let gainStore: GainStore
        let processObjectIDs: [AudioObjectID]
        let outputUID: String
        /// Each tap has its own queue, so one app's audio callback never
        /// waits for another app's.
        let ioQueue: DispatchQueue
    }

    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "per-app")

    private var running: [String: RunningTap] = [:]
    private let effects: AudioEffects

    /// `effects` is the master engine's, so night mode applies to mixed apps too.
    public init(effects: AudioEffects = AudioEffects()) {
        self.effects = effects
    }

    public func rebuild(taps: [PerAppTapRequest], outputUID: String) throws(AudioDeviceError) {
        let current = running.mapValues { PerAppTapPlan.RunningTap(processObjectIDs: $0.processObjectIDs, outputUID: $0.outputUID) }
        for bundleID in PerAppTapPlan.tapsToStop(running: current, wanted: taps, outputUID: outputUID) {
            stopTap(for: bundleID)
        }
        for request in PerAppTapPlan.uniqueRequests(taps) {
            if let tap = running[request.bundleID] {
                tap.gainStore.set(request.gain)
            } else {
                running[request.bundleID] = try startTap(request, outputUID: outputUID)
            }
        }
    }

    public func setGain(_ gain: Float, forBundleID bundleID: String) {
        running[bundleID]?.gainStore.set(min(max(gain, 0), 1))
    }

    public func stop() {
        for bundleID in running.keys { stopTap(for: bundleID) }
    }

    // MARK: - One tap

    private func startTap(_ request: PerAppTapRequest, outputUID: String) throws(AudioDeviceError) -> RunningTap {
        let gainStore = GainStore()
        gainStore.set(request.gain)
        let tap = try Self.createTap(for: request)
        do throws(AudioDeviceError) {
            let aggregateID = try Self.createAggregate(outputUID: outputUID, tapUID: tap.uid)
            do throws(AudioDeviceError) {
                let ioQueue = DispatchQueue(label: "VolumeControl.per-app-audio.\(request.bundleID)", qos: .userInteractive)
                let ioProcID = try startIO(on: aggregateID, queue: ioQueue, gainStore: gainStore)
                return RunningTap(
                    tapID: tap.id, aggregateID: aggregateID, ioProcID: ioProcID, gainStore: gainStore,
                    processObjectIDs: request.processObjectIDs, outputUID: outputUID, ioQueue: ioQueue
                )
            } catch {
                Self.destroyAggregate(aggregateID)
                throw error
            }
        } catch {
            Self.destroyTap(tap.id)
            throw error
        }
    }

    private func stopTap(for bundleID: String) {
        guard let tap = running.removeValue(forKey: bundleID) else { return }
        Self.check(AudioDeviceStop(tap.aggregateID, tap.ioProcID), "stopping per-app audio")
        Self.check(AudioDeviceDestroyIOProcID(tap.aggregateID, tap.ioProcID), "removing the per-app audio callback")
        Self.destroyAggregate(tap.aggregateID)
        Self.destroyTap(tap.tapID)
    }

    /// A tap on just this app's processes, muted while tapped so the original
    /// sound doesn't also reach the output.
    private static func createTap(for request: PerAppTapRequest) throws(AudioDeviceError) -> (id: AudioObjectID, uid: String) {
        let description = CATapDescription(stereoMixdownOfProcesses: request.processObjectIDs)
        description.name = "VolumeControl — \(request.bundleID)"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped

        var tapID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw .engine(status: status, while: "creating the audio tap for \(request.bundleID)") }
        return (tapID, description.uuid.uuidString)
    }

    /// A private aggregate device pairing the tap (input) with the real output.
    private static func createAggregate(outputUID: String, tapUID: String) throws(AudioDeviceError) -> AudioObjectID {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "VolumeControl",
            kAudioAggregateDeviceUIDKey: "io.github.mk-manishkandel.VolumeControl.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: tapUID,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        var aggregateID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &aggregateID)
        guard status == noErr else { throw .engine(status: status, while: "creating the per-app audio device") }
        return aggregateID
    }

    private static func destroyTap(_ id: AudioObjectID) {
        check(AudioHardwareDestroyProcessTap(id), "removing the per-app audio tap")
    }

    private static func destroyAggregate(_ id: AudioObjectID) {
        check(AudioHardwareDestroyAggregateDevice(id), "removing the per-app audio device")
    }

    private func startIO(on aggregateID: AudioObjectID, queue: DispatchQueue, gainStore: GainStore) throws(AudioDeviceError) -> AudioDeviceIOProcID {
        var procID: AudioDeviceIOProcID?
        let block = CoreAudioSoftwareVolumeEngine.makeIOBlock(
            gainStore: gainStore, effects: effects,
            sampleRate: CoreAudioSoftwareVolumeEngine.sampleRate(of: aggregateID)
        )
        var status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue, block)
        guard status == noErr, let procID else {
            throw .engine(status: status, while: "adding the per-app audio callback")
        }

        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else {
            Self.check(AudioDeviceDestroyIOProcID(aggregateID, procID), "removing the per-app audio callback")
            throw .engine(status: status, while: "starting per-app audio")
        }
        return procID
    }

    /// Clean-up steps can't be retried, but their failures are logged rather than ignored.
    private static func check(_ status: OSStatus, _ step: String) {
        guard status != noErr else { return }
        logger.error("Core Audio error \(status) while \(step, privacy: .public)")
    }
}
