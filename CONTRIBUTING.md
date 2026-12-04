# Contributing to VolumeControl

Thanks for helping. Bug reports, fixes and ideas are all welcome.

## Reporting a bug

Open an [issue](https://github.com/mk-manishkandel/VolumeControl/issues/new/choose) with:

- your macOS version and Mac model
- the sound output (for example "LG TV over HDMI" or "Dell monitor over USB-C") and how it's connected
- what you did, what you expected, and what happened
- the app's log, if you can. Run this in Terminal, reproduce the problem, then paste the output:
  ```bash
  /usr/bin/log stream --predicate 'subsystem == "io.github.mk-manishkandel.VolumeControl"'
  ```

## Making a change

1. Fork the repository and create a branch from `main`.
2. Build and run it:
   ```bash
   scripts/build-app.sh && open build/VolumeControl.app
   ```
3. Add or update tests in `Tests/VolumeControlCoreTests`, then check they pass:
   ```bash
   swift test
   ```
4. Open a pull request that says what changed and how you tested it.

## Guidelines

- **Where code goes:** volume logic belongs in `VolumeControlCore`, which has no UI and is unit tested. The menu bar app in `VolumeControl` stays a thin layer around it.
- **Audio thread:** nothing that allocates, locks or touches the main actor. See `CoreAudioSoftwareVolumeEngine.makeIOBlock`.
- **Style:** small files and functions, and clear names.
- **Commits:** use [Conventional Commits](https://www.conventionalcommits.org), for example `fix: keep volume after wake`.
- **New macOS APIs:** keep macOS 15 working. Put macOS 26 features such as Liquid Glass behind `#available`, like `GlassStyle.swift`.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
