#!/bin/bash
# Builds dist/OrchestrAI.app. Needs Xcode with the Metal Toolchain component.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product OrchestrAI
products="$(swift build -c release --show-bin-path)"
app="dist/OrchestrAI.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Support/Info.plist "$app/Contents/Info.plist"
cp "$products/OrchestrAI" "$app/Contents/MacOS/OrchestrAI"
find "$products" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$app/Contents/Resources/" \;

# An ad hoc signature is enough for personal use. Set SIGN_IDENTITY to keep permissions across rebuilds.
codesign --force --options runtime --entitlements Support/OrchestrAI.entitlements \
    --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app"
