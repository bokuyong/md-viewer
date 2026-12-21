// 내장 WebView2 로더. 원리는 webview/webview의 loader.hh(MIT)와 같다.
// Copyright (c) 2017 Serge Zaitsev, (c) 2022 Steffen André Langnes — MIT License (third_party/LICENSE_webview_loader.txt)
#include "wv2loader.h"

namespace {

// 우리가 쓰는 API의 최소 런타임 빌드 번호(1.0.1150 이상). 그보다 새 기능은 QueryInterface로 선택 사용.
constexpr unsigned kMinBuild = 1150;
constexpr wchar_t kClientState[] =
    L"SOFTWARE\\Microsoft\\EdgeUpdate\\ClientState\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}";

typedef HRESULT(STDMETHODCALLTYPE *CreateInternal_t)(
    bool checkRunningInstance, int runtimeType /*0=installed,1=embedded*/, PCWSTR userDataDir,
    IUnknown *envOptions, ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *handler);

const wchar_t *ArchDir() {
#if defined(__x86_64__) || defined(_M_X64)
  return L"x64";
#elif defined(__aarch64__) || defined(_M_ARM64)
  return L"arm64";
#elif defined(__i386__) || defined(_M_IX86)
  return L"x86";
#else
#error unsupported arch
#endif
}

std::wstring LastComponent(const std::wstring &p) {
  size_t s = p.find_last_of(L"\\/");
  return s == std::wstring::npos ? p : p.substr(s + 1);
}

// "120.0.2210.91" → 세 번째 숫자(2210)
unsigned BuildOf(const std::wstring &ver) {
  unsigned parts[4] = {0, 0, 0, 0};
  int i = 0;
  for (wchar_t c : ver) {
    if (c == L'.') { if (++i >= 4) break; }
    else if (c >= L'0' && c <= L'9') parts[i] = parts[i] * 10 + (c - L'0');
    else return 0;
  }
  return parts[2];
}

bool FileExists(const std::wstring &p) {
  DWORD a = GetFileAttributesW(p.c_str());
  return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}

std::wstring ClientDll(std::wstring dir) {
  if (!dir.empty() && dir.back() != L'\\' && dir.back() != L'/') dir += L'\\';
  return dir + L"EBWebView\\" + ArchDir() + L"\\EmbeddedBrowserWebView.dll";
}

bool QueryInstalled(HKEY root, std::wstring *dll, std::wstring *ver) {
  HKEY k;
  if (RegOpenKeyExW(root, kClientState, 0, KEY_READ | KEY_WOW64_32KEY, &k) != ERROR_SUCCESS) return false;
  wchar_t buf[MAX_PATH * 2];
  DWORD type = 0, cb = sizeof(buf) - sizeof(wchar_t);
  LSTATUS st = RegQueryValueExW(k, L"EBWebView", nullptr, &type, (BYTE *)buf, &cb);
  RegCloseKey(k);
  if (st != ERROR_SUCCESS || (type != REG_SZ && type != REG_EXPAND_SZ)) return false;
  buf[cb / sizeof(wchar_t)] = 0;
  std::wstring dir = buf;
  while (!dir.empty() && (dir.back() == L'\\' || dir.back() == 0)) dir.pop_back();
  std::wstring v = LastComponent(dir);
  if (BuildOf(v) < kMinBuild) return false;
  std::wstring d = ClientDll(dir);
  if (!FileExists(d)) return false;
  *dll = d;
  *ver = v;
  return true;
}

}  // namespace

static bool FindRuntime(const std::wstring &exeDir, std::wstring *dll, std::wstring *ver, int *runtimeType) {
  // 1) exe 옆 Fixed Version 런타임 (선택) 2) 시스템(HKLM) 3) 사용자(HKCU) Evergreen 런타임
  std::wstring fixed = exeDir + L"\\WebView2Runtime";
  if (FileExists(ClientDll(fixed))) {
    *dll = ClientDll(fixed);
    *ver = L"fixed (" + fixed + L")";
    *runtimeType = 1;
    return true;
  }
  *runtimeType = 0;
  return QueryInstalled(HKEY_LOCAL_MACHINE, dll, ver) || QueryInstalled(HKEY_CURRENT_USER, dll, ver);
}

bool Wv2FindRuntime(const std::wstring &exeDir, std::wstring *dllPath, std::wstring *version) {
  std::wstring d, v;
  int t;
  if (!FindRuntime(exeDir, &d, &v, &t)) return false;
  if (dllPath) *dllPath = d;
  if (version) *version = v;
  return true;
}

HRESULT Wv2CreateEnvironment(const std::wstring &exeDir, PCWSTR userDataDir,
                             ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *handler,
                             std::wstring *runtimeVersion) {
  std::wstring dll, ver;
  int runtimeType = 0;
  if (!FindRuntime(exeDir, &dll, &ver, &runtimeType)) return HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND);
  if (runtimeVersion) *runtimeVersion = ver;

  // 런타임 DLL은 프로세스가 끝날 때까지 내려놓지 않는다(환경 객체가 이 DLL 코드를 쓴다).
  HMODULE m = LoadLibraryExW(dll.c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
  if (!m) return HRESULT_FROM_WIN32(GetLastError());
  auto fn = (CreateInternal_t)(void *)GetProcAddress(m, "CreateWebViewEnvironmentWithOptionsInternal");
  if (!fn) return HRESULT_FROM_WIN32(ERROR_PROC_NOT_FOUND);
  return fn(true, runtimeType, userDataDir, nullptr, handler);
}
