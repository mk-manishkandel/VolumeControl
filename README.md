<p align="center">
  <img src="Resources/AppIcon-preview.png" alt="VolumeControl icon" width="128">
</p>

<h1 align="center">VolumeControl</h1>

<p align="center">
  Volume keys for TVs and monitors on your Mac.<br>
  <a href="https://github.com/mk-manishkandel/VolumeControl/releases/latest">Download</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="docs/PLAN.md">Build plan</a>
</p>

<p align="center">
  <img alt="Version 1.4.0" src="https://img.shields.io/badge/version-1.4.0-blue">
  <img alt="macOS 15 or later" src="https://img.shields.io/badge/macOS-15%2B-lightgrey">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-orange">
  <img alt="MIT license" src="https://img.shields.io/badge/license-MIT-green">
</p>

---

When sound goes to a TV or monitor over HDMI, DisplayPort or USB-C, macOS greys out the volume slider and the volume keys show a "not allowed" sign. VolumeControl fixes that. It's a small menu bar app that lets the volume keys, a slider and mute work for those displays, with an on-screen volume display that looks like the one built into macOS.

## Features

- **Volume keys that work:** volume up, down and mute for TVs and monitors that macOS can't control. Shift+Option+volume moves in quarter steps.
- **Your step size, your cap:** pick how much one key press changes the volume (1%, 2%, 5%, 6% macOS default or 10%), scroll over the menu bar icon to change it, and set a maximum volume per device so a loud TV can never go above 80%.
- **Per-app volume:** apps playing sound appear in the mixer on their own; move one's slider to give it its own volume, remembered per app. You can still add any running app by hand. An app's volume is a fraction of the master volume, so it can never exceed the master level or its cap.
- **Night mode:** like a soundbar's night mode, quiet speech gets louder and loud scenes get softer. Turn it on with the moon button next to the volume slider, or in Settings.
- **Automatic updates:** checks GitHub for a new version once a day and asks before installing it. Each update is signed, and the app only installs updates signed with VolumeControl's own key. You can turn checking off in Settings, or check any time with **Check for Updates…** in the menu.
- **Auto-switching:** a priority list of outputs. Headphones connecting switches to them; the current output disappearing falls back to the next one on the list, so unplugging headphones never blasts sound from the speakers. Off until you turn on **Auto-switch outputs** in the menu.
- **Native look:**
  - A Liquid Glass volume display, shown on the screen you're working on.
  - A menu bar icon whose waves show the level, like the macOS Sound icon.
- **Remembers each device's volume:** your TV or monitor comes back at the level you left it. A device it hasn't seen before starts at 100%, so nothing jumps.
- **Stays out of the way:** for speakers and headphones that macOS controls itself, the keys keep working the normal macOS way.
- **Follows your setup:**
  - Switching outputs, unplugging cables and waking from sleep are all handled.
  - It can start when you log in.
- **Safe:**
  - It never makes sound louder than the original.
  - If VolumeControl quits or crashes, sound goes straight to the device at full level again.

Tested with an LG TV over HDMI and an external monitor. It works with any TV or monitor whose speakers macOS can't control, however it's connected.

## Requirements

- macOS 15 or later. The Liquid Glass look needs macOS 26 or later; macOS 15 uses the regular blurred style.
- A Mac with Apple silicon.

## Install

1. Download **VolumeControl-1.4.0.zip** from the [latest release](https://github.com/mk-manishkandel/VolumeControl/releases/latest).
2. Unzip it and move **VolumeControl** to your **Applications** folder.
3. **Open it the first time:**
   - The app isn't notarized by Apple, so macOS stops it the first time.
   - Right-click it and choose **Open**, or go to System Settings → Privacy & Security and click **Open Anyway**.
4. **Allow the two permissions** it asks for:

   | Permission | Why |
   |---|---|
   | **Accessibility** | To catch the volume keys before macOS does |
   | **System Audio Recording** | To lower the sound before it reaches the TV or monitor. Audio is never recorded, saved or sent anywhere. |

5. Turn on **Launch at login** in the menu if you want it to start automatically.

From 1.4.0 on, VolumeControl updates itself: you only need to download it once.

## Use

1. Play something with sound going to your TV or monitor.
2. Press the volume keys. The volume display appears at the top right.
3. Click the speaker in the menu bar for the panel. It shows the current output, a **Software volume** switch, a slider and a mute button.

The menu bar icon only appears while a TV or display without its own volume control is connected. With speakers macOS controls itself, VolumeControl stays out of the menu bar. To reach its menu then, open **VolumeControl** again from Applications or Spotlight.

Set your TV's or monitor's own volume once to a comfortable maximum, then control everything from the Mac.

## How it works

1. **Watches the sound output** through Core Audio, and checks whether the device has its own volume control.
2. **Lowers the sound on the Mac** for a device without one:
   - A Core Audio *process tap* captures system sound and mutes the original.
   - A private audio device sends the sound on to the TV or monitor, scaled by your volume level.
   - The level is read without locks on the audio thread, and changes ramp smoothly so they never click.
3. **Catches the volume keys** with an event tap, only while software volume is running.

The volume logic sits in `VolumeControlCore`, which doesn't depend on any UI and is unit tested. `VolumeControl` is the menu bar app around it. See the [build plan](docs/PLAN.md) for the design.

## Build from source

Needs macOS 15 or later and Xcode 26 or later.

```bash
git clone https://github.com/mk-manishkandel/VolumeControl.git
```

```bash
cd VolumeControl && scripts/build-app.sh release
```

```bash
open build/VolumeControl.app
```

- **Run the tests:**
  ```bash
  swift test
  ```
  One test reads this Mac's real audio output.
- **Regenerate the app icon** after editing `scripts/make-icon.swift`:
  ```bash
  swift scripts/make-icon.swift
  ```
- **Signing:** local builds are signed with the app's bundle ID as a fixed identity, so macOS keeps your permissions when you rebuild. To give others a build, sign it with an Apple Developer ID and notarize it.
- **Publishing an update:** zip the release app with `ditto -c -k --sequesterRsrc --keepParent`, then write its appcast and upload it to the GitHub release as `appcast.xml`, next to the zip. Installed apps read it from the latest release. The script signs the zip with the Sparkle key in the maintainer's login Keychain:
  ```bash
  scripts/make-appcast.sh VolumeControl-1.4.0.zip appcast.xml
  ```

## Troubleshooting

| Problem | Fix |
|---|---|
| The volume keys don't do anything | In System Settings → Privacy & Security → Accessibility, remove VolumeControl and add it again, then quit and reopen the app. |
| No sound reaches the TV or monitor | Allow VolumeControl under Privacy & Security → Screen & System Audio Recording. Or turn **Software volume** off in the menu. |
| The menu bar icon is missing | It's hidden while macOS controls the volume: open VolumeControl again from Applications or Spotlight to show it. Otherwise a menu bar manager or the notch may be hiding it. |
| Sound stops after the TV or monitor changes format | Switch the output away and back, or turn **Software volume** off and on. |

**Reporting a problem:** click **Report a Problem…** in the menu. A new GitHub issue opens in your browser with your Mac model, macOS and app version, the sound output and the app's recent log filled in. Describe what happened and submit it. If VolumeControl crashed, it offers to report the crash the next time it opens, with the crash details added.

To see what the app is doing, run this in Terminal:

```bash
/usr/bin/log stream --predicate 'subsystem == "io.github.mk-manishkandel.VolumeControl"'
```

## Privacy

VolumeControl works on your Mac. It doesn't record, save or send audio. Its only network access is the update check: once a day (unless you turn it off) it downloads the update list from this project's GitHub releases, which sends GitHub the app's name and version, as any download does. Nothing about you or your sound is sent. Problem and crash reports only open a pre-filled issue in your browser: you see everything in it, and nothing is sent unless you submit it. It stores only its own settings, on your Mac: each device's volume, mute and maximum, per-app volumes and excluded apps, the output priority list (device names and when each was last connected), and your step, scroll and night mode preferences. The update tool stores when it last checked.

## Roadmap

- DDC/CI hardware volume for monitors that support it, with software volume as the fallback.
- Rebuild the audio path automatically when a TV or monitor changes its sample rate.

## Contributing

Bug reports, fixes and ideas are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to report a bug, build the app and send a pull request.

## License

[MIT](LICENSE) © 2026 mk-manishkandel
