# 스토어 설문·심사 답변 모음 (복사용)

근거(코드 확인):
- Android `main` 매니페스트에 `<uses-permission>`이 하나도 없음(INTERNET 포함). `play` 플레이버는 추가 권한 없음. `MANAGE_EXTERNAL_STORAGE`는 `full` 플레이버(`android/app/src/full/AndroidManifest.xml`)에만 있음.
- 지원 문서: .md(마크다운)와 .html/.htm(HTML). 문서 안 스크립트·외부 리소스는 실행·로드하지 않음.
- iOS: 모든 네트워크 로드 차단(WKWebView + CSP), `Info.plist`에 `ITSAppUsesNonExemptEncryption` 선언 있음.
- 계정·광고·분석 SDK·서버 없음. 설정(테마·글자 크기·최근 문서·저장 폴더)은 기기 로컬 저장소(SharedPreferences / UserDefaults)에만 저장.

---

## (a) Google Play — 데이터 보안(Data safety)

| 질문 | 답 |
|---|---|
| 앱에서 필수 사용자 데이터 유형을 수집하거나 공유하나요? (Does your app collect or share any of the required user data types?) | **아니요 (No)** |

→ "아니요"를 고르면 암호화·삭제 요청 질문은 건너뛰고, 스토어에 **"데이터 수집 안 함 / 제3자와 데이터 공유 안 함"**으로 표시됩니다.

왜 "아니요"인가 (Google 정의 기준):
- Google의 "수집(collect)"은 **데이터가 기기 밖으로 전송되는 것**을 뜻합니다. 이 앱은 INTERNET 권한이 없어 기술적으로 아무것도 전송할 수 없습니다.
- 사용자가 연 .md·.html 문서는 기기 안에서만 읽고 렌더링하며, 어디에도 업로드하지 않습니다(기기 내 처리 = 수집 아님).
- 테마·글자 크기·최근 문서 목록은 기기 안에만 저장되고 외부로 나가지 않습니다.
- 광고 SDK, 분석(Firebase/Crashlytics 등), 로그인 SDK가 없습니다.

설명란이 있다면(선택):
```
This app has no internet permission and no third-party SDKs. Documents (.md/.html) you open are processed only on your device and are never transmitted. Settings (theme, font size, recent documents) are stored locally on the device only.
```

---

## (b) Google Play — 콘텐츠 등급(IARC 설문)

- 이메일: lchcdev001@gmail.com
- 카테고리: **기타 앱 유형(All other app types) / 유틸리티·생산성** — "게임"·"소셜"·"엔터테인먼트" 아님

| 질문 | 답 |
|---|---|
| 폭력, 공포, 성적 콘텐츠, 비속어, 약물·알코올·담배, 도박, 범죄 묘사 | 모두 **아니요** |
| 사용자 간 상호작용·콘텐츠 교환(채팅, 게시, 공유)이 가능한가? | **아니요** |
| 사용자 위치를 다른 사용자와 공유하나? | **아니요** |
| 디지털 상품 구매가 가능한가? | **아니요** |
| 제한 없는 인터넷/웹 접근을 제공하나? | **아니요** (INTERNET 권한 없음, 외부 링크·리소스 차단) |
| 앱이 사용자가 만든 콘텐츠를 다른 사용자에게 보여 주나? | **아니요** |

참고 메모(설문에 자유 서술란이 있으면):
```
MD & HTML Viewer is an offline document viewer. It only displays Markdown and HTML files that the user chooses from their own device (scripts and external resources are blocked). The app ships no content of its own, has no user-to-user communication, no content sharing between users, no purchases, and no internet access.
```
※ HTML 파일을 열 수 있어도 문서 안 스크립트·외부 리소스 로드가 차단되므로 "제한 없는 인터넷 접근"에 해당하지 않습니다. "사용자 제공 문서를 표시한다"는 점은 다른 사용자와의 교환이 아니라 **본인 기기 파일 열람**이므로 UGC/상호작용에 해당하지 않습니다.

예상 결과: 전체이용가 / IARC 3+ / PEGI 3 / ESRB Everyone

---

## (c) Google Play — 타겟층 및 콘텐츠(Target audience)

**권장: 13~15세, 16~17세, 18세 이상 선택 (13세 미만은 선택하지 않음)**

| 질문 | 답 |
|---|---|
| 타겟 연령층 | 13–15, 16–17, 18+ |
| 아동에게 의도치 않게 어필할 수 있나요? | **아니요** (캐릭터·게임 요소 없는 문서 뷰어) |

이유:
- 13세 미만을 하나라도 고르면 **가족 정책(Families Policy)** 대상이 되어 추가 심사·광고/SDK 제한·교사 승인 등 요구가 붙습니다. 실사용자(개발자·학생·직장인)와도 맞지 않습니다.
- 데이터 수집이 전혀 없으므로 10대 포함 시 추가 부담이 없고, 대학생·고등학생 사용자도 막지 않습니다.
- 더 보수적으로 가려면 **18세 이상만** 선택해도 됩니다(검토 질문이 가장 적음). → 사용자 결정 사항.

---

## (d) Google Play — 앱 액세스 권한 / 광고 / 기타 선언

| 항목 | 답 |
|---|---|
| 앱 액세스 권한(App access) | **모든 기능을 특별한 액세스 권한 없이 사용 가능** (All functionality is available without special access) — 로그인 없음 |
| 광고(Ads) | **아니요, 광고가 없습니다** |
| 정부 앱 | 아니요 |
| 금융 기능 | 이 앱은 금융 기능을 제공하지 않음 |
| 건강 앱 | 아니요 / 건강 기능 없음 |
| 뉴스 앱 | 아니요 |
| 데이터 보안 | (a) 참조 |
| 개인정보처리방침 | https://bokuyong.github.io/md-viewer/privacy.html |

---

## (e) App Store — 앱 개인정보 보호(App Privacy, "영양 성분표")

| 질문 | 답 |
|---|---|
| 개발자 또는 제3자 파트너가 이 앱에서 데이터를 수집합니까? (Do you or your third-party partners collect data from this app?) | **아니요, 이 앱에서 데이터를 수집하지 않습니다 (No, we do not collect data from this app)** |

→ 스토어 표시: **"데이터가 수집되지 않음(Data Not Collected)"**
- 근거: 앱은 모든 네트워크 요청을 차단하고, 서드파티 SDK가 없으며, 데이터는 기기에서만 처리됩니다(Apple 정의상 기기 밖으로 전송되지 않는 데이터는 "수집"이 아님).
- 개인정보처리방침 URL: https://bokuyong.github.io/md-viewer/privacy.html
- 개인정보 보호 매니페스트(PrivacyInfo.xcprivacy): `UserDefaults` 사용 시 Required Reason API 선언(`CA92.1` — 앱 자체 설정 읽기/쓰기)이 필요합니다. `ios/MDViewer/Resources/PrivacyInfo.xcprivacy` 존재 확인됨.

---

## (f) 수출 규정 준수(Export Compliance) — App Store

| 질문 | 답 |
|---|---|
| 앱이 암호화를 사용합니까? / 비면제 암호화 사용 여부 | **아니요 — 비면제(non-exempt) 암호화 없음** |
| Info.plist | `ITSAppUsesNonExemptEncryption = NO` (이미 `false`로 선언됨 → 업로드 시 수출 질문이 자동으로 생략됨) |

근거: 앱은 네트워크 통신을 하지 않고 자체 암호화 알고리즘도 없습니다. OS가 제공하는 표준 기능 외 암호화 사용 없음 → 수출 서류(ERN/CCATS) 불필요. 한국·프랑스 배포 관련 추가 서류 없음.

Google Play는 별도 수출 설문 없음.

---

## (g) App Review 메모 (App Store Connect > 앱 심사 정보 > 메모)

- 로그인 필요: **아니요** (데모 계정 칸 비워 두기 / "Sign-in required" 체크 해제)
- 연락처: 이름·전화·lchcdev001@gmail.com

```
Thank you for reviewing MD & HTML Viewer.

- No account or sign-in is required. All features are available immediately.
- The app is a free, offline viewer for Markdown (.md) and HTML (.html/.htm) documents. It has no ads, no in-app purchases, and makes no network connections (all network loads are blocked).
- For safety, scripts and external resources inside documents are never loaded or executed. Document-style HTML displays fully; JavaScript-driven web apps are intentionally not run.

How to test:
1. Save the sample files to the Files app (open each link, tap "Download raw file", then save to Files):
   Markdown: https://github.com/bokuyong/md-viewer/blob/main/core/samples/01_표.md
   HTML:     https://github.com/bokuyong/md-viewer/blob/main/core/samples/05_html문서.html
   Any .md or .html file also works.
2. Open the app. The document browser shows On My iPhone, iCloud Drive and Downloads. Tap the .md or .html file to open it.
   Alternatively, in the Files app, long-press the file > Share > MD & HTML Viewer.
3. In the document view you can try: table of contents, in-document search, dark mode, font size, and the expand (⤢) button on a table to view it full screen.

The app does not collect any data. Settings are stored only on the device.
```

※ 샘플 링크는 GitHub에 `core/samples/01_표.md`, `core/samples/05_html문서.html`이 푸시된 뒤에 동작합니다(파일명에 한글 포함 — 심사 전에 링크가 열리는지 브라우저로 확인. 필요하면 영문 이름 샘플 `samples/sample.md`, `samples/sample.html`을 추가하는 것을 권장).

---

## (h) Google Play — MANAGE_EXTERNAL_STORAGE(모든 파일 액세스) 관련

- **Play에 올리는 빌드는 `play` 플레이버(AAB: `./gradlew bundlePlayRelease`)이며, `MANAGE_EXTERNAL_STORAGE`를 요청하지 않습니다.** 따라서 Play Console의 "모든 파일 액세스 권한" 선언 양식을 제출할 필요가 없습니다.
- 이 권한은 `full` 플레이버(폰 전체 .md 자동 검색)에만 있으며, `full`은 **Play 밖(갤럭시 스토어·GitHub APK)으로만 배포**합니다.
- 업로드 전 확인: `aapt dump permissions` 또는 Play Console > 앱 번들 탐색기 > 권한 목록에 `MANAGE_EXTERNAL_STORAGE`·`INTERNET`이 **없는지** 확인.
- Play 빌드의 파일 접근은 시스템 파일 선택기(SAF)와 "다른 앱으로 열기" 인텐트만 사용 → 별도 권한 선언 불필요.
