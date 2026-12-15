#!/bin/bash
# Prints an xcodebuild destination for an available iPad simulator.
set -euo pipefail
id=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
d = json.load(sys.stdin)["devices"]
pads = [(rt, dev) for rt, devs in d.items() if "iOS" in rt for dev in devs if "iPad" in dev["name"]]
pads.sort(key=lambda p: p[0])
print(pads[-1][1]["udid"] if pads else "")
')
if [ -z "$id" ]; then echo "No iPad simulator available" >&2; exit 1; fi
echo "id=$id"
