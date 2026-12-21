# MD 뷰어 — 무료 마크다운 뷰어

휴대폰·PC 어디에 있는 `.md` 파일이든 탭 한 번에 빠르게 여는 **완전 무료** 마크다운 뷰어입니다. 광고·결제·계정·인터넷 권한이 없습니다.

- GFM 표(정렬, 넓은 표 가로 스크롤, **표 크게 보기**)와 raw HTML 표(병합 셀)
- **base64 인라인 이미지**(수 MB도 OK), 상대 경로 이미지
- 목차, 문서 내 검색, 다크 모드, 글자 크기, 체크박스, 각주, 코드 블록
- 문서 안 스크립트·외부 요청 차단(CSP + 네이티브 네트워크 차단)

## 구조

| 폴더 | 내용 |
|---|---|
| `core/` | 공용 렌더링 코어: [cmark-gfm](https://github.com/github/cmark-gfm)(서브모듈) + `mdview` C 래퍼 + 뷰어 HTML/CSS/JS. 모든 앱이 같은 코어를 씀 |
| `ios/` | iPhone/iPad 앱 (Swift, SwiftUI/UIKit, WKWebView) |
| `android/` | Android 앱 (Kotlin, Jetpack Compose, JNI, WebView). `play` / `full`(전체 .md 자동 검색) 플레이버 |
| `mac/`, `windows/` | 데스크톱 포터블 버전 (개발 중) |

## 빌드

```bash
git clone --recursive https://github.com/bokuyong/md-viewer.git
```

- 코어 검증: `core/README.md`
- iOS: `ios/README.md` (Xcode 27+)
- Android: `android/` 에서 `./gradlew assemblePlayDebug`

## 라이선스

MIT (`LICENSE`). cmark-gfm은 BSD-2-Clause.

만든 곳: 해리코드(HarryCode)
