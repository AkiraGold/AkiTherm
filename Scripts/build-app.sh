#!/bin/bash
# Build AkiMacCheck.app and install it to ~/Applications (ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/AkiMacCheck.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/AkiMacCheck "$APP/Contents/MacOS/AkiMacCheck"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep -s - "$APP"

mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/AkiMacCheck.app" "$HOME/Applications/MiniFanBar.app"
cp -R "$APP" "$HOME/Applications/AkiMacCheck.app"
echo "Installed ~/Applications/AkiMacCheck.app"
echo "Open it with: open ~/Applications/AkiMacCheck.app"
