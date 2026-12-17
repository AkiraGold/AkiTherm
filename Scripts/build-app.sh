#!/bin/bash
# Build AkiTherm.app and install it to ~/Applications (ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/AkiTherm.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/AkiTherm "$APP/Contents/MacOS/AkiTherm"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --deep -s - "$APP"

mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/AkiTherm.app" "$HOME/Applications/AkiMacCheck.app" "$HOME/Applications/MiniFanBar.app"
cp -R "$APP" "$HOME/Applications/AkiTherm.app"
echo "Installed ~/Applications/AkiTherm.app"
echo "Open it with: open ~/Applications/AkiTherm.app"
