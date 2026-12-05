#!/bin/bash
# Build VolumeControl and wrap it into build/VolumeControl.app.
# Usage: scripts/build-app.sh [debug|release]   (default: debug)
set -euo pipefail

CONFIG="${1:-debug}"
if [[ "$CONFIG" != "debug" && "$CONFIG" != "release" ]]; then
    echo "error: configuration must be 'debug' or 'release', got '$CONFIG'" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/VolumeControl.app"

cd "$ROOT"
swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/VolumeControl" "$APP/Contents/MacOS/VolumeControl"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
# Regenerate with: swift scripts/make-icon.swift
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Sparkle (automatic updates). ditto keeps the framework's symlinks and its
# own signature from the Sparkle project, which covers its helper tools.
if [[ ! -d "$BIN_DIR/Sparkle.framework" ]]; then
    echo "error: Sparkle.framework not found in $BIN_DIR" >&2
    exit 1
fi
mkdir -p "$APP/Contents/Frameworks"
ditto "$BIN_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"

# Ad-hoc signature with a fixed identity (the bundle ID) instead of the default,
# which is a hash of this exact build. macOS ties Accessibility and System Audio
# Recording permission to that identity, so with the default every rebuild loses
# them. Fine for local builds; a release would use a real Developer ID instead.
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
codesign --force --sign - \
    --identifier "$BUNDLE_ID" \
    --requirements "=designated => identifier \"$BUNDLE_ID\"" \
    "$APP"
# The app is signed without the hardened runtime, which is what lets it load
# Sparkle.framework with Sparkle's own signature. Adding --options runtime
# would need the framework re-signed with the same identity.
codesign --verify --deep --strict "$APP"

echo "Built $APP"
