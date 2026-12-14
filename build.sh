#!/bin/bash
# Builds DailyTasks.app from src/DailyTasks.swift into this folder.
set -euo pipefail
cd "$(dirname "$0")"

SRC="src/DailyTasks.swift"
BIN=".build/DailyTasks"
APP="DailyTasks.app"

mkdir -p .build

echo "Compiling..."
swiftc -parse-as-library -O "$SRC" -o "$BIN" -framework AppKit -framework SwiftUI

echo "Assembling $APP..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/DailyTasks"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>DailyTasks</string>
  <key>CFBundleExecutable</key><string>DailyTasks</string>
  <key>CFBundleIdentifier</key><string>playground.daily-tasks</string>
  <key>CFBundleVersion</key><string>1.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

echo "Done: $APP"
echo "Run it with: open $APP"
