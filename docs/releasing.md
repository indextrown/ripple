# 인증서와 배포

Ripple을 서명하고 배포하는 데 필요한 인증서와 열쇠를 어떻게 만들었고 어디에 있는지 적어 둡니다.

맥이 서명과 공증을 맡고, GitHub Actions가 업데이트 서명을 맡습니다. 그래서 맥마다 열쇠를 옮기지 않아도 됩니다.

| 이름 | 하는 일 | 있는 곳 |
|---|---|---|
| Developer ID Application 인증서 | App Store 밖에서 나눠 주는 앱에 서명 | 애플 서버 (Xcode 로그인으로 사용) |
| Sparkle 열쇠 | 업데이트 파일이 진짜인지 확인 | GitHub 시크릿 `SPARKLE_PRIVATE_KEY`, 만든 맥의 키체인 |

비밀 값은 저장소에 올리지 않습니다.

## 새 맥 준비하기

1. Xcode와 [XcodeGen](https://github.com/yonaskolb/XcodeGen), [GitHub CLI](https://cli.github.com)를 설치하고 `gh auth login`을 합니다.
2. **Xcode > Settings > Accounts**에서 개발자 계정으로 로그인합니다.
3. 서명 팀을 적습니다. 이 파일은 저장소에 올라가지 않습니다.

   ```sh
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

4. 릴리스를 만들지 않는 연습으로 서명과 공증이 되는지 봅니다.

   ```sh
   scripts/release.sh --dry-run
   ```

## Developer ID 인증서

따로 내려받지 않았습니다. Xcode에 로그인한 채 `xcodebuild`에 `-allowProvisioningUpdates`를 붙이면 애플이 비밀 열쇠를 보관하는 클라우드 인증서로 서명합니다. 그래서 키체인에는 Developer ID 인증서가 보이지 않습니다.

2026-12-24에 0.1.1을 이렇게 서명하고 공증받았습니다.

### 로그인이 풀렸을 때

아래 오류가 나면 **Xcode > Settings > Accounts**에서 다시 로그인합니다.

```text
No signing certificate "Developer ID Application" found
Unable to log in with account
```

### GitHub Actions에서 서명하지 않는 까닭

GitHub 서버에는 Xcode 로그인이 없고, 클라우드 인증서는 파일로 내보낼 수 없습니다. 맥 없이 배포하려면 인증서 파일(`.p12`)과 App Store Connect API 열쇠(`.p8`)를 따로 만들어 시크릿에 넣어야 합니다.

## Sparkle 열쇠

0.1.1에서 새로 만들었습니다. 공개 열쇠는 `project.yml`의 `SUPublicEDKey`에 있습니다.

- GitHub 시크릿은 다시 꺼내 볼 수 없으니 비밀 열쇠를 암호 관리자에도 보관합니다. 만든 맥의 키체인에서는 계정 이름 `com.indextrown.Ripple`로 찾습니다.
- 0.1.0을 만든 맥에는 옛 열쇠가 남아 있을 수 있습니다. 그 열쇠로 새 버전을 서명하지 않습니다.
- Sparkle 열쇠와 애플 서명 팀을 한꺼번에 바꾸면 쓰던 앱이 업데이트를 받지 못합니다. 하나씩만 바꿉니다.

## 새 버전 내기

[README의 새 버전 내기](../README.md#새-버전-내기)를 따릅니다.

업데이트 목록 서명만 따로 시험하려면 이미 낸 버전으로 연습 실행을 합니다. 릴리스는 바뀌지 않습니다.

```sh
gh workflow run release.yml -f version=0.1.1 -f dry_run=true
```
