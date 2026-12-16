#!/bin/bash
# Build MiniFanBar.app and install it to ~/Applications (ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/MiniFanBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/MiniFanBar "$APP/Contents/MacOS/MiniFanBar"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep -s - "$APP"

mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/MiniFanBar.app"
cp -R "$APP" "$HOME/Applications/MiniFanBar.app"
echo "Installed ~/Applications/MiniFanBar.app"
echo "Open it with: open ~/Applications/MiniFanBar.app"
