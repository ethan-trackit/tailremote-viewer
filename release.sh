#!/bin/sh
# Developer ID로 서명하고 Apple의 공증을 받아 GitHub 릴리스에 올린다. 설치된 앱은 스스로 업데이트한다.
# 실행하기 전에 Packaging/Info.plist의 버전 두 개를 올린다. 앱은 CFBundleVersion이 커졌을 때만 업데이트한다.
# 바뀐 점을 적으려면: NOTES="..." ./release.sh
# 공증 계정은 처음 한 번 등록한다: xcrun notarytool store-credentials taleremote
# 키체인에 이미 저장한 이름이라 taleremote라는 철자를 그대로 쓴다.
set -eu
cd "$(dirname "$0")"
repo="ethan-trackit/tailremote-viewer"

./build.sh
app="build/TailRemote Viewer.app"
if ! codesign -dvv "$app" 2>&1 | grep -q "^Authority=Developer ID Application"; then
    echo "Developer ID 인증서로 서명되지 않아서 공증을 받을 수 없습니다." >&2
    exit 1
fi

version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
mkdir -p build/download
zip="build/download/TailRemote-Viewer-$version.zip"

rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
xcrun notarytool submit "$zip" --keychain-profile taleremote --wait
# 공증이 거절됐으면 여기서 실패한다.
xcrun stapler staple "$app"
spctl --assess --type execute --verbose "$app"

# 공증 결과를 붙인 앱으로 다시 압축한다.
rm "$zip"
ditto -c -k --keepParent "$app" "$zip"

# 앱이 읽는 업데이트 목록을 새 버전만 남겨 다시 만든다. 서명 키는 키체인에 있다.
find build/download -name 'TailRemote-Viewer-*.zip' ! -name "TailRemote-Viewer-$version.zip" -delete
rm -f build/download/appcast.xml
.build/arm64/artifacts/sparkle/Sparkle/bin/generate_appcast --account taleremote-viewer \
    --maximum-deltas 0 --download-url-prefix "https://github.com/$repo/releases/download/v$version/" build/download

# 앱은 가장 최근 릴리스의 appcast.xml을 읽는다. 올리는 순간 설치된 앱에 배포된다.
gh release create "v$version" "$zip" build/download/appcast.xml --repo "$repo" --title "$version" \
    --notes "${NOTES:-TailRemote Viewer $version}"
