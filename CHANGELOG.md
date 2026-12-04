# Changelog

All notable changes to VolumeControl. Versions follow [Semantic Versioning](https://semver.org).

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

[1.2.2]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.2
[1.2.1]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.1
[1.2.0]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.2.0
[1.1.1]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.1.1
[1.1.0]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.1.0
[1.0.2]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.0.2
[1.0.1]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.0.1
[1.0.0]: https://github.com/mk-manishkandel/VolumeControl/releases/tag/v1.0.0
