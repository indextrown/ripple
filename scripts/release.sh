#!/bin/zsh
# 서명하고 공증을 받아 DMG와 업데이트 목록을 만듭니다. GitHub에 올리는 일은 .github/workflows/release.yml이 합니다.
# 필요한 것: 키체인의 Developer ID Application 인증서와 아래 환경 변수
#   NOTARY_KEY_FILE, NOTARY_KEY_ID, NOTARY_ISSUER_ID  App Store Connect API 열쇠
#   SPARKLE_PRIVATE_KEY                               project.yml의 SUPublicEDKey와 짝인 열쇠
set -euo pipefail
cd "${0:A:h}/.."
: "${NOTARY_KEY_FILE:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER_ID:?}" "${SPARKLE_PRIVATE_KEY:?}"
version=$(awk -F'"' '/MARKETING_VERSION/ {print $2}' project.yml)
notes=docs/releases/$version.md
[[ -f $notes ]] || { echo "$notes 파일이 없습니다"; exit 1; }
team=$(security find-identity -v -p codesigning | sed -nE 's/.*"Developer ID Application: .*\(([A-Z0-9]{10})\)".*/\1/p' | head -1)
[[ -n $team ]] || { echo "Developer ID Application 인증서가 없습니다"; exit 1; }
out=build/release/$version archive=build/Ripple.xcarchive
rm -rf "$out" "$archive"; mkdir -p "$out/dmg" "$out/feed"

echo "1/4 빌드 $version"
xcodegen generate --quiet
xcodebuild -project Ripple.xcodeproj -scheme Ripple -configuration Release -derivedDataPath build/rel \
  -archivePath "$archive" -destination 'generic/platform=macOS' archive -quiet \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$team"
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist Config/ExportOptions.plist -exportPath "$out/app" -quiet
app="$out/app/Ripple.app"
codesign --verify --deep --strict "$app"

echo "2/4 애플 공증"
ditto -c -k --keepParent "$app" "$out/notary.zip"
notary=(--key "$NOTARY_KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
xcrun notarytool submit "$out/notary.zip" "${notary[@]}" --wait --timeout 30m --output-format json | tee "$out/notary.json"
if [[ $(plutil -extract status raw "$out/notary.json") != Accepted ]]; then
  xcrun notarytool log "$(plutil -extract id raw "$out/notary.json")" "${notary[@]}" || true
  exit 1
fi
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute "$app"

echo "3/4 DMG"
ditto "$app" "$out/dmg/Ripple.app"
ln -s /Applications "$out/dmg/Applications"
hdiutil create -volname Ripple -srcfolder "$out/dmg" -fs HFS+ -format UDZO -ov -quiet "$out/feed/Ripple.dmg"

echo "4/4 업데이트 목록"
scripts/appcast.sh "$version" "$out/feed" build/rel/SourcePackages/artifacts/sparkle/Sparkle/bin
ls -la "$out/feed"
