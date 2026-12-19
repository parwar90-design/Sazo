#!/bin/bash
# Builds Sazo.app and copies it to /Applications.
set -e
cd "$(dirname "$0")"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Apple's developer tools are missing. A window will open to install them."
  echo "When it finishes, run this script again."
  xcode-select --install
  exit 1
fi

echo "Building Sazo..."
rm -rf build
APP=build/Sazo.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

clang -c -O2 Sources/rim_bridge.c -o build/rim_bridge.o
swiftc -O -swift-version 5 \
  -import-objc-header Sources/rim_bridge.h \
  Sources/main.swift build/rim_bridge.o \
  -framework Cocoa -framework SwiftUI -framework ServiceManagement \
  -o "$APP/Contents/MacOS/Sazo"

cp Info.plist "$APP/Contents/Info.plist"

# App icon
ICONSET=build/AppIcon.iconset
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/icon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/icon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP"

# Remove the old Rim app if it's there
pkill -x Rim 2>/dev/null || true
rm -rf /Applications/Rim.app

pkill -x Sazo 2>/dev/null || true
rm -rf /Applications/Sazo.app
cp -R "$APP" /Applications/Sazo.app

echo ""
echo "Done. Opening Sazo..."
open /Applications/Sazo.app
echo "If macOS asks, allow Sazo in System Settings → Privacy & Security → Accessibility."
