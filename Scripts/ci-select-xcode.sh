#!/bin/bash
# Selects an Xcode that can build for iPadOS 16 (all of Xcode 16.x / 26.x can:
# their minimum iOS deployment target is 15.0). Prefers $XCODE_VERSION, then
# the newest 16.x, then the runner default.
set -euo pipefail
pick=""
if [ -n "${XCODE_VERSION:-}" ] && [ -d "/Applications/Xcode_${XCODE_VERSION}.app" ]; then
  pick="/Applications/Xcode_${XCODE_VERSION}.app"
else
  pick=$(ls -d /Applications/Xcode_16*.app 2>/dev/null | sort -V | tail -n 1 || true)
fi
if [ -n "$pick" ]; then sudo xcode-select -s "$pick/Contents/Developer"; fi
xcodebuild -version
