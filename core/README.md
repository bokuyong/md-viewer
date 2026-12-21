# core — iOS/Android 공용 렌더링 코어

두 앱은 이 폴더를 **복사하지 말고 상대 경로로 참조**한다. 수정이 필요하면 core에서 고치고 양쪽이 같이 쓴다.

## 구성

| 경로 | 역할 |
|---|---|
| `cmark-gfm/` | GitHub 공식 cmark-gfm C 소스(BSD-2). 마크다운 파서 |
| `mdview/mdview.h, mdview.c` | 진입점 `mdview_render(md, len, &out_len)` → HTML 조각(malloc), `mdview_free`로 해제 |
| `web/template.html` | 뷰어 페이지. 자리표시자 `{{NONCE}}`(2곳) `{{CSS}}` `{{CONTENT}}` `{{JS}}` |
| `web/viewer.css, viewer.js` | 표 래핑·전체화면, 이미지 확대, 목차, 검색, 테마, 글자 크기 |
| `samples/` | 검증용 md(표, base64 3MB, 보안, 대용량). `python3 tools/make_samples.py`로 재생성 |
| `tools/mdview_cli.c` | 데스크톱 검증 CLI: `mdview_cli web 입력.md 출력.html` |

## 앱 연동 규칙 (양쪽 공통)

1. **페이지 조립**: template의 `{{CSS}}` `{{JS}}`에 파일 내용을 그대로 넣고, `{{CONTENT}}`에 `mdview_render` 결과, `{{NONCE}}` 두 곳에 문서마다 새로 만든 무작위 문자열을 넣는다. CSS/JS/template은 앱 시작 시 한 번 읽어 메모리에 둔다.
2. **로드**: 조립된 HTML 문자열을 WebView에 로드한다. 기준 URL(base URL)은 md 파일이 있는 폴더로 잡아 상대 경로 이미지가 열리게 한다(가능한 범위에서).
3. **WebView 설정**: JavaScript 켬(우리 viewer.js용, 문서 스크립트는 CSP가 막음), 네트워크 로드 차단, 파일 접근은 필요한 범위만.
4. **JS → 네이티브 메시지**: viewer.js가 JSON 문자열 `{"type","payload"}`을 보낸다.
   - iOS: `webkit.messageHandlers.mdview`
   - Android: `addJavascriptInterface` 이름 `MdviewBridge`, 메서드 `postMessage(String)`
   - type: `ready`(렌더 완료), `link`(외부 링크 href), `modal`(표·이미지 전체화면 열림/닫힘 bool)
5. **링크 처리**: `link`로 받은 href는 `http`, `https`, `mailto` 스킴만 OS에 넘긴다. 그 외(`javascript:` 등)는 무시. 상대 경로 `.md` 링크는 같은 앱에서 연다(가능하면).
6. **네이티브 → JS**: `window.mdview.toc()`(JSON 문자열 `[{level,text,id}]`), `scrollTo(id)`, `setFontSize(px)`, `setTheme('light'|'dark'|'')`, `find(q)`→개수, `findNext()`, `findPrev()`, `clearFind()`, `back()`→모달 닫았으면 true, `scrollRatio()`, `restoreScroll(r)`.
7. **뒤로가기**: 먼저 `mdview.back()`을 호출해 true면 화면 이동을 하지 않는다.
8. **파싱은 백그라운드 스레드**에서, WebView는 앱 시작 시 미리 하나 만들어 둔다(콜드 스타트 단축).

## HTML 파일(.html/.htm) 보기 — 2026-12-21 추가

같은 앱에서 md와 html을 둘 다 연다.

1. 확장자(또는 MIME `text/html`)가 html이면 `mdview_render`를 **건너뛰고**, 파일 텍스트(UTF-8 정규화 후)를 그대로 `{{CONTENT}}`에 넣는다. 나머지 조립(nonce, CSS, JS)은 md와 같다.
2. 문서 안 `<html>/<head>/<body>` 태그는 브라우저가 무시하고 안의 내용과 `<style>`은 살아난다. 문서 자체 스타일이 우리 CSS 위에 적용될 수 있는데 의도된 동작이다.
3. 보안은 md와 동일하게 template의 CSP가 맡는다: 문서 스크립트·인라인 이벤트·iframe·object·폼 전송·`<base>`·외부 요청 전부 차단. 즉 **문서형 HTML은 보이고, 스크립트로 동작하는 웹앱은 동작하지 않는다**(의도).
4. `<link rel=stylesheet>`·외부 폰트는 CSP로 막힌다(오프라인·무추적 원칙). 상대 경로 이미지는 md와 같은 방식으로 문서 폴더에서 푼다.
5. 표·이미지·목차·검색·테마·글자 크기 기능은 viewer.js가 그대로 적용한다.
6. 파일 연결: iOS/mac `public.html`(LSHandlerRank **Alternate** — 브라우저를 밀어내지 않게), Android `text/html` + `.html/.htm` 패턴, Windows 명령줄 인자·열기 대화상자 필터에 html 추가.

## 검증 기준

- 맥 기준 변환 시간(`mdview_cli`): 표 0.5ms, base64 3.2MB 15ms, 200KB 문서 6ms.
- `samples/03_보안.md`에서 아무 스크립트도 실행되지 않아야 한다.
