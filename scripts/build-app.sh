#!/bin/bash
# dist/OrchestrAI.app을 만든다. Metal Toolchain이 설치된 Xcode가 필요하다.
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

# 혼자 쓸 때는 임시 서명으로 충분하다. 다시 빌드해도 권한을 유지하려면 SIGN_IDENTITY를 지정한다.
codesign --force --options runtime --entitlements Support/MailReader.entitlements \
    --sign "${SIGN_IDENTITY:--}" "$helper"
codesign --force --options runtime --entitlements Support/OrchestrAI.entitlements \
    --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app"
