#!/bin/bash
# Usage: make-export-options.sh <ad-hoc|app-store> <TEAM_ID> <PROFILE_NAME>
METHOD="$1"; TEAM="$2"; PROFILE="$3"
[ "$METHOD" = "app-store" ] && METHOD="app-store-connect"
cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>${METHOD}</string>
  <key>teamID</key><string>${TEAM}</string>
  <key>signingStyle</key><string>manual</string>
  <key>provisioningProfiles</key><dict><key>app.inkcalc.InkCalc</key><string>${PROFILE}</string></dict>
  <key>compileBitcode</key><false/>
</dict></plist>
PLIST
