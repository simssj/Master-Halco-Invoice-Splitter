#!/bin/bash
# Builds "Master Halco Invoice Splitter.app" next to this script.
# Requires Xcode or the Command Line Tools (run `xcode-select --install` if needed).
set -e
cd "$(dirname "$0")"

APP="Master Halco Invoice Splitter.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

ARCH=$(uname -m)
swiftc -O -target "$ARCH-apple-macos13.0" -o "$APP/Contents/MacOS/MasterHalcoInvoiceSplitter" Sources/main.swift \
    -framework Cocoa -framework PDFKit

cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built: $(pwd)/$APP"
echo "Drag it to /Applications, then drop a PDF on its window or Dock icon."
echo "First launch: right-click the app > Open (it's unsigned)."
