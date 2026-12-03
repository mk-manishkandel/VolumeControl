import CoreAudio
import Dispatch

/// Calls back on the main thread when the default output or the device list changes.
@MainActor
public final class CoreAudioOutputChangeNotifier: OutputChangeNotifying {
    private static let watchedSelectors: [AudioObjectPropertySelector] = [
        kAudioHardwarePropertyDefaultOutputDevice,
        kAudioHardwarePropertyDevices,
    ]

    /// Core Audio needs the same block back to remove a listener.
    private var listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    public init() {}

    public func start(onChange: @escaping @MainActor () -> Void) throws(AudioDeviceError) {
        stop()
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            MainActor.assumeIsolated { onChange() }
        }
        for selector in Self.watchedSelectors {
            var address = Self.systemAddress(selector)
            let status = AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block
            )
            guard status == noErr else {
                stop()
                throw .coreAudio(status: status, while: "listening for output changes")
            }
            listeners.append((address, block))
        }
    }

    public func stop() {
        for (address, block) in listeners {
            var address = address
            // Removal only fails if the listener is already gone, which is the goal.
            _ = AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block
            )
        }
        listeners = []
    }

    private static func systemAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }
}
