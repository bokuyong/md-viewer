# MD 뷰어 — iOS

SwiftUI + UIKit, iOS 17+, 번들 ID `com.harrycode.mdviewer`, 표시 이름 "MD 뷰어"(영어 "MD Viewer").

## 구조
- `MdviewCore/` 로컬 Swift 패키지. `Sources/CMdview`의 심볼릭 링크로 `../core`(cmark-gfm src/extensions, mdview.c/h)를 복사 없이 컴파일. `generated/`에 CMake가 만들던 config.h·cmark-gfm_export.h·cmark-gfm_version.h 정적 버전.
  `MdviewCore` 타깃: `Mdview.renderHTML(Data)`, `PageAssembler`(템플릿 조립·nonce). `swift test`로 맥에서 검증.
- `MDViewer/App` 앱/씬 델리게이트, 문서 브라우저(첫 화면).
- `MDViewer/Viewer` WKWebView 뷰어, 공용 환경(예열 WebView·네트워크 차단 규칙·조립기), 검색 막대, 목차 시트, 인코딩 정리.
- `MDViewer/Library` 최근 문서·즐겨찾는 폴더(보안 범위 북마크), 설정.
- `MDViewer/Resources` Info.plist(문서 유형·UTI·문서 브라우저), ko/en 문자열.
- 웹 자원은 `../core/web/*`를 Xcode 프로젝트에서 직접 참조(복사 안 함).
- `MDViewer.xcodeproj`는 `tools/gen_xcodeproj.py`가 생성한다. Swift 파일을 추가하면 다시 실행.

## 빌드
    sh tools/build_sim.sh Debug            # 시뮬레이터 빌드 (iPhone 17 Pro Max)
    cd MdviewCore && swift test -c release # 코어 단위 테스트 + 샘플 변환 시간
Debug 빌드에서 `-openPath samples/01_표.md`(Documents 기준) 실행 인자로 바로 열 수 있고, 열기→ready 시간이 `Library/Caches/mdview-timings.log`에 남는다.

## 출시 빌드 (팀 ID는 저장소에 넣지 않는다)
    xcodebuild archive -project MDViewer.xcodeproj -scheme MDViewer -configuration Release \
      -destination 'generic/platform=iOS' -archivePath build/MDViewer.xcarchive \
      DEVELOPMENT_TEAM=$TEAM_ID CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates
    xcodebuild -exportArchive -archivePath build/MDViewer.xcarchive -exportPath build/export \
      -exportOptionsPlist build/ExportOptions.plist -allowProvisioningUpdates   # method app-store-connect, destination export
아이콘: `MDViewer/Resources/Assets.xcassets/AppIcon.appiconset` (store/icon/full.png에서 알파 제거). 개인정보 매니페스트: `MDViewer/Resources/PrivacyInfo.xcprivacy`.
