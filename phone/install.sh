#!/bin/bash
# Builds the phone app with its widget and puts it on the connected iPhone.
# Needs Xcode, an Apple Account added in Xcode, and the iPhone connected and unlocked.
# With a free account the installation lasts seven days; run this again to renew it.
set -euo pipefail
cd "$(dirname "$0")"
stop() { echo "$1" >&2; exit 1; }
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
[ -d "$DEVELOPER_DIR" ] || stop "Xcode is not installed."
[ -d ../personal/layers ] || stop "The dial's pictures are missing: run Dial --export personal/layers first."

mkdir -p Private/Layers Private/Assets.xcassets/AppIcon.appiconset
rsync -a --delete ../personal/layers/ Private/Layers/
[ -f ../personal/icon.png ] && cp ../personal/icon.png Private/Assets.xcassets/AppIcon.appiconset/icon.png
echo '{"info":{"author":"xcode","version":1}}' > Private/Assets.xcassets/Contents.json
echo '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > Private/Assets.xcassets/AppIcon.appiconset/Contents.json

[ -f Config/Local.xcconfig ] || stop "Config/Local.xcconfig is missing. It needs DEVELOPMENT_TEAM and DIAL_BUNDLE_ID."
PHONE="${1:-$(xcrun devicectl list devices --json-output /dev/stdout --quiet 2>/dev/null | /usr/bin/python3 -c '
import json, sys
found = [d for d in json.load(sys.stdin)["result"]["devices"] if d.get("hardwareProperties", {}).get("deviceType") == "iPhone"]
print(found[0]["hardwareProperties"]["udid"] if len(found) == 1 else "")')}"
[ -n "$PHONE" ] || stop "No iPhone found, or more than one: connect one, unlock it, and tap Trust."
OUT="${DIAL_PHONE_BUILD_DIR:-$HOME/Library/Caches/dial-phone-build}"
xcodebuild -project Dial.xcodeproj -scheme Dial -configuration Release -destination "id=$PHONE" -derivedDataPath "$OUT" -allowProvisioningUpdates -quiet build
xcrun devicectl device install app --device "$PHONE" "$OUT/Build/Products/Release-iphoneos/Dial.app"
