import AppKit
import ApplicationServices
import Observation
import os

/// Catches the keyboard volume keys before macOS acts on them.
///
/// Needs Accessibility permission. Until it is granted, the interceptor checks again
/// every couple of seconds and starts as soon as it can.
@MainActor
@Observable
public final class MediaKeyInterceptor {
    /// Decides what to do with a key: return true to act on it here and hide it from
    /// macOS, false to let macOS handle it. `fine` is true when Shift+Option are held.
    public typealias Handler = @MainActor (MediaKeyEvent, _ fine: Bool) -> Bool

    /// True once the keys are being caught.
    public private(set) var isActive = false
    /// True while Accessibility permission is missing.
    public private(set) var needsAccessibility = false

    private static let systemDefinedEventType: UInt32 = 14 // NX_SYSDEFINED
    private static let permissionRetryInterval: TimeInterval = 2
    private static let logger = Logger(subsystem: "io.github.mk-manishkandel.VolumeControl", category: "keys")
    /// Value of `kAXTrustedCheckOptionPrompt`, which Swift 6 can't read safely as a global.
    /// Asks macOS to show the Accessibility permission prompt.
    private static let accessibilityPromptKey = "AXTrustedCheckOptionPrompt"

    private let handler: Handler
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var runLoopSource: CFRunLoopSource?
    @ObservationIgnored private var retryTimer: Timer?
    /// Keeps each key's press and release going to the same place.
    @ObservationIgnored private var pairing = MediaKeyPairing()

    public init(handler: @escaping Handler) {
        self.handler = handler
    }

    public func start() {
        guard tap == nil else { return }
        guard AXIsProcessTrustedWithOptions([Self.accessibilityPromptKey: true] as CFDictionary) else {
            Self.logger.notice("Accessibility not allowed yet; waiting for it")
            needsAccessibility = true
            scheduleRetry()
            return
        }
        needsAccessibility = false
        createTap()
    }

    public func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
        runLoopSource = nil
        pairing = MediaKeyPairing()
        isActive = false
    }

    private func scheduleRetry() {
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: Self.permissionRetryInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, AXIsProcessTrusted() else { return }
                Self.logger.notice("Accessibility allowed")
                self.retryTimer?.invalidate()
                self.retryTimer = nil
                self.needsAccessibility = false
                self.createTap()
            }
        }
    }

    private func createTap() {
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let interceptor = Unmanaged<MediaKeyInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
            // The tap's run loop source is on the main run loop, so this runs on the main thread.
            let swallow = MainActor.assumeIsolated { interceptor.handle(type: type, event: event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << Self.systemDefinedEventType),
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            // Creation fails when permission was revoked; wait for it again.
            Self.logger.error("Couldn't start catching volume keys (event tap refused)")
            needsAccessibility = true
            scheduleRetry()
            return
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        runLoopSource = source
        isActive = true
        Self.logger.notice("Catching volume keys")
    }

    /// Returns true when the event should be hidden from macOS.
    private func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // macOS turns the tap off when it is slow, and around some
            // system events such as displays reconfiguring; turn it straight
            // back on. A key pressed meanwhile went to macOS, and `pairing`
            // makes sure its release goes there too.
            let reason = type == .tapDisabledByTimeout ? "timeout" : "user input"
            Self.logger.notice("Key catching was switched off by macOS (\(reason, privacy: .public)); turning it back on")
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type.rawValue == Self.systemDefinedEventType,
              let nsEvent = NSEvent(cgEvent: event),
              Int(nsEvent.subtype.rawValue) == MediaKeyDecoder.mediaKeySubtype,
              let keyEvent = MediaKeyDecoder.decode(data1: nsEvent.data1)
        else { return false }
        let fine = nsEvent.modifierFlags.contains([.shift, .option])
        let hidden = pairing.shouldHide(keyEvent) { handler($0, fine) }
        Self.logger.notice("Volume key \(String(describing: keyEvent.key), privacy: .public) down=\(keyEvent.isDown) repeat=\(keyEvent.isRepeat) hidden=\(hidden)")
        return hidden
    }
}
