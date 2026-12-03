# VolumeControl

A macOS menu bar app that makes the volume keys work for external monitors and TVs connected over HDMI, DisplayPort or USB-C.

For each display it tries **DDC/CI** first, to change the display's own speaker volume. If the display doesn't answer (most TVs, DisplayLink and some dongles), it falls back to **software volume**, lowering the sound on the Mac before it's sent.

Status: planning. See the [build plan](docs/PLAN.md).
