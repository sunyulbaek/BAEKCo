# BAEKCo

**모바일 기기를 맥에 잇는 앱.** BAEKCODE 의 *Connect · Companion*.

[홈페이지](https://sunyulbaek.github.io/BAEKCo/) · [내려받기](https://github.com/sunyulbaek/BAEKCo/releases/latest)

![BAEKCo](docs/assets/app-devices.jpg)

| 탭 | 하는 일 |
|---|---|
| 기기 | 갤럭시 여러 대를 카드로 보고, 골라서 화면을 동시에 띄우기 |
| 발표 | PowerPoint·Keynote 대본을 폰·태블릿에 띄우기, 보조 모니터 켜기/끄기 |
| 사진 | 폰 사진·스크린샷·카톡 사진을 맥으로 가져오기 |

## 연결 방법
- **케이블**: 꽂으면 바로. Wi-Fi 가 없어도 된다.
- **폰 핫스팟**: 맥이 갤럭시 핫스팟에 붙으면 자동 연결. 공유기·케이블이 필요 없다.
- **같은 Wi-Fi**: 기억한 기기는 자동, 처음이면 [기기 찾기].
- **Tailscale**: 맥과 폰에 깔려 있으면 100.x 주소로 Wi-Fi 가 달라도 연결.

갤럭시는 처음 한 번 *개발자 옵션 → USB 디버깅*을 켜야 한다. 맥에는 `scrcpy` 와 `android-platform-tools` 가 필요하다(Homebrew).

## 대본·보조 모니터
기기에 앱을 깔지 않는다. 맥 앱이 작은 웹 서버(켜져 있을 때만, 주소에 열쇠 포함)를 열고 폰·태블릿 브라우저가 연다.
갤럭시는 버튼 한 번(adb reverse), 아이폰·아이패드는 QR. 보조 모니터는 macOS 비공개 API(CGVirtualDisplay)와 화면 녹화 권한을 쓴다.

## 빌드
`./build.sh` → `dist/` (`./build.sh mac` 은 맥 앱만). Xcode Command Line Tools 만 있으면 된다.
인증서 없이 서명하므로 다시 빌드하면 화면 녹화 권한을 새로 켜야 한다.

```
macos/Sources/Devices.swift      기기 찾기·재연결·미러링      Presenter.swift / Server.swift  대본·웹 서버
macos/Sources/SideDisplay.swift  보조 모니터                 Tiger.swift / Views.swift       백호·화면
macos/Resources/presenter.html   폰·태블릿에서 보이는 화면     macos/photos.sh                 사진 가져오기
```

Windows 용(`windows/`)은 미러링만 된다. 대본·보조 모니터·여러 대 관리는 아직 맥 전용이다.

© 2027 BAEKCODE (백코드) · Developed by Sunyul Baek · Powered by scrcpy, Android Platform Tools
