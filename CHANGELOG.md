# Changelog

All notable changes to VolumeControl. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

## [1.4.2] - 2026-12-06

### Fixed

- **macOS's own volume pop-up no longer gets stuck on screen.** When the displays changed (for example when the TV turned on), macOS could briefly take a volume key press while VolumeControl still hid the key's release. macOS then kept "holding" the key, changing its volume and showing its volume pop-up over and over, even after VolumeControl quit. VolumeControl now hides a key's release only when it also hid the press, so macOS always sees both or neither.

## [1.4.1] - 2026-12-05

### Fixed

- **Scrolling up turns the volume up with natural scrolling on** (the macOS default). Over the menu bar icon and the sliders, moving two fingers or the mouse wheel up now always makes it louder; before, natural scrolling flipped it.
- Scrolling over the volume slider or the bottom of the menu no longer changes the volume of a mixer app scrolled out of sight. Only what you can see reacts to the scroll.

## [1.4.0] - 2026-12-05

### Added

- **Night mode.** Like a soundbar's night mode: quiet speech gets louder and loud scenes get softer, so films can be watched at night without riding the volume. Turn it on with the moon button next to the volume slider or in Settings. It works on the sound before the volume is applied, so it behaves the same at every level, applies to apps in the mixer too, and never lets the sound clip. Off by default.
- **Apps playing sound appear in the mixer.** The per-app mixer lists the apps playing sound right now, so there's no need to add them one by one. Move an app's slider or click its mute button and it joins the mixer at that setting; until then it plays at master volume, untouched. Apps you excluded never appear.
- **Scroll to change a slider.** With the pointer over the volume slider or an app's slider in the menu, the scroll wheel or trackpad moves it a step at a time (the volume keys' step size). One click of a mouse wheel is always one step.
- **Automatic updates.** VolumeControl checks this project's GitHub releases once a day and asks before installing a new version, using Sparkle, the standard update tool for Mac apps. Updates are only installed when they're signed with VolumeControl's own key. Turn checking off in Settings, or check any time with **Check for Updates…** in the menu.

### Fixed

- **Per-app volume works for Chrome and similar browsers.** Chrome plays its sound from a hidden audio-service process that macOS doesn't list as part of the app, so its mixer slider did nothing. VolumeControl now finds every process playing an app's sound.
- Scrolling over the menu bar icon changes the volume while another app is in front, not only when VolumeControl is.

### Changed

- Mixer rows show the app's name on top with its slider below, and less-used actions (remove, never control separately) moved into a ⋯ menu.
- **Check for Updates…** and **Report a Problem…** sit side by side at the bottom of the menu.

## [1.3.2] - 2026-12-05

### Fixed

- The info (ⓘ) buttons are now the same size as the other small icon buttons in the menu (move up, move down, remove).
- VoiceOver reads a name for every icon-only button (info, mute, move and remove), not just a hover tip.

### Added

- Continuous integration: every push and pull request runs the tests and builds the release app on GitHub Actions.

## [1.3.1] - 2026-12-05

### Fixed

- **Mixed apps follow the master volume again.** An app in the per-app mixer ignored the master slider, mute and maximum, so it could play at full volume with the master turned down or muted. Its volume is now its own level times the master, as 1.3.0 promised.
- **Mixed apps follow an output switch.** After switching between a TV and a monitor, by hand or by auto-switching, mixed apps kept sending sound to the old device and went silent if it was unplugged. Their taps are now rebuilt for the new output.
- **Per-app volumes apply without opening the menu.** They now take effect at launch and login, when an app opens or relaunches, and within a few seconds of an app starting to play. They are also rebuilt after the Mac wakes.
- No process is tapped for two apps, which made its sound play twice: each process goes to the app it matches most closely.
- Each mixed app has its own audio queue, so one app's audio never waits for another's.
- A damaged settings file can no longer crash the app: an app listed twice in the mixer, or a strange step size, is now handled.
- Device lists are read correctly when a device disappears while they're being read, and errors that were silently dropped are now logged.

### Changed

- **Auto-switching is off until you turn it on.** 1.3.0 turned it on for everyone; this release turns it off once for anyone who hadn't chosen. Turn on **Auto-switch outputs** in the menu to use it.

## [1.3.0] - 2026-12-04

### Added

- Configurable volume steps, scroll-over-icon and a safe maximum cap: pick the key-press step (1%, 2%, 5%, 6% macOS default or 10%, with Shift+Option still a quarter step), scroll over the menu bar icon to change the volume, and set a maximum volume per device (no cap, 90%, 80%, 70%, 60% or 50%). The cap is enforced in the gain path and by the slider, so keys, slider, scroll and per-app volumes can never exceed it, and it is remembered per device like the volume. Volumes saved before caps existed load as uncapped.
- Per-app volume mixer: add a running app to the mixer for its own slider and mute, remembered per app. Each app gets its own Core Audio process tap (with its helper processes grouped in, e.g. Chrome's audio helper and Safari's WebKit processes) and a private aggregate device, and the master tap excludes tapped apps so nothing plays twice. An app's volume is a fraction of the master volume, so it never exceeds the master level or its cap. Opt-in per app and off by default; calling and music-making apps can be excluded for good, since tapping them can break echo cancellation. A failed tap leaves the app at master volume and says so in the menu, and macOS shows the orange recording dot while per-app volume is on — audio is never recorded, saved or sent anywhere.
- Auto-switching / device-priority fallback: a priority list of outputs in the menu, with up/down reordering. When headphones connect, the app switches to them; when the current output disappears, it falls back to the next output on the list, so unplugging headphones never blasts sound from the speakers. The new output starts at its remembered level, never above its cap. Only switches on a device appearing or disappearing — a manual output change in System Settings or Control Centre is left alone — and the first output list seen is treated as the baseline, so the app never switches away from the output chosen before it launched. Default order for unlisted devices: Bluetooth, USB, HDMI, DisplayPort, Thunderbolt, then built-in speakers last.

## [1.2.12] - 2026-12-04

### Changed

- Reworked to follow Apple's Liquid Glass guidance (Human Interface Guidelines, "Applying Liquid Glass to custom views"): no manual border, shadow, corner radius, gradient or layer effect anywhere. The menu panel and the info popover now use the system panels as-is — MenuBarExtra `.window` and SwiftUI popover already are Liquid Glass, so no custom glass is drawn on top of them and the window is no longer tampered with. The custom slider is gone, replaced by the system Slider, which picks up Liquid Glass automatically and handles light/dark contrast. The volume display's level bar lost its glow shadow, and the About icon lost its manual clip and shadow. Glass is now only `.regular`, only on custom panels (About, dialogs, volume display capsule) via `.glassEffect(.regular, in: .rect(cornerRadius: 16))`, with inner sections separated by a plain fill, never a second glass layer.

## [1.2.11] - 2026-12-04

### Changed

- Corner radius increased to 28, like Apple's Control Center panels. The menu window itself is now clipped to 28 in `MenuWindowTracker.attach`, and the menu glass uses the same 28, so glass and window still share one corner. About and the dialogs also move to 28. The info popover is left alone — its window is owned by the system, so its glass stays a rectangle clipped by that window.

## [1.2.10] - 2026-12-04

### Fixed

- Corners, properly this time: removing the shadow helped, but the real cause was a radius mismatch. The menu window and the popover window already have their own rounded corners, and a 24pt glass shape inside them left the windows' own corners peeking out as grey triangles. The menu panel and the info popover now use a new `glassWindow()` — glass with no radius of its own, filling the window edge to edge and letting the window clip it to its own corners, so there is only one corner. Custom transparent panels (About, dialogs) still use `glassPanel()` with a 24pt radius, because no window clips them.

## [1.2.9] - 2026-12-04

### Fixed

- Corner bug, properly this time: the manual `.shadow()` after `glassEffect` was shadowing the view's rectangular bounds, not the rounded glass shape, so a dark square-cornered shape peeked out at the corners of the menu panel, the info popover, the About window and the dialogs. Removed the manual shadow everywhere — `glassEffect` draws its own shadow. This fixes the menu panel and the info popover in the same change.
- Slider white-on-white: the fill was a white-to-blue gradient, so its left end was invisible on the white glass, and the white thumb had only a white stroke. The fill is now solid accent blue, the track is darker, and the thumb has a real adaptive outline (dark in light mode, light in dark mode) with a stronger shadow. Same fix on the volume display's level bar.

## [1.2.8] - 2026-12-04

### Changed

- Full audit: the crash-report prompt and the "couldn't open the report" error were the last two app pages still using the flat standard `NSAlert`. Both now use a custom Liquid Glass dialog (GlassDialog) with the same glass panel, tinted icon and glass buttons as the rest of the app. Every app-owned page is now glass: menu panel, slider, info popover, volume display, About window, and both dialogs.

## [1.2.7] - 2026-12-04

### Changed

- The About window is now Liquid Glass like the rest of the app. The standard macOS About panel was left out of the glass work, so About now opens a custom glass panel instead: app icon, version, what the app does, GitHub link and a Done button. Esc closes it.

## [1.2.6] - 2026-12-04

### Changed

- Final Liquid Glass tune: the "Report a Problem…" detail now wraps to two lines instead of cutting off with "…", and the slider thumb styling is inlined where it is used instead of a confusing helper that ignored the view it was called on. No behaviour changed — menu panel, slider, popover and volume display are all one consistent glass system now.

## [1.2.5] - 2026-12-04

### Fixed

- The panel showed two borders: the menu window's own frame around the glass, plus a different stroke on each inner card. The glass panel now fills the window edge to edge (no transparent margin exposing the window frame), and every inner section is the same frosted card — one fill, no stroke, all at 16pt radius. The info popover gets the same treatment at 24pt, matching the menu panel. There is now one border per surface: the glass edge on the outside, nothing else.

## [1.2.4] - 2026-12-04

### Changed

- Liquid Glass now covers every part of the app, not just the menu panel: the volume slider is a custom glass slider with a translucent track, accent fill and glossy white thumb (the flat system slider is gone), the info popover is a glass panel, the info button is a glass circle, and the on-screen volume display has a shadowed glass capsule with a brighter accent level bar. The menu bar icon, About window and crash/problem alerts are drawn by macOS itself, so they already use the system glass and were left alone.

## [1.2.3] - 2026-12-04

### Fixed

- The menu panel now looks like Liquid Glass. It was a flat dark box because the menu window was opaque, so the glass had nothing translucent behind it to refract. The window is now transparent, the whole panel is one glass surface, and the volume and Settings sections inside it are frosted cards instead of a second layer of glass. The device icon is a tinted glass circle instead of a solid blue one.

## [1.2.2] - 2026-12-04

### Changed

- Monitors are now treated as first-class, not just TVs. The menu shows a display icon for monitors and a TV icon for TVs, and its wording covers both. Software volume already worked for monitors; this release makes the app and docs say so.

## [1.2.1] - 2026-12-04

### Changed

- While the menu panel is open, the volume keys move its slider without also showing the on-screen volume display.
- Esc closes the menu panel. With the info popover open, Esc closes the popover first.

## [1.2.0] - 2026-12-03

### Changed

- The menu bar icon only appears while a TV or display without its own volume control is connected, or when something went wrong. With speakers macOS controls itself, VolumeControl stays out of the menu bar. Open the app again from Applications or Spotlight to show the icon; it also shows the first time the app opens.

## [1.1.1] - 2026-12-03

### Fixed

- Problem reports show log times in 24-hour format, whatever the Mac's clock setting.
- After an update, VolumeControl no longer offers to report a crash from an older version, which has most likely been fixed already.

## [1.1.0] - 2026-12-03

### Added

- **Report a Problem…** in the menu opens a GitHub issue with your setup and the app's recent log filled in, for you to review and submit.
- **Crash reports:** after VolumeControl quits unexpectedly, it offers to report the crash the next time it opens, with the exception and crashed thread added. Nothing is sent without your review.

## [1.0.2] - 2026-12-03

### Changed

- The menu panel is organized into a device header, a volume card and a Settings section. Each switch has a one-line explanation, and the Software volume switch has an info button that explains what it does.

## [1.0.1] - 2026-12-03

### Added

- The menu panel shows the app's version, and an **About** button opens the standard About window.

## [1.0.0] - 2026-12-03

First release. Volume control for TVs and displays that macOS can't turn up or down.

### Added

- **Software volume** for outputs with no volume control of their own, such as TVs and monitors on HDMI or DisplayPort. A Core Audio process tap lowers the sound on the Mac before it is sent. Volume changes ramp smoothly so they never click, and sound is never made louder than the original.
- **Volume keys:** volume up, down and mute work for those outputs. Shift+Option+volume moves in quarter steps. For speakers macOS controls itself, the keys keep working the normal macOS way.
- **On-screen volume display** in Liquid Glass, shown on the screen you're working on. The speaker's waves fill in with the level, as in macOS.
- **Menu bar icon** that shows the level and mute state, like the macOS Sound icon.
- **Menu panel** with the current output, its connection type, an on/off switch, a slider and a mute button.
- **Remembers each device's volume and mute.** A device it hasn't seen before starts at 100%, so sound doesn't change when VolumeControl takes over.
- **Launch at login** switch.
- **Sleep and unplugging:** follows the sound output as you switch or unplug devices, and restarts software volume after the Mac wakes.
- **Safe if it stops:** if VolumeControl quits or crashes, macOS removes the audio tap and sound goes straight to the device at full level.

### Known limitations

- DDC/CI hardware volume for monitors is not built yet (planned for 1.1).
- Builds are signed locally, not notarized, so macOS asks you to confirm the first time you open a downloaded copy.
- Built for Apple silicon Macs.
- If a TV changes its sample rate while connected, switch the output away and back, or toggle Software volume, to rebuild the audio path.

[1.4.2]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.4.2
[1.4.1]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.4.1
[1.4.0]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.4.0
[1.3.2]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.3.2
[1.3.1]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.3.1
[1.3.0]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.3.0
[1.2.12]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.12
[1.2.11]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.11
[1.2.10]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.10
[1.2.9]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.9
[1.2.8]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.8
[1.2.7]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.7
[1.2.6]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.6
[1.2.5]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.5
[1.2.4]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.4
[1.2.3]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.3
[1.2.2]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.2
[1.2.1]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.1
[1.2.0]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.0
[1.1.1]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.1.1
[1.1.0]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.1.0
[1.0.2]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.0.2
[1.0.1]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.0.1
[1.0.0]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.0.0
