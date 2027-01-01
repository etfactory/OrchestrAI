#!/bin/bash
# Builds dist/OrchestrAI.app. Needs Xcode with the Metal Toolchain component.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product OrchestrAI
swift build -c release --product OrchestrAIMailReader
products="$(swift build -c release --show-bin-path)"
app="dist/OrchestrAI.app"
helper="$app/Contents/XPCServices/MailReader.xpc"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$helper/Contents/MacOS"
cp Support/Info.plist "$app/Contents/Info.plist"
cp Support/Logo.svg "$app/Contents/Resources/Logo.svg"
cp Support/MenuBarIcon.svg "$app/Contents/Resources/MenuBarIcon.svg"
cp Support/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp "$products/OrchestrAI" "$app/Contents/MacOS/OrchestrAI"
cp Support/MailReader-Info.plist "$helper/Contents/Info.plist"
cp "$products/OrchestrAIMailReader" "$helper/Contents/MacOS/OrchestrAIMailReader"
find "$products" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$app/Contents/Resources/" \;

# An ad hoc signature is enough for personal use. Set SIGN_IDENTITY to keep permissions across rebuilds.
codesign --force --options runtime --entitlements Support/MailReader.entitlements \
    --sign "${SIGN_IDENTITY:--}" "$helper"
codesign --force --options runtime --entitlements Support/OrchestrAI.entitlements \
    --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app"
