/// The keyboard volume keys.
public enum VolumeKey: Sendable, Equatable {
    case up, down, mute
}

/// One volume key press or release.
public struct MediaKeyEvent: Sendable, Equatable {
    public let key: VolumeKey
    /// True when the key goes down; false when it is released.
    public let isDown: Bool
    /// True for the repeated presses macOS sends while a key is held.
    public let isRepeat: Bool

    public init(key: VolumeKey, isDown: Bool, isRepeat: Bool) {
        self.key = key
        self.isDown = isDown
        self.isRepeat = isRepeat
    }
}

/// Reads media key events, which macOS sends as "system defined" events (subtype 8).
public enum MediaKeyDecoder {
    /// The event subtype macOS uses for media keys.
    public static let mediaKeySubtype = 8

    // Key codes from IOKit's ev_keymap.h.
    private static let soundUpCode = 0
    private static let soundDownCode = 1
    private static let muteCode = 7

    private static let keyDownState = 0x0A

    /// Decodes the event's `data1` field: the key code is in bits 16–31, the key
    /// state in bits 8–15 and the repeat flag in bit 0. Returns nil for other keys.
    public static func decode(data1: Int) -> MediaKeyEvent? {
        let code = (data1 >> 16) & 0xFFFF
        let state = (data1 >> 8) & 0xFF
        let key: VolumeKey
        switch code {
        case soundUpCode: key = .up
        case soundDownCode: key = .down
        case muteCode: key = .mute
        default: return nil
        }
        return MediaKeyEvent(key: key, isDown: state == keyDownState, isRepeat: data1 & 0x1 == 1)
    }
}

/// Keeps each volume key's press, repeats and release going to the same
/// place: all to VolumeControl, or all to macOS.
///
/// macOS repeats a held volume key itself until it sees the key released.
/// If a press reaches macOS (for example while macOS has briefly switched
/// the key catcher off, as it does when displays reconfigure) and the app
/// then hid the release, macOS kept changing the volume and showing its own
/// volume pop-up, endlessly, even after VolumeControl quit. So a release is
/// hidden only when its press was, and a press decides for its repeats.
public struct MediaKeyPairing: Sendable {
    /// Keys whose current press VolumeControl handled and hid from macOS.
    private var hiddenPresses: Set<VolumeKey> = []

    public init() {}

    /// Whether to hide `event` from macOS. `handle` acts on a press or a
    /// repeat and returns whether VolumeControl took it; it is not called
    /// for a release, or for the repeats of a press left to macOS.
    public mutating func shouldHide(_ event: MediaKeyEvent, _ handle: (MediaKeyEvent) -> Bool) -> Bool {
        guard event.isDown else {
            return hiddenPresses.remove(event.key) != nil
        }
        if event.isRepeat {
            return hiddenPresses.contains(event.key) ? handle(event) : false
        }
        if handle(event) {
            hiddenPresses.insert(event.key)
            return true
        }
        hiddenPresses.remove(event.key)
        return false
    }
}
