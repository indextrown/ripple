#!/bin/zsh
# DMG가 든 폴더에 서명한 appcast.xml을 만듭니다: appcast.sh <버전> <폴더> <Sparkle 도구 폴더>
set -euo pipefail
cd "${0:A:h}/.."
: "${SPARKLE_PRIVATE_KEY:?}"
version=$1 feed=$2 tools=$3
cp "docs/releases/$version.md" "$feed/Ripple.md"
print -r -- "$SPARKLE_PRIVATE_KEY" | "$tools/generate_appcast" --ed-key-file - --embed-release-notes \
  --download-url-prefix "https://github.com/indextrown/ripple/releases/download/v$version/" \
  --link "https://github.com/indextrown/ripple" "$feed"
rm -f "$feed/Ripple.md"
# 열쇠가 앱에 든 공개 열쇠와 짝이 아니면 Sparkle은 서명을 빼고 넘어갑니다. 그런 목록은 내보내지 않습니다.
grep -q 'sparkle:edSignature=' "$feed/appcast.xml" || { echo "업데이트 서명이 없습니다. SPARKLE_PRIVATE_KEY를 확인하세요"; exit 1; }
