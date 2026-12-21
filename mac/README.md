# MD 뷰어 — macOS (포터블 단일 앱)

결과물(포터블): `dist/MD 뷰어.app`(약 1.8MB, 유니버설 arm64+x86_64, macOS 13+) 한 개와 배포용 `dist/MD-Viewer-mac.zip`.
설치 과정이 없습니다. 어디에 두든 더블클릭하면 실행되고, 웹 자원(template/CSS/JS)·아이콘·번역까지 모두 번들 안에 들어 있습니다(외부 프레임워크 없음, C 코어는 정적 링크).

## 빌드
    cd mac
    TEAM_ID=… sh tools/build.sh              # 포터블 배포본(진단 플래그 포함): dist/ 에 .app + zip
    sh tools/verify.sh                       # 샘플 열기·창 캡처·자동 새로고침 검사 → verification/
    TEAM_ID=… sh tools/archive_appstore.sh   # Mac App Store 아카이브 → App Store Connect 업로드(자동 서명)
    TEAM_ID=… sh tools/archive_appstore.sh export   # 업로드 없이 .pkg 만 만들기
    sh tools/store_shots.sh                  # 스토어 스크린샷 2880x1800 → ../store/mac/screenshots

- 팀 ID 는 파일에 적지 않고 `TEAM_ID` 환경 변수로만 넘깁니다(project.yml 은 `${TEAM_ID}`).
- 번들 ID `com.harrycode.mdviewer`(iOS 와 같은 App Store Connect 레코드, Universal Purchase).
- 스토어 빌드에는 진단 코드(`MDVIEW_DIAG`: 자동 검증 훅·창 크기 인자·sysctl 실행 시각)가 들어가지 않습니다. `build.sh` 만 `-DMDVIEW_DIAG` 로 빌드합니다.
- 아이콘: `../store/icon/full.png` → `swift tools/make_mac_icon.swift ../store/icon/full.png MDViewerMac/Resources/Assets.xcassets/AppIcon.appiconset` (맥 규격 824px 둥근 사각형 + 그림자).
- 개인정보 매니페스트 `Resources/PrivacyInfo.xcprivacy`: 추적·수집 없음, UserDefaults(CA92.1), 파일 수정 시각(3B52.1, 자동 새로고침).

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
