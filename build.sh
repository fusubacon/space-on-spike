#!/bin/bash
set -e
cd "$(dirname "$0")"
APP=SpaceOnSpike.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -parse-as-library -O SpaceOnSpike.swift -o "$APP/Contents/MacOS/SpaceOnSpike"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>SpaceOnSpike</string>
<key>CFBundleDisplayName</key><string>Space On Spike</string>
<key>CFBundleIdentifier</key><string>local.spaceonspike</string>
<key>CFBundleExecutable</key><string>SpaceOnSpike</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Listens to system audio (BlackHole) to detect sound spikes.</string>
</dict></plist>
EOF
codesign --force --sign - "$APP"
echo "built $PWD/$APP"
