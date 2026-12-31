#!/bin/bash
# Builds DailyTasks.app from src/*.swift into this folder.
set -euo pipefail
cd "$(dirname "$0")"

SOURCES=(src/DailyTasks.swift src/Theme.swift src/PixelArt.swift)
BIN=".build/DailyTasks"
APP="DailyTasks.app"

mkdir -p .build

echo "Compiling..."
swiftc -parse-as-library -O "${SOURCES[@]}" -o "$BIN" -framework AppKit -framework SwiftUI

echo "Assembling $APP..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/PixelFont"
cp "$BIN" "$APP/Contents/MacOS/DailyTasks"

# Bundled pixel font (Pixelify Sans, SIL OFL 1.1 — see Fonts/OFL.txt).
# Registered at launch via ATSApplicationFontsPath; the app falls back to
# system fonts if the files are missing, so this can never break the build.
cp Fonts/PixelifySans-400.ttf Fonts/PixelifySans-700.ttf "$APP/Contents/Resources/PixelFont/"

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
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>ATSApplicationFontsPath</key><string>PixelFont</string>
</dict>
</plist>
PLIST

echo "Done: $APP"
echo "Run it with: open $APP"

# §Selftest: headless checks — tolerant decoders, hover-clamp geometry,
# pixel-grid audits — plus previews/art.png for eyeball QA. Compiles the
# same sources with -D SELFTEST; the app build itself is untouched.
echo "Selftest..."
swiftc -parse-as-library -O -D SELFTEST "${SOURCES[@]}" src/SelfTest.swift \
    -o .build/DailyTasks-selftest -framework AppKit -framework SwiftUI
.build/DailyTasks-selftest