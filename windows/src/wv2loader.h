// WebView2Loader.dll 없이 WebView2 환경을 만드는 내장 로더.
// webview/webview(MIT, third_party/LICENSE_webview_loader.txt)의 built-in loader와 같은 방식:
//   레지스트리에서 Evergreen 런타임 폴더를 찾고 EmbeddedBrowserWebView.dll의
//   CreateWebViewEnvironmentWithOptionsInternal을 직접 호출한다.
#pragma once
#include <windows.h>
#include <string>
#include "WebView2.h"

// exe 옆에 "WebView2Runtime" 폴더(Fixed Version 런타임)가 있으면 그것을 우선 쓴다(완전 포터블 배포용).
// 반환: S_OK면 handler가 나중에 호출된다. 런타임을 못 찾으면 HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND).
HRESULT Wv2CreateEnvironment(const std::wstring &exeDir, PCWSTR userDataDir,
                             ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *handler,
                             std::wstring *runtimeVersion);

// 런타임 위치·버전만 확인(진단용, --selftest).
bool Wv2FindRuntime(const std::wstring &exeDir, std::wstring *dllPath, std::wstring *version);
