#!/bin/bash
# Build and install to ~/Applications/Memo.app (no admin rights needed)
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="$HOME/Applications/Memo.app"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Memo "$APP/Contents/MacOS/Memo"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Human Brain Memo</string>
  <key>CFBundleDisplayName</key><string>Human Brain Memo</string>
  <key>CFBundleIdentifier</key><string>io.github.jhuanxx44.human-brain-memo</string>
  <key>CFBundleExecutable</key><string>Memo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null
echo "installed: $APP"
