#!/bin/bash
# dist/OrchestrAI.app을 만든다. Metal Toolchain이 설치된 Xcode가 필요하다.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product OrchestrAI
swift build -c release --product OrchestrAIMailReader
swift build -c release --product OrchestrAIPluginReader
swift build -c release --product OrchestrAIDockerReader
products="$(swift build -c release --show-bin-path)"
app="dist/OrchestrAI.app"
helpers=(MailReader PluginReader DockerReader)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Support/Info.plist "$app/Contents/Info.plist"
cp Support/Regions.tsv "$app/Contents/Resources/Regions.tsv"
cp Support/Logo.svg "$app/Contents/Resources/Logo.svg"
cp Support/MenuBarIcon.svg "$app/Contents/Resources/MenuBarIcon.svg"
cp Support/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp "$products/OrchestrAI" "$app/Contents/MacOS/OrchestrAI"
cp -R plugins "$app/Contents/Resources/Plugins"
for name in "${helpers[@]}"; do
    helper="$app/Contents/XPCServices/$name.xpc"
    mkdir -p "$helper/Contents/MacOS"
    cp "Support/$name-Info.plist" "$helper/Contents/Info.plist"
    cp "$products/OrchestrAI$name" "$helper/Contents/MacOS/OrchestrAI$name"
done
find "$products" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$app/Contents/Resources/" \;

# 임시 서명으로 다시 빌드하면 키체인의 열쇠와 권한을 이어 쓰지 못한다. 계속 쓸 앱은 SIGN_IDENTITY를 지정한다.
for name in "${helpers[@]}"; do
    codesign --force --options runtime --entitlements "Support/$name.entitlements" \
        --sign "${SIGN_IDENTITY:--}" "$app/Contents/XPCServices/$name.xpc"
done
codesign --force --options runtime --entitlements Support/OrchestrAI.entitlements \
    --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app"
