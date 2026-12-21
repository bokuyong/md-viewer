정적 검토에서 확인한 결함을 심각도순으로 정리했습니다. 파일은 수정하지 않았고, 기기에서 실행 검증은 하지 않았습니다.

1. **[높음 · 보안] Android 상대 이미지 요청으로 문서 폴더 밖 파일 접근**
   
   위치: `android/app/src/main/java/com/harrycode/mdviewer/Docs.kt:129`, `MdWebView.kt:103`
   
   `FolderRef.Dir`에서는 `canonicalFile`로 경로를 정규화한 뒤, 문서 폴더 안인지 검사하지 않고 파일을 엽니다. `mdview://doc/%252e%252e%252fprivate%252fphoto.png`처럼 인코딩된 경로는 `url.path`와 `Uri.decode()`를 거치며 `../private/photo.png`로 바뀝니다. full flavor에 저장소 권한이 있으면 문서 밖의 사진을 문서에 표시할 수 있습니다. 네트워크 유출까지 확인된 것은 아닙니다.
   
   **수정:** 디코딩은 한 번만 수행하고, 최종 canonical 경로가 명시적으로 허용한 루트 하위인지 검사하세요. `resolveDoc()`의 141행에도 같은 경계 검사가 필요합니다.

2. **[중간 · 복구] Android 렌더러 종료 후 새 WebView가 화면에 붙지 않음**
   
   위치: `android/app/src/main/java/com/harrycode/mdviewer/ViewerController.kt:186`, `ui/ViewerScreen.kt:125`
   
   렌더러가 종료되면 기존 WebView를 제거·파괴하고 새 인스턴스를 생성하지만, Compose의 `AndroidView`는 기존 `factory` 결과를 유지합니다. 재구성만으로 `factory`가 다시 호출되지 않아, 새 문서는 화면에 연결되지 않은 WebView에서 로드되고 사용자는 빈 화면을 보게 됩니다.
   
   **수정:** WebView 인스턴스 또는 세대 번호를 Compose 상태로 노출하고 `key`로 `AndroidView`를 재생성하거나, 유지되는 컨테이너 안의 WebView를 명시적으로 교체하세요.

3. **[중간 · 생명주기] Android 프로세스 복원 시 열었던 문서와 탐색 이력 소실**
   
   위치: `android/app/src/main/java/com/harrycode/mdviewer/MainActivity.kt:89`
   
   `savedInstanceState != null`이면 전달받은 Intent도 처리하지 않고 홈 화면을 만듭니다. 스택과 현재 문서를 저장·복원하는 코드도 없습니다. 문서를 보다가 백그라운드에서 프로세스가 종료된 후 돌아오면 문서 대신 홈이 표시됩니다. 공유 텍스트는 최근 문서에도 남지 않아 복구할 수 없습니다.
   
   **수정:** 현재 문서와 탐색 스택을 saved state에 저장·복원하세요. 큰 공유 텍스트는 Bundle 대신 임시 파일로 보관하고 참조만 저장하세요.

4. **[중간 · 정확성] iOS의 인코딩 표본 검사로 정상 CP949 문서가 깨짐**
   
   위치: `ios/MDViewer/Viewer/TextDecoding.swift:19`
   
   앞 256KB가 ASCII이고 이후에 CP949 한글이 있는 문서는 UTF-8로 판정됩니다. 이후 cmark가 한글 바이트를 대체 문자로 바꾸므로 원문이 손상되어 표시됩니다. 긴 코드·로그 뒤에 한글 설명이 있는 파일로 발생합니다.
   
   **수정:** UTF-8 유효성을 전체 바이트에 대해 검사하세요. 전체 문자열을 만들지 않는 스트리밍 바이트 검사를 사용하면 추가 복사 없이 처리할 수 있습니다.

5. **[중간 · 정확성] 공통 검색에서 대소문자 변환으로 인덱스가 달라져 예외 발생**
   
   위치: `core/web/viewer.js:103`
   
   소문자로 바꾼 문자열에서 찾은 위치를 원문 `splitText()`에 그대로 사용합니다. 예를 들어 본문 `İa`에서 `a`를 검색하면 소문자 문자열은 `i\u0307a`가 되어 위치가 2로 계산됩니다. 원문 길이는 2이므로 뒤의 `splitText(1)`이 `IndexSizeError`를 일으키고 검색이 실패합니다.
   
   **수정:** 검색 결과를 원문 UTF-16 위치로 매핑하거나, 원문 위치를 반환하는 검색 방식으로 변경하세요.

6. **[중간 · 성능] iOS에서 취소된 문서 작업이 다음 문서 열기를 막음**
   
   위치: `ios/MDViewer/Viewer/ViewerViewController.swift:123`, `ViewerEnvironment.swift:10`
   
   문서 작업은 하나의 직렬 큐에서 실행됩니다. `loadToken`은 읽기·파싱·페이지 조립을 모두 끝낸 후에만 검사합니다. 큰 문서 A를 열다가 작은 문서 B로 바꾸거나 뷰어를 닫아도 A 작업은 계속되고, B는 A가 끝날 때까지 기다립니다.
   
   **수정:** 취소 가능한 작업으로 관리하고 읽기 전, 파싱 전, 조립 전에 유효성을 검사하세요. 진행 중인 이전 파싱 때문에 최신 문서가 무조건 대기하지 않도록 실행 정책도 조정하세요.

7. **[낮음 · 뒤로가기] Android 상단 뒤로가기 버튼이 모달을 닫지 않고 문서를 나감**
   
   위치: `android/app/src/main/java/com/harrycode/mdviewer/ui/ViewerScreen.kt:103`
   
   시스템 뒤로가기는 `vc.back()`을 호출하지만 상단 버튼은 바로 `act.pop()`을 호출합니다. 표나 이미지를 확대하고 상단 뒤로가기를 누르면 확대 화면을 닫는 대신 문서 화면에서 나갑니다. README의 뒤로가기 계약과 다릅니다.
   
   **수정:** 상단 버튼도 `vc.back { act.pop() }`을 사용하도록 통일하세요.

스토어 검토에서는 **현재 play flavor에 `MANAGE_EXTERNAL_STORAGE`가 없으므로 해당 권한에 대한 결함으로 판정하지 않았습니다.** `android/app/src/full/AndroidManifest.xml:6`의 full 빌드를 Play에 제출한다면 별도 권한 심사와 SAF로 핵심 기능을 제공할 수 없는 이유가 필요합니다. 현재처럼 배포 대상을 분리하는 방향이 맞습니다. [Google Play 공식 정책](https://support.google.com/googleplay/android-developer/answer/10467955?hl=en)

이번 검토에서는 nonce 치환 누출, 실제 문서 스크립트 실행, 네트워크 유출, 현재 호출 경로에서의 JNI 길이 불일치, 확정적인 iOS 심사 위반은 입증하지 못했으므로 발견 사항에 포함하지 않았습니다.