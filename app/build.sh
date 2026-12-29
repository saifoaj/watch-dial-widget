#!/bin/bash
# Builds "Dial.app" with Apple's Command Line Tools. Xcode is not needed.
set -euo pipefail
cd "$(dirname "$0")"
# Built outside this folder: iCloud tags files in Documents, and codesign rejects the tags.
APP="${DIAL_BUILD_DIR:-$HOME/Library/Caches/dial-clock-build}/Dial.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 Sources/*.swift Shared/*.swift -o "$APP/Contents/MacOS/Dial"
cp Resources/* "$APP/Contents/Resources/"
# the owner's own signature, if there is one; never committed
if [ -f ../personal/signature.json ]; then cp ../personal/signature.json "$APP/Contents/Resources/"; else rm -f "$APP/Contents/Resources/signature.json"; fi
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.dial.clock</string>
<key>CFBundleName</key><string>Dial</string>
<key>CFBundleExecutable</key><string>Dial</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "built $APP"
