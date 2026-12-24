#!/bin/bash
# Build and install to ~/Applications/Human Brain Memo.app (no admin rights needed)
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="$HOME/Applications/Human Brain Memo.app"
ID="io.github.jhuanxx44.human-brain-memo"
# Older versions installed as Memo.app. Remove it only if it is this app (same bundle id).
OLD="$HOME/Applications/Memo.app"
if [ -d "$OLD" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$OLD/Contents/Info.plist" 2>/dev/null)" = "$ID" ]; then
  rm -rf "$OLD"
  echo "removed old: $OLD"
fi
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Memo "$APP/Contents/MacOS/Memo"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Human Brain Memo</string>
  <key>CFBundleDisplayName</key><string>Human Brain Memo</string>
  <key>CFBundleIdentifier</key><string>$ID</string>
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

# Daily carry-over even when the app isn't running: launchd runs `Memo --rollover`
# at 00:05, at login, and after waking if the Mac slept through 00:05.
LABEL="$ID.rollover"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
ENVXML=""
if [ -n "${MEMO_DIR:-}" ]; then
  ENVXML="<key>EnvironmentVariables</key><dict><key>MEMO_DIR</key><string>$MEMO_DIR</string></dict>"
fi
cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array>
    <string>$APP/Contents/MacOS/Memo</string>
    <string>--rollover</string>
  </array>
  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>0</integer><key>Minute</key><integer>5</integer></dict>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/human-brain-memo-rollover.log</string>
  $ENVXML
</dict></plist>
PLIST
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AGENT"
echo "daily carry-over job: $AGENT"
