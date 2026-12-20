# 꾹 (가칭)

마우스를 꾹 누르면 커서 자리에 원형 메뉴가 열리는 맥 앱입니다. 원하는 쪽으로 밀었다 놓으면 실행됩니다.

지금은 0.1.0을 만들기 전에 가장 불확실한 두 가지를 확인하는 **시험 앱**만 있습니다.

1. 왼쪽 버튼을 꾹 눌러 링을 열 때, 아래 앱의 버튼이 함께 눌리지 않는지
2. 덮개를 닫아도 맥이 깨어 있고, 끝나면 되돌아오는지

결과는 [docs/lab.md](docs/lab.md)에 적습니다.

## 실행하기

macOS 14 이상, Xcode 26, [XcodeGen](https://github.com/yonaskolb/XcodeGen)이 필요합니다.

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig   # 서명 팀을 채웁니다
xcodegen generate
open Kkuk.xcodeproj                                      # KkukLab을 실행합니다
```

## 시험하기

```sh
(cd Packages/KkukCore && swift test)
KkukLab.app/Contents/MacOS/KkukLab --selftest            # 몇 초 동안 마우스가 저절로 움직입니다
```

`--selftest --compare`를 붙이면 누름을 바로 전달하는 방식과 비교합니다.

## 폴더

| 폴더 | 내용 |
|---|---|
| `Packages/KkukCore` | 링 방향 계산, 누름 판단, 덮개 기록 판정, 되돌리기 감시. 시스템 없이 시험합니다 |
| `App/Lab` | 시험 앱 |
| `Config` | 빌드 설정. `Local.xcconfig`는 올리지 않습니다 |
