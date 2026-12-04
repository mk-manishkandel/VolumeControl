# VolumeControl: build plan (TV first)

## Goal

Make the Mac's volume keys work when sound goes to the LG TV over HDMI, with an on-screen volume display, and keep the design ready to add DDC monitor control later.

## Target setup

| Item | Value |
|---|---|
| Mac | MacBook Pro, Apple M5 (Mac17,2) |
| macOS | 27.2.1 (app minimum: 15, for Core Audio process taps and the lock-free gain shared with the audio thread) |
| Display | LG TV on the built-in HDMI port, 1360×768 |
| Sound output | LG TV, HDMI, 2 channels, 48 kHz, no hardware volume control on the Mac side |

LG TVs generally don't answer DDC/CI, so the TV uses **software volume**. DDC is a later milestone, for when a monitor is connected.

> **Update (1.2.2):** software volume also works for external monitors. Any output macOS can't control, TV or monitor, uses it until DDC is added.

## How it works

1. **Follow the sound output.** Listen for changes to the default output device in Core Audio.
2. **Decide the method for that device.**
   - Device has its own volume control (built-in speakers, most USB/Bluetooth): do nothing and let macOS handle the keys.
   - Device has no volume control (HDMI/DisplayPort): use software volume. When DDC exists (later), try it first.
3. **Software volume engine.**
   - Create a Core Audio **process tap** on all system audio except this app, set to *mute while tapped*, so the original sound doesn't reach the TV.
   - Build a private **aggregate device** with the tap as input and the TV as output.
   - In the audio callback, multiply each sample by the current gain and write it to the TV.
   - Tear it all down when the output changes or the app quits. If the app crashes, macOS removes the tap and sound plays at full level again, so audio is never left muted.
4. **Volume keys.** A `CGEventTap` catches the volume up, volume down and mute keys.
   - It swallows them only when the current output uses software volume; otherwise it passes them on to macOS.
   - Shift+Option+volume gives quarter steps, as in macOS.
5. **On-screen display.** A small borderless Liquid Glass panel (regular material on macOS 15) that looks like the macOS volume display (Apple's own is not available to apps). The menu's buttons use Liquid Glass too.
6. **Remember per device.** Store volume and mute for each device by its Core Audio UID, and restore them when it reconnects.
7. **Menu bar menu.** Current device, method in use (Software / Hardware / System), a slider, a mute toggle, "Launch at login" and "Quit".

## Volume curve

The slider and keys move in 16 steps, as in macOS. Gain uses a perceptual curve (gain = level³), so each step sounds like an even change. At 100% the gain is 1.0, so the app never makes sound louder than the original. Set the TV's own volume once to a comfortable maximum.

## Permissions

| Permission | Why | When asked |
|---|---|---|
| System Audio Recording | Process tap reads system audio | First time software volume starts |
| Accessibility | Event tap catches the volume keys | First launch |

The app runs outside the App Store sandbox, since both features need it.

## Code layout

```
VolumeControl/
  Package.swift                 Swift package (no Xcode project needed)
  Resources/Info.plist          App bundle settings (menu bar only)
  scripts/build-app.sh          Builds and wraps the app into build/VolumeControl.app
  Sources/VolumeControl/        App entry, menu bar UI, settings
  Sources/VolumeControlCore/    From M1: logic with no UI, unit tested
    OutputDeviceMonitor.swift   Watches the default output device
    VolumeStrategy.swift        Picks System / Software / DDC per device
    VolumeStore.swift           Per-device level and mute (immutable values)
    VolumeCurve.swift           Step and gain maths
    SoftwareVolumeEngine.swift  Process tap + aggregate device + gain
    MediaKeyInterceptor.swift   Event tap for volume keys
    DDC/                        Later: DDC/CI backend
  Sources/VolumeControl/VolumeHUD.swift  On-screen display
  Tests/VolumeControlCoreTests/ From M1
```

The project is a Swift package rather than an Xcode project, so nothing extra needs installing. Open `Package.swift` in Xcode to edit and debug.

Each `VolumeBackend` (System, Software, later DDC) offers the same small interface: `level`, `isMuted`, `set(level:)`, `set(muted:)`. Adding DDC later means one new backend and one new rule in `VolumeStrategy`.

## Milestones

| # | Milestone | Done when | Status |
|---|---|---|---|
| M0 | Project skeleton | Menu bar app builds and runs from the repo, with no Dock icon | Done (1.0.0) |
| M1 | Output device monitor | Menu shows the current output and whether it has volume control, updating live when you switch | Done (1.0.0) |
| M2 | Software volume engine | Slider in the menu changes TV loudness smoothly, with no crackles or noticeable delay | Done (1.0.0) |
| M3 | Volume keys and on-screen display | Keys control the TV; built-in speakers still work normally | Done (1.0.0) |
| M4 | Memory and polish | Per-device levels restored, launch at login, handles sleep, wake and unplugging | Done (1.0.0) |
| M5 | DDC backend | A DDC monitor gets hardware volume; falls back to software when DDC doesn't answer | Planned (later) |
| M6 | Configurable steps, scroll & cap | Key-press step size is a setting, scrolling over the icon changes the volume, and a per-device maximum cap is enforced everywhere | Done (1.3.0) |
| M7 | Per-app volume mixer | A slider and mute per app, remembered per app, one tap per app, master tap excludes tapped apps | Done (1.3.0) |
| M8 | Auto-switching / device priority | A priority list: headphones connecting switches to them, the current output disappearing falls back without blasting the speakers | Done (1.3.0) |

## Testing

- **Unit tests** (TDD, 80%+ coverage on `VolumeControlCore`): volume curve and steps, strategy choice, per-device store, key-event mapping.
- **Manual checks** on the real setup for each milestone:
  - TV volume changes.
  - No crackles or delay during video playback.
  - Switching outputs works.
  - Sleep and wake work.
  - Unplugging the HDMI cable mid-playback works.
  - Quitting restores full sound.

## Risks

| Risk | Plan |
|---|---|
| Audio glitches or delay in the tap path | Real-time-safe callback (no locks or memory allocation), gain read from an atomic value, test with video playback |
| TV sample rate changes on reconnect | Rebuild the aggregate device when the TV's format changes. Not built yet: reconnecting or toggling Software volume rebuilds it |
| Event tap disabled by macOS after a timeout | Detect it and re-enable the tap |
| Doubled sound if the tap stops muting | Check the tap's mute setting at startup and log any failure |

## Open questions

1. ~~Should the app start at the last remembered level, or at 50% the first time?~~ Decided: a device seen before gets its last level; a new device starts at 100% so sound doesn't change when the app takes over.
2. Should the volume keys also work when the TV is not the sound output but is the focused display? (Default: no, follow the sound output only.)
