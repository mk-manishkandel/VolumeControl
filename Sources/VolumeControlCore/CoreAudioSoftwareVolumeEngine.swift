import CoreAudio
import Dispatch
import Foundation
import os

/// Software volume with a Core Audio process tap:
///
/// 1. A tap captures all system sound (except this app's) and mutes the original.
/// 2. A private aggregate device pairs the tap (input) with the real output (output).
/// 3. An IO callback copies tap → output, scaled by the gain.
///
/// If this app quits or crashes, macOS removes the tap and sound plays normally again.
@MainActor
public final class CoreAudioSoftwareVolumeEngine: SoftwareVolumeEngine {
    private struct Running {
        let tapID: AudioObjectID
        let aggregateID: AudioObjectID
        let ioProcID: AudioDeviceIOProcID
    }

    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "engine")

    private let gainStore = GainStore()
    private let effects: AudioEffects
    private let ioQueue = DispatchQueue(label: "VolumeControl.audio", qos: .userInteractive)
    private var running: Running?
    /// Processes with their own per-app tap, left out of the global tap so
    /// they don't play twice. Applied the next time the tap is created.
    private var excludedProcesses: [AudioObjectID] = []

    /// `effects` is shared with the per-app engine, so night mode applies
    /// to mixed apps too.
    public init(effects: AudioEffects = AudioEffects()) {
        self.effects = effects
    }

    public func setGain(_ gain: Float) {
        gainStore.set(gain)
    }

    public func setExcludedProcesses(_ processIDs: [AudioObjectID]) {
        excludedProcesses = processIDs
    }

    public func start(outputUID: String) throws(AudioDeviceError) {
        stop()
        let tap = try createTap()
        do throws(AudioDeviceError) {
            let aggregateID = try Self.createAggregate(outputUID: outputUID, tapUID: tap.uid)
            do throws(AudioDeviceError) {
                let ioProcID = try startIO(on: aggregateID)
                running = Running(tapID: tap.id, aggregateID: aggregateID, ioProcID: ioProcID)
            } catch {
                Self.destroyAggregate(aggregateID)
                throw error
            }
        } catch {
            Self.destroyTap(tap.id)
            throw error
        }
    }

    public func stop() {
        guard let running else { return }
        self.running = nil
        Self.check(AudioDeviceStop(running.aggregateID, running.ioProcID), "stopping audio")
        Self.check(AudioDeviceDestroyIOProcID(running.aggregateID, running.ioProcID), "removing the audio callback")
        Self.destroyAggregate(running.aggregateID)
        Self.destroyTap(running.tapID)
    }

    // MARK: - Tap

    /// The global tap, excluding this app and any processes with their own
    /// per-app tap. Instance method because the exclusion list is state.
    private func createTap() throws(AudioDeviceError) -> (id: AudioObjectID, uid: String) {
        let ownProcess = try Self.ownProcessObjectID()
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [ownProcess] + excludedProcesses)
        description.name = "VolumeControl"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped

        var tapID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw .engine(status: status, while: "creating the audio tap") }
        return (tapID, description.uuid.uuidString)
    }

    /// This app must be left out of the tap, or its own output would be tapped again.
    private static func ownProcessObjectID() throws(AudioDeviceError) -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid = getpid()
        var processID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address,
            UInt32(MemoryLayout<pid_t>.size), &pid, &size, &processID
        )
        guard status == noErr else { throw .engine(status: status, while: "finding this app's audio process") }
        guard processID != kAudioObjectUnknown else {
            throw .engine(status: kAudioHardwareBadObjectError, while: "finding this app's audio process")
        }
        return processID
    }

    private static func destroyTap(_ id: AudioObjectID) {
        check(AudioHardwareDestroyProcessTap(id), "removing the audio tap")
    }

    // MARK: - Aggregate device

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
        guard status == noErr else { throw .engine(status: status, while: "creating the audio device") }
        return aggregateID
    }

    private static func destroyAggregate(_ id: AudioObjectID) {
        check(AudioHardwareDestroyAggregateDevice(id), "removing the audio device")
    }

    // MARK: - Audio callback

    /// Signature of `AudioDeviceIOBlock`, marked `@Sendable` because it runs on the audio thread.
    typealias AudioThreadIOBlock = @Sendable (
        UnsafePointer<AudioTimeStamp>, UnsafePointer<AudioBufferList>, UnsafePointer<AudioTimeStamp>,
        UnsafeMutablePointer<AudioBufferList>, UnsafePointer<AudioTimeStamp>
    ) -> Void

    /// The callback Core Audio runs for every audio buffer, on its own audio thread.
    /// `nonisolated` keeps it from being tied to the main thread: Swift checks that at run
    /// time and stops the app if the callback runs anywhere else.
    nonisolated static func makeIOBlock(
        gainStore: GainStore,
        effects: AudioEffects,
        sampleRate: Double
    ) -> AudioThreadIOBlock {
        let ramp = GainRamp(store: gainStore, effects: effects, sampleRate: sampleRate)
        return { _, input, _, output, _ in
            ramp.process(input: input, output: output)
        }
    }

    private func startIO(on aggregateID: AudioObjectID) throws(AudioDeviceError) -> AudioDeviceIOProcID {
        var procID: AudioDeviceIOProcID?
        var status = AudioDeviceCreateIOProcIDWithBlock(
            &procID, aggregateID, ioQueue,
            Self.makeIOBlock(gainStore: gainStore, effects: effects, sampleRate: Self.sampleRate(of: aggregateID))
        )
        guard status == noErr, let procID else {
            throw .engine(status: status, while: "adding the audio callback")
        }

        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else {
            Self.check(AudioDeviceDestroyIOProcID(aggregateID, procID), "removing the audio callback")
            throw .engine(status: status, while: "starting audio")
        }
        return procID
    }

    /// The device's sample rate, which night mode's timing depends on.
    /// 48 kHz, the usual rate for TVs and displays, if it can't be read.
    static func sampleRate(of deviceID: AudioObjectID) -> Double {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &rate)
        guard status == noErr, rate > 0 else {
            logger.error("Couldn't read the sample rate (\(status)), assuming 48 kHz")
            return 48_000
        }
        return rate
    }

    /// Clean-up steps can't be retried, but their failures are logged rather than ignored.
    private static func check(_ status: OSStatus, _ step: String) {
        guard status != noErr else { return }
        logger.error("Core Audio error \(status) while \(step, privacy: .public)")
    }
}

/// Audio-thread state: the gain used for the last buffer, so each buffer ramps smoothly
/// from the previous gain to the new one, and night mode's compressor. Only the
/// audio thread touches `lastGain` and `compressor`.
private final class GainRamp: @unchecked Sendable {
    private let store: GainStore
    private let effects: AudioEffects
    private let compressor: NightModeCompressor
    private var lastGain: Float

    init(store: GainStore, effects: AudioEffects, sampleRate: Double) {
        self.store = store
        self.effects = effects
        compressor = NightModeCompressor(sampleRate: sampleRate)
        lastGain = store.gain
    }

    func process(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let target = store.gain
        let inputList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputList = UnsafeMutableAudioBufferListPointer(output)
        let nightMode = effects.nightMode
        if nightMode || compressor.isActive {
            // Compress the sound as it is, then apply the volume, so night
            // mode sounds the same at every volume level. Also runs while
            // night mode fades out after being switched off.
            GainProcessor.process(input: inputList, output: outputList, startGain: 1, endGain: 1)
            compressor.process(outputList, enabled: nightMode)
            GainProcessor.applyGain(to: outputList, startGain: lastGain, endGain: target)
        } else {
            GainProcessor.process(input: inputList, output: outputList, startGain: lastGain, endGain: target)
        }
        lastGain = target
    }
}
