# TailRemote Viewer

[TailRemote](https://github.com/LewisOrton/tailremote) 호스트에 접속하는 macOS 전용 뷰어입니다. TailRemote와는 별개의 비공식 앱입니다.
브라우저로 접속하면 로컬 컴퓨터가 가져가는 `⌘Tab`, `⌘Space`, `⌘Q`, `⌘W` 같은 단축키를 원격 컴퓨터로 보냅니다.

## 설치

1. [최신 릴리스](https://github.com/ethan-trackit/tailremote-viewer/releases/latest)에서 zip 파일을 받아 압축을 풉니다.
2. 앱을 응용 프로그램 폴더로 옮기고 엽니다. macOS 13 이상에서 돕니다.
3. 처음 연결하면 **손쉬운 사용** 권한을 묻습니다. 시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용에서 켭니다.

권한이 없어도 화면은 나오지만 `⌘Tab`, `⌘Space` 같은 시스템 단축키는 로컬 컴퓨터가 받습니다.
새 버전은 앱이 한 시간마다 확인해 내려받고, 종료할 때 설치합니다.

## 사용

앱은 macOS 언어에 맞춰 한국어나 영어로 나옵니다. 앱만 다른 언어로 쓰려면 시스템 설정 → 일반 → 언어 및 지역 → 응용 프로그램에서 고릅니다.

- 주소에는 TailRemote 앱에 표시된 주소를 넣습니다. 예: `my-mac.tailnet.ts.net`, `192.168.0.10`
- **`⌥Esc`** 를 누르면 키보드 제어권이 원격 컴퓨터와 로컬 컴퓨터 사이에서 바뀝니다. 키보드 → 키보드 제어권 전환 키에서 `⌥Tab`, 오른쪽 `⌘`나 원하는 조합으로 바꿀 수 있습니다.
- 로컬 컴퓨터에 제어권이 있으면 키가 원격으로 가지 않습니다. `⌘Q`는 뷰어를 종료합니다.
- 접속하거나, 다른 앱에서 돌아오거나, 원격 화면을 클릭하면 제어권이 원격 컴퓨터로 갑니다.
- 접속 암호 입력란이나 뷰어 설정 창이 열려 있으면 키를 로컬 컴퓨터에서 씁니다.
- 음량, 재생, 밝기 키는 항상 로컬 컴퓨터에서 동작합니다.

### 한/영 전환

로컬 컴퓨터의 입력 소스 단축키가 F18 같은 기능 키이면, 그 키로 원격의 한/영도 바뀝니다. 오른쪽 `⌘`를 F18로 바꿔 한/영 키로 쓰는 경우가 여기에 해당합니다.

- 구름 입력기처럼 오른쪽 `⌘`나 `⌥`를 그대로 한/영 키로 쓰면 키보드 → 한/영 전환 키에서 그 키를 고릅니다. 고른 키는 원격에서 `⌘`나 `⌥`로 쓸 수 없습니다.
- Caps Lock으로 바꾸려면 키보드 → Caps Lock 키에서 한/영 전환을 고릅니다.
- `⌃Space`는 바꾸지 않고 그대로 보냅니다.

원격 Mac의 TailRemote가 2.5.1보다 오래됐으면 누른 기능 키나 `⌃Space`를 보내므로, 원격 Mac의 입력 소스 단축키도 그 키여야 합니다.

### 해상도

보기 → **원격 해상도를 로컬 컴퓨터에 맞추기**가 기본으로 켜져 있습니다.
연결할 때, 전체 화면으로 바꿀 때, 창을 다른 모니터로 옮길 때 원격 디스플레이를 로컬 컴퓨터의 화면 크기로 바꿉니다.
원격 디스플레이가 그 크기를 지원하지 않으면 가상 디스플레이를 만들지 묻습니다.
메뉴를 끄면 원래 해상도로 되돌립니다.

## 개발

| 파일 | 역할 |
|---|---|
| `KeyRouter.swift` | 키마다 로컬 컴퓨터에 넘길지 원격으로 보낼지 정한다 |
| `ToggleKey.swift` | 키보드 제어권을 바꾸는 키 |
| `HangulKey.swift` | 원격의 한/영을 바꾸는 키 |
| `KeyTable.swift` | macOS 키 코드를 호스트가 받는 키 이름으로 바꾼다 |
| `KeyboardTap.swift` | 시스템 단축키보다 먼저 키를 받는다 |
| `PageScripts.swift` | 호스트의 웹 뷰어 페이지에 키를 넣고 해상도를 바꾼다 |
| `ViewerController.swift` | 창, 웹 뷰, 클립보드, 다운로드 |
| `AppDelegate.swift` | 메뉴와 연결 창 |
| `Packaging/ko.lproj` | 한국어 번역. 코드에는 영어 문구를 적는다 |

테스트는 `./test.sh`로 돌립니다.

아이콘은 `Packaging/make-icon.swift`가 그립니다. 고친 뒤 다시 만들려면 아래 명령을 실행합니다.

```sh
swift Packaging/make-icon.swift Packaging/AppIcon.icns
```

### 빌드

`./build.sh`가 `build/TailRemote Viewer.app`을 만듭니다. Xcode 없이 Command Line Tools만 있으면 됩니다.
키체인에 Developer ID 인증서가 있으면 그것으로 서명합니다. 인증서가 없으면 다시 빌드할 때마다 손쉬운 사용 권한을 다시 등록해야 합니다.

### 배포

`Packaging/Info.plist`의 버전 두 개를 올리고 `./release.sh`를 실행합니다. Apple의 공증을 받아 GitHub 릴리스에 올리고, 설치된 앱에 배포됩니다. 처음 한 번 준비할 것이 있습니다.

- 공증 계정: `xcrun notarytool store-credentials tailremote-viewer`
- 업데이트 서명 키: Sparkle의 `generate_keys --account tailremote-viewer`. 공개 키는 `Info.plist`의 `SUPublicEDKey`에 넣습니다.

## 라이선스

[MIT](LICENSE)
