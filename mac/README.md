# MD 뷰어 — macOS (포터블 단일 앱)

결과물: `dist/MD 뷰어.app`(약 1.8MB, 유니버설 arm64+x86_64, macOS 13+) 한 개와 배포용 `dist/MD-Viewer-mac.zip`.
설치 과정이 없습니다. 어디에 두든 더블클릭하면 실행되고, 웹 자원(template/CSS/JS)·아이콘·번역까지 모두 번들 안에 들어 있습니다(외부 프레임워크 없음, C 코어는 정적 링크).

## 빌드
    cd mac
    sh tools/build.sh      # xcodegen → xcodebuild Release(유니버설) → 서명 → dist/ 에 .app + zip
    sh tools/verify.sh     # 샘플 열기·창 캡처·자동 새로고침 검사 → verification/

- 프로젝트는 `project.yml`(xcodegen)로 생성합니다. `MDViewerMac.xcodeproj`는 생성물입니다.
- C 코어: `../ios/MdviewCore` 로컬 Swift 패키지를 그대로 참조합니다(이미 `.macOS(.v13)` 지원).
- 웹 자원: `../core/web/*` 직접 참조. 인코딩 정리: `../ios/MDViewer/Viewer/TextDecoding.swift` 직접 참조.
- 서명: 기본은 `Apple Development`(로컬 실행용). 공개 배포는 `IDENTITY="Developer ID Application: …" sh tools/build.sh` 후 `notarytool` 공증 + `stapler`가 필요합니다(아직 하지 않음). 지금 zip을 다른 맥에 주면 Gatekeeper가 막습니다(우클릭 ▸ 열기로 우회 가능).

## 구조 (`MDViewerMac/`)
- `App/` main.swift(웹뷰 예열을 가장 먼저 시작), AppDelegate(메뉴·최근 항목·테마), 시작 창(끌어다 놓기·최근 문서).
- `Document/MarkdownDocument.swift` NSDocument(읽기 전용, md/html 공용) · RenderJob(백그라운드 읽기→UTF-8 정리→cmark 변환 또는 HTML 그대로→조립) · FileWatcher(원자적 저장도 따라감, 수정시각+크기가 바뀔 때만 다시 불러옴).
- `Viewer/` ViewerEnvironment(조립기·네트워크 차단 규칙·예열 WKWebView·`mdview:` 스킴 핸들러), 창(목차 사이드바·툴바), 뷰어(브리지·링크·검색·프린트/PDF).
- `Resources/` Info.plist(문서 유형: md=Viewer/Alternate, html=Viewer/Alternate, 일반 텍스트=None), 권한, ko/en 문자열, 아이콘.

## 보안·샌드박스
- 앱 샌드박스 + Hardened Runtime. 파일은 사용자가 고른 것(열기 창·Finder 열기·끌어다 놓기·최근 항목)만 읽습니다.
- `com.apple.security.network.client`: WKWebView의 WebContent/Networking 프로세스가 샌드박스 앱에서 뜨려면 필수입니다(없으면 WebContent가 바로 죽음). 실제 외부 요청은 template CSP + WKContentRuleList(스킴별 3개 규칙)로 막습니다.
- 문서 기준 URL은 `mdview:///문서폴더/`. 상대 경로 이미지는 앱의 스킴 핸들러가 이미지 확장자만 앱 권한으로 읽어 줍니다(WebContent에는 파일 접근을 주지 않음).
- 상대 경로 이미지·링크를 읽을 권한이 없으면 노란 안내 띠 → "폴더 접근 허용…"(NSOpenPanel) → 보안 범위 북마크로 기억.

## 단축키
⌘O 열기 · ⌘R 다시 불러오기 · ⌘F 찾기 · ⌘G/⇧⌘G 다음/이전 · ⌘E 선택 항목으로 찾기 · ⌘+/⌘−/⌘0 글자 크기 · ⌃⌘S 목차 · ⇧⌘E PDF로 내보내기 · ⌘P 프린트 · Esc 표/이미지 확대 닫기 → 찾기 닫기

## 자동 검증 훅
`open -a "dist/MD 뷰어.app" 파일.md --args -MDViewAutotest YES` 로 실행하면 ready 후 DOM 검사 결과(스크립트 실행 여부, 표·이미지 상태)를 로그에 남기고 첫 번째 넓은 표의 "크게 보기"를 눌렀다가 4초 뒤 닫습니다.
로그 보기: `log show --last 5m --predicate 'subsystem == "com.harrycode.mdviewer.mac"'`
