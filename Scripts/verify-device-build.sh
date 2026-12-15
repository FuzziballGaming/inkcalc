#!/bin/bash
# Verifies a device .app: arm64 slice present and minimum OS 16.0.
set -euo pipefail
APP="$1"
BIN="$APP/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist")"
echo "Binary: $BIN"
lipo -info "$BIN"
lipo -info "$BIN" | grep -q arm64 || { echo "::error::No arm64 slice"; exit 1; }
MINOS=$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$APP/Info.plist")
echo "MinimumOSVersion: $MINOS"
[ "$MINOS" = "16.0" ] || { echo "::error::MinimumOSVersion is $MINOS, expected 16.0"; exit 1; }
otool -l "$BIN" | grep -A4 LC_BUILD_VERSION | grep -E "platform|minos" || true
echo "Device family: $(/usr/libexec/PlistBuddy -c 'Print :UIDeviceFamily' "$APP/Info.plist" | tr -d '\n ')"
