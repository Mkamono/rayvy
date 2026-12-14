#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

app="dist/Rayvy.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

swift build -c release --arch arm64
bin=$(swift build -c release --arch arm64 --show-bin-path)
cp "$bin/Rayvy" "$app/Contents/MacOS/Rayvy"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"

if [[ -n "${VERSION:-}" ]]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
fi

codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
