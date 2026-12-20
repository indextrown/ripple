#!/bin/zsh
# 서명하고 공증을 받아 DMG와 업데이트 목록을 만듭니다. GitHub에 올리는 일은 하지 않습니다.
# 필요한 것: Xcode에 로그인한 개발자 계정, 로그인 키체인의 Sparkle 열쇠(com.indextrown.Ripple)
set -euo pipefail
cd "${0:A:h}/.."
version=$(awk -F'"' '/MARKETING_VERSION/ {print $2}' project.yml)
out=build/release/$version archive=build/Ripple.xcarchive
rm -rf "$out" "$archive"; mkdir -p "$out/app" "$out/dmg" "$out/feed"

echo "1/5 빌드 $version"
xcodegen generate --quiet
xcodebuild -project Ripple.xcodeproj -scheme Ripple -configuration Release -derivedDataPath build/rel \
  -archivePath "$archive" -destination 'generic/platform=macOS' -allowProvisioningUpdates archive -quiet

echo "2/5 애플에 공증 요청"
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist Config/ExportOptions.plist \
  -exportPath "$out/upload" -allowProvisioningUpdates -quiet

echo "3/5 공증 기다리기"
for i in {1..60}; do
  xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$out/app" -allowProvisioningUpdates >"$out/notary.log" 2>&1 && break
  [[ $i == 60 ]] && { tail -20 "$out/notary.log"; exit 1; }
  sleep 15
done
app="$out/app/Ripple.app"
xcrun stapler validate "$app"
spctl --assess --type execute "$app"
codesign --verify --deep --strict "$app"

echo "4/5 DMG"
ditto "$app" "$out/dmg/Ripple.app"
ln -s /Applications "$out/dmg/Applications"
hdiutil create -volname Ripple -srcfolder "$out/dmg" -fs HFS+ -format UDZO -ov -quiet "$out/feed/Ripple.dmg"

echo "5/5 업데이트 목록"
tools=build/rel/SourcePackages/artifacts/sparkle/Sparkle/bin
key=$(mktemp -u)
trap 'rm -f "$key"' EXIT
(umask 077; "$tools/generate_keys" --account com.indextrown.Ripple -x "$key" >/dev/null)
cp "docs/releases/$version.md" "$out/feed/Ripple.md"
"$tools/generate_appcast" --ed-key-file "$key" --embed-release-notes \
  --download-url-prefix "https://github.com/indextrown/ripple/releases/download/v$version/" \
  --link "https://github.com/indextrown/ripple" "$out/feed"
rm -f "$out/feed/Ripple.md"
ls -la "$out/feed"
