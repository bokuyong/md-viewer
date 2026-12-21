# MD 뷰어 — Windows (포터블 단일 exe)

설치 없이 더블클릭으로 실행되는 **MDViewer.exe 하나**. 옆에 DLL이 필요 없다. 마크다운(.md)과 HTML(.html/.htm)을 둘 다 연다.

| 항목 | 내용 |
|---|---|
| 결과물 | `dist/MDViewer.exe` (x64, 약 0.6MB), `dist/MDViewer-arm64.exe` (ARM64, 약 0.5MB) |
| 대상 | Windows 10/11 (WebView2 런타임 기본 설치됨) |
| 구성 | Win32 API + C/C++, Microsoft Edge WebView2(내장 로더, `WebView2Loader.dll` 불필요), core(cmark-gfm·mdview·template/viewer.css/viewer.js 리소스로 내장) |
| 런타임 의존 | 시스템 DLL만: kernel32, user32, gdi32, shell32, ole32, shlwapi, comdlg32, comctl32, advapi32, dwmapi, bcrypt, UCRT(`api-ms-win-crt-*`, Win10부터 OS 기본 포함). libstdc++/libgcc/winpthread/MSVC 런타임 DLL 없음 |

## 빌드 (맥에서 크로스 컴파일)

```bash
brew install zig               # 한 번만 (zig 0.17.1에서 확인)
./build.sh                     # x64 + arm64 → dist/
./build.sh x64                 # x64만
bash tests/run_host_tests.sh   # 맥에서 비UI 로직 검증 (core/build/mdview_cli 출력과 바이트 비교)
```

- core는 복사하지 않고 `../core`를 직접 컴파일한다. `core/web/*`은 빌드 때 `build/stage/web/`에 복사되어 exe 리소스로 들어간다. core를 고치면 다시 빌드만 하면 된다.
- WebView2 SDK 헤더: `third_party/webview2/include/` (NuGet `Microsoft.Web.WebView2` 1.0.4402.50, BSD 라이선스 `third_party/webview2/LICENSE.txt`). `third_party/nuget_dl/`(원본 nupkg 9.8MB)과 `third_party/ref/`(참고용 원본, `webview.h`는 404 응답이라 쓸모 없음)는 빌드에 필요 없다. 지워도 된다.
- 내장 로더는 webview/webview(MIT, `third_party/LICENSE_webview_loader.txt`)와 같은 원리로 동작한다. 레지스트리 `EdgeUpdate\ClientState\{F3017226-…}`의 `EBWebView` 경로에서 `EmbeddedBrowserWebView.dll`을 찾고, `CreateWebViewEnvironmentWithOptionsInternal`을 호출한다.
- mingw 계열에 없는 것은 직접 채웠다. `src/compat/pthread.h`는 mdview.c의 `pthread_once`를 `InitOnceExecuteOnce`로 바꿔서 winpthread가 필요 없게 한다. `src/compat/EventToken.h`도 넣었다.

## 파일 구성

```
windows/
├── build.sh, README.md
├── src/main.cpp           앱 전체(창·메뉴·WebView2·찾기·목차·설정·파일 연결·--selftest)
├── src/page.c/.h          페이지 조립(자리표시자 치환, CSP 패치, 링크 분류, html 판별). 맥에서도 테스트
├── src/wv2loader.*        WebView2Loader.dll 없이 쓰는 내장 로더
├── src/compat/, src/gen/  pthread shim, EventToken.h, cmark-gfm 생성 헤더
├── res/                   아이콘(tools/make_icon.py로 생성), 매니페스트(PerMonitorV2 DPI, comctl v6), app.rc
└── tests/                 맥 호스트 테스트
```

## 동작 요약

- **열기**: 명령줄 인자(“연결 프로그램”, exe 위에 파일 끌어다 놓기), `Ctrl+O`(필터 “Markdown/HTML (*.md;*.markdown;*.html;*.htm)”), 창에 끌어다 놓기, 최근 파일(10개), 시작 화면의 최근 파일 링크.
- **HTML 파일**: `.html/.htm`은 `mdview_render`를 건너뛰고 원문을 그대로 `{{CONTENT}}`에 넣는다(core/README.md “HTML 파일 보기”). 문서 스크립트·iframe·object·form·`<base>`·외부 CSS/폰트는 template CSP가 막는다. 자동 새로고침, 상대 이미지, 상대 `.html` 링크도 md와 같게 동작한다.
- **속도**: 시작하자마자 파일 읽기·파싱(작업 스레드)과 WebView2 환경 생성(별도 프로세스)을 동시에 시작한다. 테마와 글자 크기는 페이지를 조립할 때 `<html class/style>`로 넣으므로 첫 화면부터 적용되고 깜빡이지 않는다.
- **페이지 주소**: `https://mdview.localhost/<문서 폴더 경로>/__mdview__.html?g=N` 요청에 `WebResourceRequested`로 직접 응답한다. 문서 속 상대 이미지(`img/a.png`, `../b.png`)도 같은 호스트로 요청되므로 디스크에서 읽어 준다(이미지 확장자만). 이 때문에 CSP `img-src`에 `'self'`를 덧붙인다. 메모리에서만 바꾸고 core 파일은 그대로 둔다.
- **보안**: 그 밖의 http/https 요청은 모두 403으로 막는다. 다른 곳으로의 이동, 새 창, 다운로드, 권한 요청도 막는다. 링크는 `http/https/mailto`만 기본 브라우저로 넘기고, 상대 `.md/.html`은 앱 안에서 연다. DevTools, 스크립트 대화상자, 브라우저 단축키, 자동완성은 끈다(디버그할 때는 환경변수 `MDVIEWER_DEVTOOLS=1`).
- **브리지**: viewer.js는 iOS/Android 브리지만 안다. 그래서 문서가 만들어질 때 주입 스크립트로 `window.MdviewBridge.postMessage → chrome.webview.postMessage`를 연결한다. Esc, Backspace, Alt+←, 마우스 뒤로 버튼, Ctrl+휠도 이 스크립트가 네이티브로 넘긴다.
- **뒤로**: Esc나 Backspace를 누르면 먼저 `mdview.back()`을 호출해 표·이미지 크게 보기를 닫는다. false가 돌아오면 Esc는 찾기 막대를 닫고, Backspace는 이전 문서로 간다.
- **자동 새로고침**: 0.8초마다 수정 시각과 크기를 확인한다. 바뀌었으면 스크롤 비율을 유지한 채 다시 그린다.
- **인코딩**: UTF-8(BOM 유무 모두), UTF-16 LE/BE를 읽는다. 깨진 바이트가 정상 UTF-8 시퀀스보다 많으면 시스템 코드페이지로 읽는다(한국어 Windows = CP949).
- **설정 저장 위치**: `%LOCALAPPDATA%\MDViewer\` (settings.ini에 최근 파일·테마·글자 크기·창 위치, WebView2\에 캐시). exe 옆에 `portable.ini` 파일(내용 무관)을 두고 그 폴더에 쓸 수 있으면 exe 옆 `MDViewerData\`에 저장한다.
- **완전 포터블(선택)**: exe 옆에 `WebView2Runtime\`(Fixed Version 런타임 압축 해제본)을 두면 시스템 런타임 대신 그것을 쓴다.
- **기본 앱 등록(선택)**: 파일 → “.md 기본 앱으로 등록...”. HKCU에만 기록하므로 관리자 권한이 필요 없다. 기본으로는 .md/.markdown/.mdown/.mkd만 등록한다. HTML은 따로 묻는 창에서 “예”를 눌렀을 때만 `.html/.htm\OpenWithProgids`(연결 프로그램 목록)에 추가하고, 브라우저 기본값은 절대 바꾸지 않는다. Win10/11은 프로그램이 기본 앱을 강제로 바꿀 수 없어서, 등록이 끝나면 “연결 프로그램” 창을 띄운다. exe를 옮기면 다시 등록해야 한다. “기본 앱 등록 해제”를 누르면 모두 지운다.
- **단축키**: Ctrl+O 열기, Ctrl+F 찾기, F3/Shift+F3(Ctrl+G) 다음/이전, Ctrl+T 목차, Ctrl +/-/0 글자 크기, Ctrl+휠 글자 크기, F5/Ctrl+R 다시 불러오기, Ctrl+P 인쇄, Ctrl+W 닫기, Alt+← 이전 문서.
- **언어**: Windows UI 언어가 한국어면 한국어, 아니면 영어로 표시한다.

## 검증 상태

맥에서 한 것:
- x64/arm64 빌드 성공, 경고 0. `llvm-objdump -p`로 import가 시스템 DLL뿐임을 확인했다(위 표).
- `tests/run_host_tests.sh`: Windows 앱과 같은 코드(cmark-gfm + mdview + page.c)로 `core/samples/` 5개(md 4개 + `05_html문서.html`)를 페이지로 만들었다. 다섯 개 모두 `core/build/mdview_cli` 결과와 **바이트 단위로 같다**. 페이지 조립, CSP 패치, 링크 분류, html 판별 단위 테스트도 통과했다.
- 주입 브리지 스크립트를 node에서 가짜 `chrome.webview`로 실행해 메시지 형식을 확인했다.

**실제 Windows PC에서는 아직 실행해 보지 않았다(이 맥에 Windows/wine 없음). 아래 체크리스트로 꼭 확인할 것.**

## 수동 테스트 체크리스트 (Windows 10/11 실기)

먼저 `MDViewer.exe --selftest`를 실행해 모든 항목이 [OK]인지 본다. 결과는 `%LOCALAPPDATA%\MDViewer\selftest.txt`에도 저장된다.

1. [ ] `MDViewer.exe` 더블클릭 → 시작 화면(단축키 표)이 1초 안에 뜬다. 같은 폴더에 DLL이 없다. SmartScreen 경고가 뜨면 “추가 정보 → 실행”을 누른다(서명 전이라 정상).
2. [ ] `core/samples/01_표.md`를 창에 끌어다 놓기 → 표가 보인다. “크게 보기”를 누르면 전체화면, Esc로 닫힌다(창은 그대로).
3. [ ] `02_base64.md`(3MB) → 멈춤 없이 이미지가 표시된다. 이미지를 클릭해 확대한 뒤 Backspace로 닫힌다.
4. [ ] `03_보안.md`, `05_html문서.html` → 경고창이 뜨지 않고 스크립트도 실행되지 않는다. 외부 이미지·CSS를 불러오지 않고 iframe이 보이지 않는다. html의 표·제목·스타일은 보인다.
5. [ ] `04_대용량.md` → 스크롤이 부드럽다. Ctrl+F로 검색어를 입력하면 “1 / N”이 표시되고, Enter/F3/Shift+F3으로 이동하며, Esc로 막대가 닫힌다.
6. [ ] Ctrl+T 목차 팝업에서 항목을 클릭하면 해당 제목으로 이동한다. 메뉴의 “목차”도 똑같이 동작한다.
7. [ ] Ctrl +/-/0, Ctrl+휠로 글자 크기가 바뀐다. 앱을 다시 켜도 유지된다.
8. [ ] 보기 → 테마에서 라이트/다크/시스템을 바꾼다. 다크일 때 제목 표시줄도 어두워진다. 다시 켜도 유지되고 흰 화면 깜빡임이 없다.
9. [ ] 메모장에서 열어 둔 .md(그리고 .html)를 수정·저장하면 1초 안에 자동 갱신되고 스크롤 위치가 유지된다.
10. [ ] 상대 경로 이미지(`![](img/a.png)`, `![](../a.png)`, html의 `<img src="img/a.png">`)가 한글·공백이 들어간 폴더에서도 표시된다.
11. [ ] 문서 속 `https://` 링크는 기본 브라우저로 열린다. `javascript:` 링크는 아무 일도 일어나지 않는다. 상대 `other.md`/`page.html` 링크는 앱 안에서 열리고, Backspace로 돌아온다.
12. [ ] 파일 → 최근 파일 목록과 시작 화면의 최근 파일 링크로 열린다. 한글 경로가 제대로 저장된다.
13. [ ] 파일 → “.md 기본 앱으로 등록...”(HTML 질문에는 “아니요”) → 연결 프로그램 창에서 MD 뷰어를 선택하면, 탐색기에서 .md를 더블클릭했을 때 MD 뷰어로 열린다. .html은 여전히 브라우저로 열린다. 다시 등록하면서 HTML에 “예”를 누르면 .html 우클릭 → 연결 프로그램 목록에 MD 뷰어가 생긴다(기본 브라우저는 그대로). “등록 해제” 후에는 목록에서 빠진다.
14. [ ] 탐색기에서 .md/.html을 MDViewer.exe 아이콘 위로 끌어다 놓으면 열린다(명령줄 인자).
15. [ ] exe 옆에 빈 `portable.ini`를 만들고 실행하면 `MDViewerData\`에 설정과 캐시가 생기고, `%LOCALAPPDATA%\MDViewer`에는 쓰지 않는다.
16. [ ] 고DPI(150%/200%)이거나 모니터를 옮겨도 찾기 막대와 글자가 선명하다.
17. [ ] CP949로 저장된 한글 .md, UTF-16 .md가 깨지지 않는다.
18. [ ] WebView2 런타임이 없는 환경(Windows Sandbox 등)에서는 한국어 안내가 뜨고 다운로드 페이지가 열린다.
19. [ ] ARM64 PC가 있다면 `MDViewer-arm64.exe`가 동작한다.
20. [ ] 작업 관리자에서 확인: 창을 닫으면 msedgewebview2.exe 프로세스도 정리된다.

## Microsoft Store (MSIX)

```bash
# Partner Center → 앱 → 제품 관리 → 제품 ID 화면의 값으로 (없으면 PLACEHOLDER로 만들어져 업로드 불가)
IDENTITY_NAME="..." PUBLISHER="CN=..." PUBLISHER_DISPLAY_NAME="..." VERSION=1.0.0.0 bash store/make_msix.sh
```

- 결과: `dist/store/MDViewer_<버전>_x64.msix`, `..._arm64.msix` (미서명. 스토어가 서명). Partner Center 패키지 화면에 **두 개를 함께** 올린다.
  `.msixbundle`은 만들지 않는다. 맥용 makemsix는 참조형(flat) 번들만 지원하고, 스토어는 그런 번들을 받지 않는다.
- makemsix는 Microsoft msix-packaging SDK를 `--pack`으로 빌드한 것이고, 위치는 `build/makemsix/`다(빌드 방법은 make_msix.sh 머리말에 있음). 스크립트가 패키지를 만든 뒤 `unpack`으로 다시 풀어 블록맵 해시와 exe가 같은지 확인한다.
- 매니페스트: `store/AppxManifest.template.xml`
  - 표시 이름 “MD 뷰어”, 언어 ko-KR·en-US, Windows.Desktop 10.0.17763.0 이상, `runFullTrust`(Win32 앱이라 필수).
  - 파일 연결은 .md/.markdown/.mdown/.mkd와 .html/.htm 두 묶음이다. 연결 프로그램 목록에 들어갈 뿐이고, 기본 앱은 Windows가 사용자에게 묻는다.
- 아이콘: `store/make_assets.py`가 `../store/icon/full.png`, `fg.png`로 `store/Assets/*.png`와 `res/app.ico`를 만든다.
  - 맥에는 makepri가 없어서 resources.pri가 없다. 그래서 매니페스트에는 기본 이름 파일(선언 크기 그대로)을 쓴다. scale/targetsize 변형은 PRI가 생길 때를 대비해 함께 넣었다.
- 패키지로 실행되면(`GetCurrentPackageFamilyName` 성공) 설정과 WebView2 데이터는 `%LOCALAPPDATA%\Packages\<패밀리>\LocalState`에 둔다. 앱을 제거하면 같이 지워진다. `portable.ini`는 무시하고, “기본 앱 등록” 메뉴도 숨긴다(파일 연결은 매니페스트가 맡음).
- WebView2가 없거나 시작에 실패하면 모달 창 대신 창 안에 한국어 안내와 [WebView2 받기](Evergreen 부트스트래퍼 링크), [다시 시도] 버튼을 띄운다. 설치한 뒤 앱을 다시 켜지 않아도 된다.
- 스토어 스크린샷: `../store/windows/screenshots/`(1920×1080, 실제 viewer 페이지 + Windows 11 창 틀), 홍보 버전은 `../store/windows/marketing/`.
  - 다시 만들 때: `bash tests/run_host_tests.sh && python3 ../store/windows/make_screens.py && (cd ../store && swift tools/frame_screens_win.swift tools/captions_windows.tsv windows/marketing)`

## 실기 테스트 체크리스트 (스토어 제출 전 필수)

스토어 인증은 실제로 앱을 설치해서 실행한다. 아래 항목은 **Windows 10(1809 이상)과 Windows 11 PC 각 1대**에서 직접 확인해야 한다.

1. [ ] Partner Center 값으로 `make_msix.sh`를 다시 실행한다. 테스트로 설치하려면 Windows에서 Publisher와 같은 CN으로 자체 서명 인증서를 만든다(`New-SelfSignedCertificate`). 그 인증서로 `signtool sign /fd SHA256`을 하고, 인증서를 “신뢰할 수 있는 사람” 저장소에 넣은 뒤 .msix를 더블클릭해 설치한다. 시작 메뉴에 “MD 뷰어”가 아이콘과 함께 보이는지 확인한다.
2. [ ] 시작 메뉴에서 실행하면 시작 화면이 1초 안에 뜨고 크래시가 없다. `MDViewer.exe --selftest`는 패키지 밖(dist의 exe)에서 실행한다.
3. [ ] 탐색기에서 .md 파일 우클릭 → 연결 프로그램 → MD 뷰어로 열린다. .html도 목록에 나오되 기본 브라우저는 그대로다.
4. [ ] 설정이 `%LOCALAPPDATA%\Packages\...\LocalState\settings.ini`에 저장되고, 앱을 다시 켜도 테마·글자 크기·최근 파일이 유지된다.
5. [ ] 이미지가 든 문서(상대 경로·base64), 표 크게 보기, Ctrl+F, Ctrl+T, 다크 모드, 파일 자동 새로고침, 드래그 앤 드롭을 확인한다(위 “수동 테스트 체크리스트” 1~11).
6. [ ] WebView2 런타임을 지운 Windows 10(또는 Windows Sandbox)에서 크래시 없이 한국어 안내가 뜬다. [WebView2 받기]로 설치한 뒤 [다시 시도]를 누르면 바로 열린다.
7. [ ] Windows App Certification Kit(WACK)를 돌려 통과하는지 본다(Windows SDK에 포함). 아이콘·매니페스트 경고가 있으면 PRI를 만들어 다시 패키징한다(Windows에서 `makepri new` 또는 MSIX Packaging Tool).
8. [ ] ARM64 PC가 있다면 arm64 패키지도 설치해서 실행한다(없으면 x64 패키지만 먼저 제출해도 된다).
9. [ ] 앱을 제거하면 시작 메뉴와 연결 프로그램 목록에서 사라진다.

## 배포 시 참고

- 코드 서명이 없으면 SmartScreen 경고가 뜬다. 정식 배포 전에 코드 서명 인증서나 Microsoft Store/winget을 검토한다.
- 파일명은 `MDViewer.exe`, 창 제목과 메뉴는 “MD 뷰어”(영문 UI는 “MD Viewer”)다. 버전 정보 설명은 “MD Viewer - Markdown Reader”다.
