<p align="center"><img src="docs/images/icon.png" width="112" alt="Ripple 아이콘"></p>
<h1 align="center">Ripple</h1>
<p align="center">마우스를 꾹 누르면 커서 자리에 링이 열리는 맥 앱이에요.<br>칸 쪽으로 밀었다 놓으면 바로 실행돼요.</p>
<p align="center"><img src="docs/images/ring.png" width="560" alt="커서 자리에 열린 링. PDF 6분할 칸을 고르고 있다"></p>

## 할 수 있는 일

| 기능 | 설명 |
|---|---|
| 덮개 닫아도 켜두기 | 외부 모니터 없이 맥북을 닫아도 작업이 이어져요. 정한 시간이 지나면 저절로 꺼져요 |
| 앱, 폴더, 링크 열기 | ChatGPT처럼 자주 쓰는 앱을 칸에 넣어 두고 바로 열어요 |
| 앱 전환 | 켜져 있는 앱을 두 번째 링에서 골라요 |
| PDF 합치기 | 파일을 끌어 순서를 정하고 하나로 합쳐요 |
| PDF 6분할 | 여러 쪽을 한 장에 모아요. 2분할과 4분할도 돼요 |
| PDF를 이미지로 | 쪽마다 PNG나 JPG로 저장해요 |

여덟 칸은 모두 바꿀 수 있어요.

## 설치하기

macOS 14 이상에서 쓸 수 있어요. 애플 칩과 인텔 맥을 모두 지원해요.

1. [최신 버전](https://github.com/indextrown/ripple/releases/latest)에서 `Ripple.dmg`를 내려받아요.
2. DMG를 열고 Ripple을 **응용 프로그램** 폴더로 끌어다 놓아요.
3. Ripple을 열고 안내에 따라 권한을 허락해요.

| 권한 | 쓰는 곳 | 꼭 필요한가요 |
|---|---|---|
| 손쉬운 사용 | 다른 앱 위에서 꾹 누르는 것을 알아채요 | 네 |
| Ripple 도우미 (백그라운드에서 허용) | 맥의 잠자기 설정을 바꿔요 | 덮개 켜두기를 쓸 때만 |

## 링 쓰기

1. 왼쪽 버튼을 0.4초 동안 꾹 눌러요. 링이 열려요.
2. 원하는 칸 쪽으로 밀었다 놓아요. 그 칸이 실행돼요.

가운데에서 손을 떼면 링이 고정돼요. 그때는 칸을 눌러 실행하세요. 닫으려면 `Esc`를 누르거나 링 밖을 눌러요.

설정에서 휠 버튼, 마우스 옆 버튼, `Option` 키로도 열 수 있어요. 그림이나 영상 편집처럼 버튼을 누른 채 쓰는 앱은 제외 목록에 넣어 두세요.

### 칸 바꾸기

링의 **칸 바꾸기**나 메뉴 막대의 Ripple 아이콘에서 설정을 열어요. 줄을 끌어 순서를 바꾸고, Finder에서 앱이나 폴더를 줄 위로 끌어다 넣어요.

## 덮개 닫아도 켜두기

링이나 메뉴 막대에서 켜요. 다음 중 하나가 되면 저절로 꺼지고, 맥의 잠자기 설정도 원래대로 돌아와요.

- 정한 시간(1·2·4·8시간)이 지났을 때
- 배터리가 정한 만큼 줄었을 때 (처음 값은 20%)
- 맥이 뜨거워졌을 때
- **전원 뺄 때까지**를 골랐는데 전원을 뺐을 때
- Ripple이 꺼지거나 멈췄을 때

덮개를 다시 열면 그동안 정말 켜져 있었는지 알려 줘요.

> [!WARNING]
> 켜 둔 맥북을 가방에 넣지 마세요. 열이 빠지지 않아 뜨거워져요.

## 업데이트

새 버전을 받는 방식을 설정에서 골라요.

| 방식 | 동작 |
|---|---|
| 조용히 업데이트 | 내려받아 두고, 맥을 쓰지 않을 때 바꿔요 |
| 물어보고 업데이트 | 바뀐 점을 보여 주고 허락을 받아요 (처음 값) |
| 직접 확인 | **업데이트 확인**을 누를 때만 찾아요 |

덮개 켜두기를 쓰거나 PDF를 만드는 중이면 끝날 때까지 기다려요.

## 지우기

**설정 > 정보 > Ripple 지우기**를 누르세요. 도우미, 권한, 바꾼 설정을 되돌리고 앱을 휴지통에 넣어요.

앱만 휴지통에 넣었다면 **시스템 설정 > 일반 > 로그인 항목 및 확장 프로그램**에서 Ripple을 꺼 주세요.

## 개인정보

Ripple은 파일을 이 맥에서만 처리하고 사용 기록을 모으지 않아요. 새 버전을 확인할 때만 GitHub에 접속해요.

## 0.1.1에서 알아 둘 점

- 왼쪽 버튼을 누르고 있는 동안에는 아래 앱에 누름이 전해지지 않아요. 그래서 브라우저 뒤로 버튼의 ‘길게 누르기’ 같은 동작은 링으로 바뀌어요.
- 덮개를 닫을 때 화면을 잠글지는 맥의 **잠금 화면** 설정을 따라요.
- 암호가 걸린 PDF는 다룰 수 없어요.
- 덮개를 오래 닫아 두는 시험은 아직 진행 중이에요. 확인한 것과 남은 것은 [시험 기록](docs/testing.md)에 있어요.

## 직접 빌드하기

Xcode 26과 [XcodeGen](https://github.com/yonaskolb/XcodeGen)이 필요해요.

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig   # 서명 팀을 채워요
xcodegen generate
open Ripple.xcodeproj
```

시험은 두 가지예요.

```sh
(cd Packages/RippleCore && swift test)         # 시스템을 건드리지 않는 핵심 로직
Ripple.app/Contents/MacOS/Ripple --selftest    # Debug 빌드 전용. 30초쯤 마우스가 저절로 움직여요
```

| 폴더 | 내용 |
|---|---|
| `App` | 링, 설정, PDF 창, 업데이트 |
| `Helper` | 잠자기 설정만 바꾸는 관리자 도우미 |
| `Packages/RippleCore` | 링 방향, 누름 판단, 켜두기 약속, PDF 처리 |
| `scripts/release.sh` | 서명, 공증, DMG와 업데이트 목록 만들기 |

### 새 버전 내기

GitHub Actions가 서명하고 공증을 받아서 어느 맥에서든 낼 수 있어요.

1. `project.yml`의 `MARKETING_VERSION`과 `CURRENT_PROJECT_VERSION`을 올리고, `docs/releases/<버전>.md`에 바뀐 점을 써서 `main`에 머지해요.
2. `gh workflow run release.yml`을 실행하거나 Actions 탭에서 **Release**를 실행해요.
3. 만들어진 릴리스 초안을 확인하고 공개해요. 공개하면 쓰던 앱에도 업데이트가 나가요.

저장소 시크릿에는 `DEVELOPER_ID_P12`, `DEVELOPER_ID_P12_PASSWORD`, `NOTARY_KEY`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`, `SPARKLE_PRIVATE_KEY`가 있어야 해요. 인증서와 열쇠를 만드는 방법은 [인증서와 배포](docs/releasing.md)에 있어요.

## 라이선스

[MIT 라이선스](LICENSE)예요. 저작권 표시를 남기면 누구나 쓰고, 고치고, 나눠 줄 수 있어요.

업데이트에는 [Sparkle](https://sparkle-project.org)을 써요. 사용 조건은 [Licenses.txt](App/Resources/Licenses.txt)에 있어요.
