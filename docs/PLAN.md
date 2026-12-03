# VolumeControl: build plan (TV first)

## Goal

Make the Mac's volume keys work when sound goes to the LG TV over HDMI, with an on-screen volume display, and keep the design ready to add DDC monitor control later.

## Target setup

| Item | Value |
|---|---|
| Mac | MacBook Pro, Apple M5 (Mac17,2) |
| macOS | 27.2.1 (app minimum: 14.2, needed for Core Audio process taps) |
| Display | LG TV on the built-in HDMI port, 1360×768 |
| Sound output | LG TV, HDMI, 2 channels, 48 kHz, no hardware volume control on the Mac side |

LG TVs generally don't answer DDC/CI, so the TV uses **software volume**. DDC is a later milestone, for when a monitor is connected.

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
5. **On-screen display.** A small borderless panel that looks like the macOS volume display (Apple's own is not available to apps).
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
  project.yml                 XcodeGen project definition
  App/                        App entry, menu bar UI, settings
  Core/
    OutputDeviceMonitor.swift Watches the default output device
    VolumeStrategy.swift      Picks System / Software / DDC per device
    VolumeStore.swift         Per-device level and mute (immutable values)
    VolumeCurve.swift         Step and gain maths
  Audio/
    SoftwareVolumeEngine.swift Process tap + aggregate device + gain
  Input/
    MediaKeyInterceptor.swift  Event tap for volume keys
  UI/
    VolumeHUD.swift            On-screen display
  DDC/                         Later: DDC/CI backend
  Tests/
```

Xcode 27.2 is installed. XcodeGen is not: M0 needs it installed with Homebrew (`brew install xcodegen`), or a plain Xcode project kept in git instead.

Each `VolumeBackend` (System, Software, later DDC) offers the same small interface: `level`, `isMuted`, `set(level:)`, `set(muted:)`. Adding DDC later means one new backend and one new rule in `VolumeStrategy`.

## Milestones

| # | Milestone | Done when |
|---|---|---|
| M0 | Project skeleton | Menu bar app builds and runs from the repo, with no Dock icon |
| M1 | Output device monitor | Menu shows the current output and whether it has volume control, updating live when you switch |
| M2 | Software volume engine | Slider in the menu changes TV loudness smoothly, with no crackles or noticeable delay |
| M3 | Volume keys and on-screen display | Keys control the TV; built-in speakers still work normally |
| M4 | Memory and polish | Per-device levels restored, launch at login, handles sleep, wake and unplugging |
| M5 | DDC backend | A DDC monitor gets hardware volume; falls back to software when DDC doesn't answer |

## Testing

- **Unit tests** (TDD, 80%+ coverage on `Core/`): volume curve and steps, strategy choice, per-device store, key-event mapping.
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
| TV sample rate changes on reconnect | Rebuild the aggregate device when the TV's format changes |
| Event tap disabled by macOS after a timeout | Detect it and re-enable the tap |
| Doubled sound if the tap stops muting | Check the tap's mute setting at startup and log any failure |

## Open questions

1. Should the app start at the last remembered level, or at 50% the first time?
2. Should the volume keys also work when the TV is not the sound output but is the focused display? (Default: no, follow the sound output only.)
