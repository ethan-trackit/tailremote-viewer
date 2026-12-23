#!/bin/sh
# Apple Silicon과 Intel에서 모두 도는 앱을 build/에 만든다.
# 키체인에 Apple의 Developer ID 인증서가 있으면 그것으로, 없으면 직접 만든 "TaleRemote Viewer Signing"으로 서명한다.
# 같은 인증서로 서명해야 앱을 새로 빌드해도 손쉬운 사용 권한이 유지된다.
# 다른 인증서를 쓰려면: SIGN_IDENTITY="Apple Development: ..." ./build.sh
set -eu
cd "$(dirname "$0")"

app="build/TaleRemote Viewer.app"
identity="${SIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
    identity="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"
fi
if [ -z "$identity" ]; then
    if security find-certificate -c "TaleRemote Viewer Signing" >/dev/null 2>&1; then
        identity="TaleRemote Viewer Signing"
    else
        echo "서명 인증서가 없습니다. 설치할 때 손쉬운 사용 권한을 다시 등록해야 합니다." >&2
        identity="-"
    fi
fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"

for arch in arm64 x86_64; do
    swift build -c release --product TaleRemoteViewer --triple "$arch-apple-macosx13.0" --scratch-path ".build/$arch"
    cp "$(swift build -c release --triple "$arch-apple-macosx13.0" --scratch-path ".build/$arch" --show-bin-path)/TaleRemoteViewer" "build/$arch"
done
lipo -create build/arm64 build/x86_64 -output "$app/Contents/MacOS/TaleRemoteViewer"
rm build/arm64 build/x86_64

cp Packaging/Info.plist "$app/Contents/Info.plist"
cp Packaging/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp -R Packaging/ko.lproj "$app/Contents/Resources/"
# Sparkle을 함께 배포하려면 저작권 표시도 넣어야 한다.
cp .build/arm64/artifacts/sparkle/Sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt"
sparkle="$app/Contents/Frameworks/Sparkle.framework"
ditto .build/arm64/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$sparkle"
# 샌드박스 앱에만 필요한 부분이다.
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
case "$identity" in
    # 공증을 받으려면 Apple 서버의 시각 도장과 runtime 옵션이 있어야 한다.
    "Developer ID"*) options="--timestamp --options runtime" ;;
    # runtime 옵션을 켜면 팀이 없는 인증서로 서명한 Sparkle을 불러오지 못한다.
    *) options="--timestamp=none" ;;
esac
# 안쪽부터 서명해야 바깥쪽 서명이 깨지지 않는다.
for item in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$app"; do
    codesign --force $options --sign "$identity" "$item"
done
codesign --verify --deep --strict "$app"
echo "$PWD/$app"
