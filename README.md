# BAEKCo

**모바일 기기를 맥에 잇는 앱.** BAEKCODE 의 *Connect · Companion*.

[홈페이지](https://sunyulbaek.github.io/BAEKCo/) · [내려받기](https://github.com/sunyulbaek/BAEKCo/releases/latest)

![BAEKCo](docs/assets/app-devices.jpg)

| 탭 | 하는 일 |
|---|---|
| 기기 | 갤럭시 여러 대를 카드로 보고, 골라서 화면을 동시에 띄우기 |
| 발표 | PowerPoint·Keynote 대본을 폰·태블릿에 띄우기, 보조 모니터 켜기/끄기 |
| 요크 | 폰을 BAEKGAME 조이스틱으로 쓰기. 친구는 QR만 찍으면 앱 없이 참여하고 자기 화면도 본다 |
| 서버 | 리눅스 서버에 터미널·바탕화면으로 접속, GPU 사용량 보기, 구글 계정으로 폰과 동기화 |
| 인터넷 | 맥이나 폰의 인터넷을 다른 기기와 나누는 방법 안내 |
| 사진 | 폰 사진·스크린샷·카톡 사진을 맥으로 가져오기 |

## 연결 방법
- **케이블**: 꽂으면 바로. Wi-Fi 가 없어도 된다.
- **폰 핫스팟**: 맥이 갤럭시 핫스팟에 붙으면 자동 연결. 공유기·케이블이 필요 없다.
- **같은 Wi-Fi**: 기억한 기기는 자동. 폰 앱에서는 맥 이름을 누르고 맥에서 [허용]을 누르면 끝.
- **Tailscale**: 맥과 폰에 깔려 있으면 100.x 주소로 Wi-Fi 가 달라도 연결.

갤럭시는 처음 한 번 *개발자 옵션 → USB 디버깅*을 켜야 한다. 맥에는 `scrcpy` 와 `android-platform-tools` 가 필요하다(Homebrew).

## 대본·보조 모니터
폰 앱 없이도 쓸 수 있다. 맥 앱이 작은 웹 서버(열쇠가 있는 기기만 들어온다)를 열고 폰·태블릿 브라우저가 연다.
갤럭시는 버튼 한 번(adb reverse), 아이폰·아이패드는 QR. 보조 모니터는 macOS 비공개 API(CGVirtualDisplay)와 화면 녹화 권한을 쓴다.

## 서버
`~/.ssh/config` 의 서버를 읽어 오거나 직접 더한다. 맥은 시스템 `ssh` 로, 폰은 키스토어에서 만든 열쇠로 서버에 직접 접속한다.
- 터미널은 서버에 tmux 가 있으면 세션 `baekco` 에 머물러서, 끊겨도 하던 작업이 남는다.
- 바탕화면은 `shared/desk.py` 를 SSH 명령으로 실어 보내 Xvfb 위에 띄운다. 서버에 Xvfb, xauth, 가벼운 데스크탑(Xfce 등), python3-pil 이 있어야 한다. 포트는 열지 않는다.
- 폰의 열쇠는 맥에서 [허용]을 눌러야 서버의 내 계정에 등록된다.
- 로그인하면 이름, 주소, 사용자, 포트, 공개 열쇠를 계정에 저장한다(`cloud/sync.sql`, 본인만 읽는다). 로그인하지 않아도 쓸 수 있다.
- 폰이 서버에 직접 닿지 못하면 맥을 통로로 쓴다. 내용은 폰과 서버 사이의 SSH 로 암호화된 그대로 지나간다.

## 빌드
`./build.sh` → `dist/` (`./build.sh mac` 은 맥 앱만). Xcode Command Line Tools 만 있으면 된다.
인증서 없이 서명하므로 다시 빌드하면 화면 녹화 권한을 새로 켜야 한다.

```
macos/Sources/Devices.swift      기기 찾기·재연결·미러링      Presenter.swift / Server.swift  대본·웹 서버
macos/Sources/SideDisplay.swift  보조 모니터                 Tiger.swift / Views.swift       백호·화면
macos/Resources/presenter.html   폰·태블릿에서 보이는 화면     macos/photos.sh                 사진 가져오기
```

Windows 용(`windows/`)은 미러링만 된다. 대본·보조 모니터·여러 대 관리는 아직 맥 전용이다.

© 2027 BAEKCODE (백코드) · Developed by Sunyul Baek · Powered by scrcpy, Android Platform Tools, xterm.js, JSch (`shared/NOTICE.txt`)

## 폰 앱 (Android)

`android/` 에 있습니다. 안드로이드 10 이상. 화면(트랙패드·키보드·S펜·보조 모니터), 서버(터미널·바탕화면), 발표 대본, 요크(조이스틱)를 폰 앱으로 씁니다.
같은 Wi-Fi 의 맥을 저절로 찾고(Bonjour), 여러 맥을 기억해 두었다가 눌러서 바꿉니다. 맥 앱의 기기 카드에서 설치할 수 있습니다.
APK 는 GitHub Actions(`.github/workflows/phone-app.yml`)에서 빌드하고 `android/BAEKCo.apk` 로 두면 맥 앱에 함께 들어갑니다. 고칠 때마다 `android/version.txt` 를 올려 주세요.
