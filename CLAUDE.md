# Ripple

macOS 메뉴 막대 앱입니다. 구조와 빌드 방법은 [README.md](README.md), 인증서와 열쇠는 [docs/releasing.md](docs/releasing.md)에 있습니다.

## 확인

```sh
(cd Packages/RippleCore && swift test)
xcodegen generate
xcodebuild -project Ripple.xcodeproj -scheme Ripple -configuration Debug -derivedDataPath build/dev CODE_SIGNING_ALLOWED=NO build -quiet
```

- `Ripple --selftest`는 30초쯤 마우스를 저절로 움직입니다. 사용자에게 먼저 묻습니다.
- `*.xcodeproj`는 만들어지는 파일입니다. 설정은 `project.yml`에서 바꿉니다.

## 배포

서명과 공증은 맥에서, 업데이트 목록 서명은 GitHub Actions에서 합니다. 사용자가 배포를 요청했을 때만 합니다.

### 다른 맥에서 처음 한 번

`Config/Local.xcconfig`가 없으면 처음 쓰는 맥입니다. 배포하기 전에 아래를 먼저 합니다.

1. 사용자에게 Xcode > Settings > Accounts에서 개발자 계정으로 로그인해 달라고 합니다.
2. 도구를 설치합니다. `gh auth login`은 사용자가 직접 합니다.

   ```sh
   brew install xcodegen gh
   gh auth login
   ```

3. `main`을 받고 서명 팀을 적습니다. 팀 ID는 사용자에게 묻거나 설치된 앱에서 확인합니다.

   ```sh
   git switch main && git pull
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   codesign -dvv /Applications/Ripple.app 2>&1 | grep TeamIdentifier
   ```

4. 릴리스를 만들지 않는 연습으로 서명과 공증을 확인합니다.

   ```sh
   scripts/release.sh --dry-run
   ```

Sparkle 열쇠는 옮기지 않습니다. GitHub 시크릿에 있는 것을 CI가 씁니다.

### 맥에서 할 일

1. `project.yml`의 `MARKETING_VERSION`과 `CURRENT_PROJECT_VERSION`을 둘 다 올립니다.
2. `docs/releases/<버전>.md`에 바뀐 점을 씁니다. 업데이트 창에 그대로 나옵니다.
3. PR을 만들고 CI가 통과하면 `main`에 머지한 뒤, 맥에서 `main`을 받습니다.
4. `scripts/release.sh`를 실행합니다. 서명과 공증을 받아 릴리스 초안을 만들고 `Release` 워크플로를 부릅니다. 서명만 시험할 때는 `--dry-run`을 붙입니다.
5. 초안에 `Ripple.dmg`와 `appcast.xml`이 모두 있는지 확인하고 공개합니다.

   ```sh
   gh release view v<버전> --json isDraft,assets --jq '.isDraft, .assets[].name'
   gh release edit v<버전> --draft=false --latest
   ```

`Unable to log in with account` 오류가 나면 사용자에게 Xcode > Settings > Accounts에서 다시 로그인해 달라고 합니다.

### CI가 하는 일

- `CI`: PR과 `main`에서 테스트와 서명 없는 빌드를 저절로 돌립니다.
- `Release`: 초안의 DMG가 공증받았고 버전이 맞는지 확인한 뒤, 시크릿 `SPARKLE_PRIVATE_KEY`로 `appcast.xml`에 서명해 초안에 붙입니다. 보통은 `scripts/release.sh`가 부릅니다.

  ```sh
  gh workflow run release.yml -f version=<버전>                  # 초안에 appcast.xml이 없을 때 다시 실행
  gh workflow run release.yml -f version=<버전> -f dry_run=true  # 릴리스를 바꾸지 않고 서명만 시험
  ```

CI만으로는 새 버전을 만들 수 없습니다. GitHub 서버에는 Xcode 로그인이 없어 애플 서명과 공증을 받지 못합니다.

### 지킬 것

- `appcast.xml`이 없는 릴리스를 공개하지 않습니다. 쓰던 앱의 업데이트 확인이 실패합니다.
- Sparkle 열쇠를 새로 만들거나 `SUPublicEDKey`를 바꾸지 않습니다. 꼭 필요하면 사용자에게 먼저 묻고, 애플 서명 팀과 한꺼번에 바꾸지 않습니다.
- 저장소가 공개되어 있습니다. `.p12`, `.p8`, 비밀 열쇠, `Config/Local.xcconfig`, 계정 이메일을 올리지 않습니다.
