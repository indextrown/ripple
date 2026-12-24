# 인증서와 배포

Ripple을 서명하고 배포하는 데 필요한 인증서와 열쇠를 어떻게 만들고 어디에 두는지 적어 둡니다.

비밀 값(`.p12`, `.p8`, 비밀번호, Sparkle 비밀 열쇠)은 저장소에 올리지 않습니다.

## 필요한 것

| 이름 | 하는 일 | 두는 곳 |
|---|---|---|
| Developer ID Application 인증서 | App Store 밖에서 나눠 주는 앱에 서명 | 맥의 키체인, GitHub 시크릿 |
| App Store Connect API 열쇠 | GitHub Actions에서 애플 공증 받기 | GitHub 시크릿 |
| Sparkle 열쇠 | 업데이트 파일이 진짜인지 확인 | 맥의 키체인, GitHub 시크릿 |

## 1. Developer ID 인증서

### Xcode에서 발급하기

1. **Xcode > Settings > Accounts**에서 개발자 계정으로 로그인합니다.
2. 팀을 고르고 **Manage Certificates**를 엽니다.
3. 왼쪽 아래 **+**를 누르고 **Developer ID Application**을 고릅니다. 계정 소유자(Account Holder)만 만들 수 있습니다.
4. 만들어졌는지 확인합니다.

   ```sh
   security find-identity -v -p codesigning | grep "Developer ID Application"
   ```

### 자동으로 만든 인증서와 다른 점

Xcode에 로그인한 채 `-allowProvisioningUpdates`로 내보내면 인증서가 없어도 서명될 수 있습니다. 이때는 비밀 열쇠가 애플 서버에 있는 클라우드 인증서를 씁니다. 서명은 됐는데 위 명령에 인증서가 나오지 않으면 이 방식입니다.

2026-12-24에 이 방식으로 서명되는 것을 확인했습니다. 처음에는 `Unable to log in with account`와 `No signing certificate "Developer ID Application" found` 오류가 났고, **Xcode > Settings > Accounts**에서 다시 로그인하니 풀렸습니다.

클라우드 인증서는 파일로 내보낼 수 없어 GitHub Actions에 넣지 못합니다. GitHub Actions로 배포하려면 **+**로 만든 인증서가 필요합니다.

### GitHub에 넣기

1. **Manage Certificates**에서 인증서를 오른쪽 클릭해 **Export Certificate**로 `.p12`를 만듭니다. 비밀번호를 정합니다.
2. 시크릿에 넣습니다. 비밀번호는 명령을 실행한 뒤 물어볼 때 입력합니다.

   ```sh
   base64 -i developer-id.p12 | gh secret set DEVELOPER_ID_P12
   gh secret set DEVELOPER_ID_P12_PASSWORD
   ```

3. `.p12`는 암호 관리자에 보관하고 맥에서는 지웁니다.

## 2. 공증용 API 열쇠

GitHub Actions에서는 Xcode 로그인을 쓸 수 없어 API 열쇠로 공증을 받습니다.

1. [App Store Connect > 사용자 및 액세스 > 통합](https://appstoreconnect.apple.com/access/integrations/api)에서 **팀 키**를 만듭니다. 권한은 **App Manager**입니다.
2. `.p8` 파일을 받습니다. 한 번만 받을 수 있습니다.
3. 시크릿에 넣습니다.

   ```sh
   gh secret set NOTARY_KEY < AuthKey_XXXXXXXXXX.p8
   gh secret set NOTARY_KEY_ID
   gh secret set NOTARY_ISSUER_ID
   ```

## 3. Sparkle 열쇠

0.1.1에서 새로 만들었습니다. 공개 열쇠는 `project.yml`의 `SUPublicEDKey`에, 비밀 열쇠는 만든 맥의 키체인(계정 `com.indextrown.Ripple`)과 `SPARKLE_PRIVATE_KEY` 시크릿에 있습니다.

- GitHub 시크릿은 다시 꺼내 볼 수 없으니 비밀 열쇠를 암호 관리자에도 보관합니다.
- 0.1.0을 만든 맥에는 옛 열쇠가 남아 있을 수 있습니다. 그 열쇠로 새 버전을 서명하지 않습니다.
- Sparkle 열쇠와 애플 서명 팀을 한꺼번에 바꾸면 쓰던 앱이 업데이트를 받지 못합니다. 하나씩만 바꿉니다.

## 새 버전 내기

[README의 새 버전 내기](../README.md#새-버전-내기)를 따릅니다. 시크릿 여섯 개가 모두 있어야 합니다. 2026-12-24에는 `SPARKLE_PRIVATE_KEY`만 넣었고, 나머지 다섯 개를 넣기 전이라 GitHub Actions의 서명과 공증은 아직 돌려 보지 않았습니다.

```sh
gh secret list
```

시크릿을 바꿨다면 릴리스를 만들지 않는 연습 실행으로 서명과 공증을 먼저 확인합니다.

```sh
gh workflow run release.yml -f dry_run=true
```
