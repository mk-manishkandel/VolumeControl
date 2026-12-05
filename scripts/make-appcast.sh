#!/bin/bash
# Write the Sparkle appcast for one release zip, signed with the EdDSA key in
# the login Keychain (created once with Sparkle's generate_keys).
# Usage: scripts/make-appcast.sh <zip> <output appcast.xml>
# The version, build and minimum macOS are read from the app inside the zip,
# so they always match what is installed. Upload the result as the release
# asset "appcast.xml": installed apps read it from
# .../releases/latest/download/appcast.xml (SUFeedURL in Info.plist).
set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "usage: $0 <zip> <output appcast.xml>" >&2
    exit 1
fi
ZIP="$1"
OUT="$2"
NAME="$(basename "$ZIP")"

if [[ ! -f "$ZIP" ]]; then
    echo "error: no zip at $ZIP" >&2
    exit 1
fi
# The name goes into a URL and XML as is, so only plain characters.
if [[ ! "$NAME" =~ ^[A-Za-z0-9._-]+\.zip$ ]]; then
    echo "error: zip name may only use letters, digits, '.', '_' and '-': $NAME" >&2
    exit 1
fi
# A zip made with plain `zip` (no -y) turns the framework's symlinks into
# copies, which breaks Sparkle's signature. Make it with ditto -c -k --sequesterRsrc --keepParent.
# (Listed first, then searched: grep -q in a pipe ends early, which pipefail
# would report as a failure.)
LISTING="$(zipinfo "$ZIP")"
if ! grep -qE '^l.*Sparkle\.framework/Sparkle$' <<< "$LISTING"; then
    echo "error: $NAME has no Sparkle.framework symlinks; zip it with: ditto -c -k --sequesterRsrc --keepParent VolumeControl.app $NAME" >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
unzip -p "$ZIP" "VolumeControl.app/Contents/Info.plist" > "$WORK/Info.plist"
read_plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$WORK/Info.plist"; }
VERSION="$(read_plist CFBundleShortVersionString)"
BUILD="$(read_plist CFBundleVersion)"
MIN_OS="$(read_plist LSMinimumSystemVersion)"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$BUILD" =~ ^[0-9]+$ ]]; then
    echo "error: unexpected version '$VERSION' or build '$BUILD' in $NAME" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_UPDATE="$ROOT/.build/artifacts/sparkle/Sparkle/bin/sign_update"
if [[ ! -x "$SIGN_UPDATE" ]]; then
    echo "error: $SIGN_UPDATE not found; run 'swift package resolve' first" >&2
    exit 1
fi

REPO="https://github.com/mk-manishkandel/VolumeControl"
# Prints: sparkle:edSignature="..." length="..."
SIGNATURE="$("$SIGN_UPDATE" "$ZIP")"
DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>VolumeControl</title>
    <link>$REPO</link>
    <item>
      <title>Version $VERSION</title>
      <pubDate>$DATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$REPO/releases/tag/v$VERSION</sparkle:fullReleaseNotesLink>
      <enclosure url="$REPO/releases/download/v$VERSION/$NAME" type="application/octet-stream" $SIGNATURE />
    </item>
  </channel>
</rss>
XML
echo "Wrote $OUT for $VERSION ($BUILD)"
