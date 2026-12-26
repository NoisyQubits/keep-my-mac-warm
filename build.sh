#!/bin/bash
# Builds "build/Keep Warm.app".
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
app="build/Keep Warm.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/KeepWarm" "$app/Contents/MacOS/KeepWarm"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.keepwarm</string>
  <key>CFBundleName</key><string>Keep Warm</string>
  <key>CFBundleExecutable</key><string>KeepWarm</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSLocationUsageDescription</key><string>Used to look up the local weather and pick a comfortable temperature.</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>Used to look up the local weather and pick a comfortable temperature.</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"
