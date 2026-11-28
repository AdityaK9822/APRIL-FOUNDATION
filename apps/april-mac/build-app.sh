#!/usr/bin/env bash
# Builds the SwiftPM executable and wraps it in a launchable .app bundle.
#
# The Command Line Tools SDK 27 ships SwiftUI's macro-based property wrappers
# without the SwiftUIMacros plugin (that plugin lives in Xcode). Older CLT SDKs
# use the property-wrapper declarations, so pick the newest SDK whose SwiftUI
# interface has no `macro State`. `APRIL_MAC_SDK` overrides the choice.
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-release}"
SDK="${APRIL_MAC_SDK:-}"

if [ -z "$SDK" ]; then
  probe="$(mktemp /tmp/april-sdk-probe.XXXXXX.swift)"
  printf 'import SwiftUI\nstruct P: View { @State var x = 0; var body: some View { Text("x") } }\n' > "$probe"
  for candidate in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX*.sdk 2>/dev/null | sort -r); do
    if swiftc -typecheck "$probe" -target arm64-apple-macos15.0 -sdk "$candidate" >/dev/null 2>&1; then
      SDK="$candidate"
      break
    fi
  done
  rm -f "$probe"
fi

if [ -n "$SDK" ]; then
  echo "Using SDK: $SDK"
  swift build -c "$CONFIG" --sdk "$SDK"
else
  echo "No CLT SDK with property-wrapper SwiftUI found; using the default SDK."
  swift build -c "$CONFIG"
fi

BIN=".build/$CONFIG/AprilDesktop"
APP="dist/APRIL.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AprilDesktop"
cp Info.plist "$APP/Contents/Info.plist"

# The icon is raster art (Resources/logo.png, rendered from Resources/logo.html
# by headless Chrome) scaled into the bundle so the .app can never show a stale
# mark. Without sips the committed .icns is copied instead.
if command -v sips >/dev/null; then
  SET="$(mktemp -d)/AppIcon.iconset"; mkdir -p "$SET"
  for s in 16 32 64 128 256 512 1024; do
    sips -z "$s" "$s" Resources/logo.png --out "$SET/r$s.png" >/dev/null
  done
  cp "$SET/r16.png"   "$SET/icon_16x16.png"
  cp "$SET/r32.png"   "$SET/icon_16x16@2x.png"
  cp "$SET/r32.png"   "$SET/icon_32x32.png"
  cp "$SET/r64.png"   "$SET/icon_32x32@2x.png"
  cp "$SET/r128.png"  "$SET/icon_128x128.png"
  cp "$SET/r256.png"  "$SET/icon_128x128@2x.png"
  cp "$SET/r256.png"  "$SET/icon_256x256.png"
  cp "$SET/r512.png"  "$SET/icon_256x256@2x.png"
  cp "$SET/r512.png"  "$SET/icon_512x512.png"
  cp "$SET/r1024.png" "$SET/icon_512x512@2x.png"
  iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
else
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
# In-app mark, loaded by LogoMark from the bundle at runtime.
cp Resources/logo-mark.png "$APP/Contents/Resources/logo-mark.png"

# Ad-hoc signature gives the app a stable identity for the global hotkey and
# keeps Gatekeeper quiet for a locally built executable.
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built $APP"
echo "Open it with: open \"$APP\""
