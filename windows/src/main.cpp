// MD 뷰어 — Windows 포터블 단일 exe.
// Win32 + WebView2(내장 로더) + core(cmark-gfm, mdview, template/viewer.css/viewer.js 리소스 내장).
// core/README.md의 연동 규칙을 따른다.
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <commctrl.h>
#include <commdlg.h>
#include <dwmapi.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>

#include <cwctype>
#include <functional>
#include <string>
#include <utility>
#include <vector>

#include "WebView2.h"
#include "cmark-gfm_version.h"
#include "mdview.h"
#include "page.h"
#include "resource.h"
#include "wv2loader.h"

#define APP_VERSION L"1.0.0"
static const wchar_t kHost[] = L"https://mdview.localhost/";
// 페이지 URL은 문서 폴더의 절대 경로를 그대로 비춘다: C:\docs\a.md → https://mdview.localhost/C/docs/__mdview__.html
// 그래서 문서 속 상대 경로(img/a.png, ../b.png)를 브라우저가 알아서 풀고, 우리는 URL → 경로로 되돌리기만 한다.
static const wchar_t kPageName[] = L"/__mdview__.html";

// ───────────────────────── 공용 유틸 ─────────────────────────

template <class T>
class Com {
 public:
  Com() = default;
  Com(const Com &o) : p_(o.p_) { if (p_) p_->AddRef(); }
  ~Com() { if (p_) p_->Release(); }
  Com &operator=(const Com &o) { if (o.p_) o.p_->AddRef(); if (p_) p_->Release(); p_ = o.p_; return *this; }
  T *operator->() const { return p_; }
  T *get() const { return p_; }
  explicit operator bool() const { return p_ != nullptr; }
  T **put() { reset(); return &p_; }
  void reset() { if (p_) p_->Release(); p_ = nullptr; }
  void attach(T *p) { reset(); p_ = p; }
  template <class U>
  Com<U> as(REFIID iid) const {
    Com<U> r;
    if (p_) p_->QueryInterface(iid, (void **)r.put());
    return r;
  }

 private:
  T *p_ = nullptr;
};

static std::wstring W(const std::string &s) {
  if (s.empty()) return {};
  int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
  std::wstring r(n, 0);
  MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), &r[0], n);
  return r;
}
static std::string U8(const std::wstring &s) {
  if (s.empty()) return {};
  int n = WideCharToMultiByte(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0, nullptr, nullptr);
  std::string r(n, 0);
  WideCharToMultiByte(CP_UTF8, 0, s.data(), (int)s.size(), &r[0], n, nullptr, nullptr);
  return r;
}
struct CoStr {  // CoTaskMem 문자열 자동 해제
  LPWSTR p = nullptr;
  ~CoStr() { CoTaskMemFree(p); }
  std::wstring str() const { return p ? p : L""; }
};

// JS 문자열 리터럴(따옴표 포함)
static std::wstring JsQuote(const std::wstring &s) {
  std::wstring r = L"\"";
  for (wchar_t c : s) {
    switch (c) {
      case L'"': r += L"\\\""; break;
      case L'\\': r += L"\\\\"; break;
      case L'\n': r += L"\\n"; break;
      case L'\r': r += L"\\r"; break;
      case 0x2028: r += L"\\u2028"; break;
      case 0x2029: r += L"\\u2029"; break;
      default:
        if (c < 0x20) { wchar_t b[8]; wsprintfW(b, L"\\u%04x", c); r += b; }
        else r += c;
    }
  }
  return r + L"\"";
}

// ── 아주 작은 JSON 파서 (ExecuteScript 결과·브리지 메시지용) ──
struct JVal {
  enum T { Null, Bool, Num, Str, Arr, Obj } t = Null;
  bool b = false;
  double n = 0;
  std::string s;
  std::vector<JVal> a;
  std::vector<std::pair<std::string, JVal>> o;
  const JVal *get(const char *k) const {
    for (auto &kv : o) if (kv.first == k) return &kv.second;
    return nullptr;
  }
};
class JParser {
 public:
  explicit JParser(const std::string &s) : p_(s.c_str()), e_(s.c_str() + s.size()) {}
  bool parse(JVal &v) { ws(); if (!val(v, 0)) return false; ws(); return p_ == e_; }

 private:
  const char *p_, *e_;
  void ws() { while (p_ < e_ && (*p_ == ' ' || *p_ == '\t' || *p_ == '\n' || *p_ == '\r')) p_++; }
  static void putU8(std::string &o, unsigned cp) {
    if (cp < 0x80) o += (char)cp;
    else if (cp < 0x800) { o += (char)(0xC0 | (cp >> 6)); o += (char)(0x80 | (cp & 63)); }
    else if (cp < 0x10000) { o += (char)(0xE0 | (cp >> 12)); o += (char)(0x80 | ((cp >> 6) & 63)); o += (char)(0x80 | (cp & 63)); }
    else { o += (char)(0xF0 | (cp >> 18)); o += (char)(0x80 | ((cp >> 12) & 63)); o += (char)(0x80 | ((cp >> 6) & 63)); o += (char)(0x80 | (cp & 63)); }
  }
  bool hex4(unsigned &v) {
    if (e_ - p_ < 4) return false;
    v = 0;
    for (int i = 0; i < 4; i++) {
      char c = *p_++;
      v <<= 4;
      if (c >= '0' && c <= '9') v |= c - '0';
      else if (c >= 'a' && c <= 'f') v |= c - 'a' + 10;
      else if (c >= 'A' && c <= 'F') v |= c - 'A' + 10;
      else return false;
    }
    return true;
  }
  bool str(std::string &o) {
    if (p_ >= e_ || *p_ != '"') return false;
    p_++;
    while (p_ < e_ && *p_ != '"') {
      if (*p_ == '\\') {
        if (++p_ >= e_) return false;
        char c = *p_++;
        switch (c) {
          case 'n': o += '\n'; break;
          case 't': o += '\t'; break;
          case 'r': o += '\r'; break;
          case 'b': o += '\b'; break;
          case 'f': o += '\f'; break;
          case 'u': {
            unsigned cp;
            if (!hex4(cp)) return false;
            if (cp >= 0xD800 && cp < 0xDC00 && e_ - p_ >= 6 && p_[0] == '\\' && p_[1] == 'u') {
              p_ += 2;
              unsigned lo;
              if (!hex4(lo)) return false;
              cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
            }
            putU8(o, cp);
            break;
          }
          default: o += c;
        }
      } else {
        o += *p_++;
      }
    }
    if (p_ >= e_) return false;
    p_++;
    return true;
  }
  bool val(JVal &v, int depth) {
    if (depth > 32 || p_ >= e_) return false;
    char c = *p_;
    if (c == '"') { v.t = JVal::Str; return str(v.s); }
    if (c == '{') {
      v.t = JVal::Obj; p_++; ws();
      if (p_ < e_ && *p_ == '}') { p_++; return true; }
      for (;;) {
        std::string k; ws();
        if (!str(k)) return false;
        ws(); if (p_ >= e_ || *p_ != ':') return false; p_++; ws();
        JVal x; if (!val(x, depth + 1)) return false;
        v.o.emplace_back(std::move(k), std::move(x));
        ws(); if (p_ < e_ && *p_ == ',') { p_++; continue; }
        if (p_ < e_ && *p_ == '}') { p_++; return true; }
        return false;
      }
    }
    if (c == '[') {
      v.t = JVal::Arr; p_++; ws();
      if (p_ < e_ && *p_ == ']') { p_++; return true; }
      for (;;) {
        ws(); JVal x; if (!val(x, depth + 1)) return false;
        v.a.push_back(std::move(x));
        ws(); if (p_ < e_ && *p_ == ',') { p_++; continue; }
        if (p_ < e_ && *p_ == ']') { p_++; return true; }
        return false;
      }
    }
    if (e_ - p_ >= 4 && !strncmp(p_, "true", 4)) { v.t = JVal::Bool; v.b = true; p_ += 4; return true; }
    if (e_ - p_ >= 5 && !strncmp(p_, "false", 5)) { v.t = JVal::Bool; p_ += 5; return true; }
    if (e_ - p_ >= 4 && !strncmp(p_, "null", 4)) { v.t = JVal::Null; p_ += 4; return true; }
    char *end = nullptr;
    std::string tmp(p_, (size_t)std::min<ptrdiff_t>(e_ - p_, 64));
    v.n = strtod(tmp.c_str(), &end);
    if (end == tmp.c_str()) return false;
    v.t = JVal::Num; p_ += end - tmp.c_str();
    return true;
  }
};

// ── COM 콜백 핸들러를 람다로 만드는 템플릿 ──
template <class I> const IID &IidOf();
#define IID_OF(I) template <> const IID &IidOf<I>() { return IID_##I; }
IID_OF(ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler)
IID_OF(ICoreWebView2CreateCoreWebView2ControllerCompletedHandler)
IID_OF(ICoreWebView2WebMessageReceivedEventHandler)
IID_OF(ICoreWebView2WebResourceRequestedEventHandler)
IID_OF(ICoreWebView2NavigationStartingEventHandler)
IID_OF(ICoreWebView2NewWindowRequestedEventHandler)
IID_OF(ICoreWebView2PermissionRequestedEventHandler)
IID_OF(ICoreWebView2ProcessFailedEventHandler)
IID_OF(ICoreWebView2DownloadStartingEventHandler)
IID_OF(ICoreWebView2AcceleratorKeyPressedEventHandler)
IID_OF(ICoreWebView2ExecuteScriptCompletedHandler)
IID_OF(ICoreWebView2AddScriptToExecuteOnDocumentCreatedCompletedHandler)

template <class I, class F, class... A>
class Handler final : public I {
 public:
  explicit Handler(F f) : f_(std::move(f)) {}
  ULONG STDMETHODCALLTYPE AddRef() override { return (ULONG)InterlockedIncrement(&rc_); }
  ULONG STDMETHODCALLTYPE Release() override {
    LONG r = InterlockedDecrement(&rc_);
    if (r == 0) delete this;
    return (ULONG)r;
  }
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **pp) override {
    if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IidOf<I>())) {
      *pp = static_cast<I *>(this);
      AddRef();
      return S_OK;
    }
    *pp = nullptr;
    return E_NOINTERFACE;
  }
  HRESULT STDMETHODCALLTYPE Invoke(A... a) override { return f_(a...); }

 private:
  LONG rc_ = 1;
  F f_;
};
template <class I, class F, class R, class C, class... A>
I *MakeImpl(R (STDMETHODCALLTYPE C::*)(A...), F &&f) {
  return new Handler<I, typename std::decay<F>::type, A...>(std::forward<F>(f));
}
// 참조 카운트 1로 생성된다. add_xxx/비동기 호출에 넘긴 뒤 Release한다.
template <class I, class F>
I *Make(F &&f) { return MakeImpl<I>(&I::Invoke, std::forward<F>(f)); }

// ───────────────────────── 문자열(한/영) ─────────────────────────
static bool g_ko = true;
static const wchar_t *T(const wchar_t *ko, const wchar_t *en) { return g_ko ? ko : en; }

// ───────────────────────── 전역 상태 ─────────────────────────
#define WM_APP_LOADED (WM_APP + 1)
#define TIMER_WATCH 1
#define TIMER_FIND 2

struct Settings {
  int theme = 0;  // 0=시스템, 1=라이트, 2=다크
  int fontPx = 16;
  RECT rc = {CW_USEDEFAULT, CW_USEDEFAULT, 0, 0};
  bool maximized = false;
  std::vector<std::wstring> recent;
};

static HINSTANCE g_inst;
static HWND g_hwnd;
static HMENU g_menu, g_recentMenu, g_themeMenu;
static HACCEL g_accel;
static std::vector<ACCEL> g_accels;
static std::wstring g_exeDir, g_dataDir, g_iniPath;
static Settings g_set;
static std::string g_tpl, g_css, g_js;  // 시작 시 한 번 준비(템플릿은 CSP 패치본)

static Com<ICoreWebView2Environment> g_env;
static Com<ICoreWebView2Controller> g_ctrl;
static Com<ICoreWebView2> g_wv;
static bool g_wvReady = false;  // 브리지 스크립트 주입까지 끝남
static bool g_wvFailed = false;

static std::wstring g_docPath, g_docDir;  // 현재 문서(빈 값이면 시작 화면)
static FILETIME g_docTime;
static ULONGLONG g_docSize;
static std::string g_page;                // 현재 WebView에 줄 페이지
static bool g_pageIsWelcome = false;
static unsigned g_gen = 0;                // 최신 로드 요청 번호
static std::wstring g_pageUrl;            // WebView에 띄운 페이지 URL
static unsigned g_loadsInFlight = 0;
static double g_restoreRatio = -1;
static std::vector<std::wstring> g_history;
static bool g_modalOpen = false;

static HWND g_findEdit, g_findCount, g_findPrev, g_findNext, g_findClose;
static bool g_findVisible = false;
static HFONT g_uiFont;
static int g_findTotal = 0;
static std::vector<std::wstring> g_tocIds;

// ───────────────────────── 설정 (INI) ─────────────────────────
static bool DirWritable(const std::wstring &dir) {
  CreateDirectoryW(dir.c_str(), nullptr);
  std::wstring probe = dir + L"\\.write_test";
  HANDLE h = CreateFileW(probe.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                         FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, nullptr);
  if (h == INVALID_HANDLE_VALUE) return false;
  CloseHandle(h);
  return true;
}

// MSIX(스토어) 패키지로 실행 중이면 패키지 패밀리 이름을 돌려준다. 아니면 빈 문자열.
// GetCurrentPackageFamilyName은 Win8+ kernel32에 있지만, 혹시 몰라 동적으로 찾는다.
static std::wstring g_packageFamily;
static std::wstring DetectPackageFamily() {
  typedef LONG(WINAPI * Fn)(UINT32 *, PWSTR);
  auto fn = (Fn)(void *)GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "GetCurrentPackageFamilyName");
  if (!fn) return {};
  wchar_t name[256];
  UINT32 len = ARRAYSIZE(name);
  if (fn(&len, name) != ERROR_SUCCESS) return {};  // APPMODEL_ERROR_NO_PACKAGE = 포터블 실행
  return name;
}
static bool IsPackaged() { return !g_packageFamily.empty(); }

static void InitPaths() {
  wchar_t buf[MAX_PATH * 4];
  DWORD n = GetModuleFileNameW(nullptr, buf, ARRAYSIZE(buf));
  std::wstring exe(buf, n);
  g_exeDir = exe.substr(0, exe.find_last_of(L'\\'));
  g_packageFamily = DetectPackageFamily();
  if (IsPackaged()) {
    // 스토어(MSIX): 설치 폴더는 읽기 전용. ApplicationData.LocalFolder
    // (%LOCALAPPDATA%\Packages\<패밀리 이름>\LocalState)에 설정·WebView2 데이터를 둔다. 제거 시 같이 지워진다.
    PWSTR local = nullptr;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local))) {
      std::wstring pkg = std::wstring(local) + L"\\Packages\\" + g_packageFamily + L"\\LocalState";
      CoTaskMemFree(local);
      if (DirWritable(pkg)) g_dataDir = pkg;
    }
    if (g_dataDir.empty()) {
      wchar_t tmp[MAX_PATH + 1];
      DWORD tn = GetTempPathW(ARRAYSIZE(tmp), tmp);
      g_dataDir = std::wstring(tmp, tn) + L"MDViewer";
      CreateDirectoryW(g_dataDir.c_str(), nullptr);
    }
    g_iniPath = g_dataDir + L"\\settings.ini";
    return;
  }
  // exe 옆에 portable.ini가 있으면 데이터도 exe 옆(MDViewerData)에 둔다.
  std::wstring portableFlag = g_exeDir + L"\\portable.ini";
  if (GetFileAttributesW(portableFlag.c_str()) != INVALID_FILE_ATTRIBUTES &&
      DirWritable(g_exeDir + L"\\MDViewerData")) {
    g_dataDir = g_exeDir + L"\\MDViewerData";
  } else {
    PWSTR local = nullptr;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local))) {
      g_dataDir = std::wstring(local) + L"\\MDViewer";
      CoTaskMemFree(local);
    } else {
      g_dataDir = g_exeDir + L"\\MDViewerData";
    }
    CreateDirectoryW(g_dataDir.c_str(), nullptr);
  }
  g_iniPath = g_dataDir + L"\\settings.ini";
}

static int IniInt(const wchar_t *key, int def) {
  return (int)GetPrivateProfileIntW(L"main", key, def, g_iniPath.c_str());
}
static void IniPutInt(const wchar_t *key, int v) {
  wchar_t b[32];
  wsprintfW(b, L"%d", v);
  WritePrivateProfileStringW(L"main", key, b, g_iniPath.c_str());
}

static void LoadSettings() {
  g_set.theme = IniInt(L"theme", 0);
  if (g_set.theme < 0 || g_set.theme > 2) g_set.theme = 0;
  g_set.fontPx = IniInt(L"font", 16);
  if (g_set.fontPx < 10 || g_set.fontPx > 40) g_set.fontPx = 16;
  int w = IniInt(L"w", 0), h = IniInt(L"h", 0);
  if (w >= 300 && h >= 200) {
    RECT r = {IniInt(L"x", 0), IniInt(L"y", 0), 0, 0};
    r.right = r.left + w;
    r.bottom = r.top + h;
    if (MonitorFromRect(&r, MONITOR_DEFAULTTONULL)) g_set.rc = r;
  }
  g_set.maximized = IniInt(L"max", 0) != 0;
  for (int i = 0; i < 10; i++) {
    wchar_t key[8], val[MAX_PATH * 4];
    wsprintfW(key, L"f%d", i);
    GetPrivateProfileStringW(L"recent", key, L"", val, ARRAYSIZE(val), g_iniPath.c_str());
    if (val[0]) g_set.recent.push_back(val);
  }
}

static void EnsureUnicodeIni() {
  // WritePrivateProfileStringW는 파일이 UTF-16LE BOM으로 시작해야 한글 경로를 보존한다.
  if (GetFileAttributesW(g_iniPath.c_str()) != INVALID_FILE_ATTRIBUTES) return;
  HANDLE h = CreateFileW(g_iniPath.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, 0, nullptr);
  if (h == INVALID_HANDLE_VALUE) return;
  const unsigned char bom[] = {0xFF, 0xFE};
  DWORD wr;
  WriteFile(h, bom, 2, &wr, nullptr);
  CloseHandle(h);
}

static void SaveRecent() {
  EnsureUnicodeIni();
  WritePrivateProfileStringW(L"recent", nullptr, nullptr, g_iniPath.c_str());
  for (size_t i = 0; i < g_set.recent.size(); i++) {
    wchar_t key[8];
    wsprintfW(key, L"f%d", (int)i);
    WritePrivateProfileStringW(L"recent", key, g_set.recent[i].c_str(), g_iniPath.c_str());
  }
}

static void SaveSettings() {
  EnsureUnicodeIni();
  IniPutInt(L"theme", g_set.theme);
  IniPutInt(L"font", g_set.fontPx);
  if (g_hwnd) {
    WINDOWPLACEMENT wp = {sizeof(wp)};
    if (GetWindowPlacement(g_hwnd, &wp)) {
      RECT r = wp.rcNormalPosition;
      IniPutInt(L"x", r.left);
      IniPutInt(L"y", r.top);
      IniPutInt(L"w", r.right - r.left);
      IniPutInt(L"h", r.bottom - r.top);
      IniPutInt(L"max", wp.showCmd == SW_SHOWMAXIMIZED ? 1 : 0);
    }
  }
  SaveRecent();
}

// ───────────────────────── 리소스 (core/web 내장) ─────────────────────────
static std::string LoadRc(int id) {
  HRSRC r = FindResourceW(g_inst, MAKEINTRESOURCEW(id), MAKEINTRESOURCEW(10) /*RT_RCDATA*/);
  if (!r) return {};
  HGLOBAL g = LoadResource(g_inst, r);
  DWORD n = SizeofResource(g_inst, r);
  const char *p = (const char *)LockResource(g);
  return p ? std::string(p, n) : std::string();
}

static void LoadWebAssets() {
  std::string tpl = LoadRc(IDR_TEMPLATE);
  // Windows는 페이지를 https://mdview.localhost/ 에서 띄우므로 상대 경로 이미지를 위해 CSP img-src에 'self'를 더한다.
  size_t n = 0;
  char *patched = mv_patch_csp_img_src({tpl.data(), tpl.size()}, "'self' ", &n);
  g_tpl = patched ? std::string(patched, n) : tpl;
  free(patched);
  g_css = LoadRc(IDR_CSS);
  // Windows 글꼴 보강(core CSS의 글꼴 목록에 Windows 글꼴이 없음)
  g_css += "\nbody{font-family:-apple-system,BlinkMacSystemFont,\"Segoe UI\",\"Malgun Gothic\",\"맑은 고딕\",sans-serif}"
           "code{font-family:Consolas,\"D2Coding\",ui-monospace,monospace}\n";
  g_js = LoadRc(IDR_JS);
}

// ───────────────────────── 문서 로드 (백그라운드 스레드) ─────────────────────────
struct LoadJob {
  unsigned gen;
  std::wstring path;
  std::string attrs;
  bool keepScroll, pushHistory;
};
struct LoadResult {
  unsigned gen;
  std::wstring path;
  std::string page;
  DWORD err = 0;
  FILETIME mtime{};
  ULONGLONG size = 0;
  bool keepScroll = false, pushHistory = false;
};

static std::string MakeNonce() {
  unsigned char rnd[16];
  if (BCryptGenRandom(nullptr, rnd, sizeof rnd, BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {
    LARGE_INTEGER t;
    QueryPerformanceCounter(&t);
    for (int i = 0; i < 16; i++) rnd[i] = (unsigned char)(t.QuadPart >> ((i % 8) * 8)) ^ (unsigned char)(i * 131);
  }
  char hex[33];
  mv_nonce_hex(rnd, hex);
  return hex;
}

// isHtml: .html/.htm 문서는 mdview_render를 건너뛰고 텍스트를 그대로 {{CONTENT}}에 넣는다(보안은 CSP가 담당).
static std::string BuildPage(const std::string &md, const std::string &attrs, bool isHtml = false) {
  size_t hlen = 0;
  char *html = nullptr;
  if (isHtml) {
    html = (char *)malloc(md.size() + 1);
    if (html) { memcpy(html, md.data(), md.size()); html[md.size()] = 0; hlen = md.size(); }
  } else {
    html = mdview_render(md.data(), md.size(), &hlen);
  }
  if (!html) return {};
  std::string nonce = MakeNonce();
  size_t plen = 0;
  char *page = mv_build_page({g_tpl.data(), g_tpl.size()}, {g_css.data(), g_css.size()},
                             {g_js.data(), g_js.size()}, {html, hlen}, nonce.c_str(),
                             attrs.empty() ? nullptr : attrs.c_str(), &plen);
  mdview_free(html);
  if (!page) return {};
  std::string r(page, plen);
  free(page);
  return r;
}

// 파일 바이트 → UTF-8 (BOM 제거, UTF-16 변환, UTF-8이 아니면 시스템 코드페이지(한국어 Windows=CP949)로 간주)
static std::string ToUtf8(std::string raw) {
  if (raw.size() >= 3 && (unsigned char)raw[0] == 0xEF && (unsigned char)raw[1] == 0xBB && (unsigned char)raw[2] == 0xBF)
    return raw.substr(3);
  if (raw.size() >= 2 && (unsigned char)raw[0] == 0xFF && (unsigned char)raw[1] == 0xFE) {
    std::wstring w((const wchar_t *)(raw.data() + 2), (raw.size() - 2) / 2);
    return U8(w);
  }
  if (raw.size() >= 2 && (unsigned char)raw[0] == 0xFE && (unsigned char)raw[1] == 0xFF) {
    std::wstring w((raw.size() - 2) / 2, 0);
    for (size_t i = 0; i < w.size(); i++)
      w[i] = (wchar_t)(((unsigned char)raw[2 + 2 * i] << 8) | (unsigned char)raw[3 + 2 * i]);
    return U8(w);
  }
  if (raw.empty()) return raw;
  // 깨진 바이트가 정상 UTF-8 다중 바이트 시퀀스보다 많으면 레거시 인코딩(CP949 등)으로 본다.
  // 대부분 UTF-8인데 일부만 깨진 파일은 UTF-8로 두고 cmark의 VALIDATE_UTF8이 대체 문자로 바꾼다.
  size_t validMb = 0, invalid = 0;
  const unsigned char *b = (const unsigned char *)raw.data(), *e = b + raw.size();
  while (b < e) {
    unsigned c = *b;
    int len = c < 0x80 ? 1 : (c >> 5) == 6 ? 2 : (c >> 4) == 14 ? 3 : (c >> 3) == 30 ? 4 : 0;
    bool ok = len > 0 && b + len <= e;
    for (int i = 1; ok && i < len; i++) ok = (b[i] & 0xC0) == 0x80;
    if (!ok) { invalid++; b++; continue; }
    if (len > 1) validMb++;
    b += len;
  }
  if (invalid > validMb && raw.size() < INT_MAX) {
    int n = MultiByteToWideChar(CP_ACP, 0, raw.data(), (int)raw.size(), nullptr, 0);
    if (n > 0) {
      std::wstring w(n, 0);
      MultiByteToWideChar(CP_ACP, 0, raw.data(), (int)raw.size(), &w[0], n);
      return U8(w);
    }
  }
  return raw;
}

static bool ReadWholeFile(const std::wstring &path, std::string &out, DWORD *err, FILETIME *mt, ULONGLONG *sz) {
  HANDLE h = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                         nullptr, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
  if (h == INVALID_HANDLE_VALUE) { if (err) *err = GetLastError(); return false; }
  BY_HANDLE_FILE_INFORMATION fi;
  GetFileInformationByHandle(h, &fi);
  ULONGLONG size = ((ULONGLONG)fi.nFileSizeHigh << 32) | fi.nFileSizeLow;
  if (size > 512ull * 1024 * 1024) { CloseHandle(h); if (err) *err = ERROR_FILE_TOO_LARGE; return false; }
  out.resize((size_t)size);
  size_t got = 0;
  while (got < size) {
    DWORD rd = 0;
    DWORD want = (DWORD)std::min<ULONGLONG>(size - got, 64u << 20);
    if (!ReadFile(h, &out[got], want, &rd, nullptr) || rd == 0) break;
    got += rd;
  }
  out.resize(got);
  CloseHandle(h);
  if (mt) *mt = fi.ftLastWriteTime;
  if (sz) *sz = size;
  return true;
}

static DWORD WINAPI LoadThread(LPVOID p) {
  LoadJob *job = (LoadJob *)p;
  LoadResult *res = new LoadResult();
  res->gen = job->gen;
  res->path = job->path;
  res->keepScroll = job->keepScroll;
  res->pushHistory = job->pushHistory;
  std::string raw;
  if (ReadWholeFile(job->path, raw, &res->err, &res->mtime, &res->size)) {
    res->page = BuildPage(ToUtf8(std::move(raw)), job->attrs, mv_is_html_path(U8(job->path).c_str()) != 0);
    if (res->page.empty()) res->err = ERROR_OUTOFMEMORY;
  }
  delete job;
  if (!PostMessageW(g_hwnd, WM_APP_LOADED, 0, (LPARAM)res)) delete res;
  return 0;
}

static std::string HtmlAttrs() {
  std::string a;
  if (g_set.theme == 1) a = "class=\"theme-light\" ";
  else if (g_set.theme == 2) a = "class=\"theme-dark\" ";
  a += "style=\"--fs:" + std::to_string(g_set.fontPx) + "px\"";
  return a;
}

static void StartLoad(const std::wstring &path, bool keepScroll, bool pushHistory) {
  wchar_t full[MAX_PATH * 4];
  DWORD n = GetFullPathNameW(path.c_str(), ARRAYSIZE(full), full, nullptr);
  LoadJob *job = new LoadJob{++g_gen, (n && n < ARRAYSIZE(full)) ? std::wstring(full, n) : path, HtmlAttrs(),
                             keepScroll, pushHistory};
  g_loadsInFlight++;
  HANDLE th = CreateThread(nullptr, 0, LoadThread, job, 0, nullptr);
  if (th) CloseHandle(th);
  else { g_loadsInFlight--; delete job; }
}

// ───────────────────────── WebView 조작 ─────────────────────────
static void RunJS(const std::wstring &js, std::function<void(const std::string &)> cb = nullptr) {
  if (!g_wv) return;
  auto h = Make<ICoreWebView2ExecuteScriptCompletedHandler>([cb](HRESULT hr, LPCWSTR json) -> HRESULT {
    if (cb) cb(SUCCEEDED(hr) && json ? U8(json) : std::string("null"));
    return S_OK;
  });
  g_wv->ExecuteScript(js.c_str(), h);
  h->Release();  // ExecuteScript가 자기 참조를 잡는다
}

static std::wstring PageUrlFor(const std::wstring &dir, unsigned gen);

static void Navigate() {
  if (!g_wvReady || g_page.empty()) return;
  g_pageUrl = PageUrlFor(g_docDir, g_gen);
  g_wv->Navigate(g_pageUrl.c_str());
}

static bool IsSystemDark() {
  DWORD v = 1, cb = sizeof v;
  if (RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                   L"AppsUseLightTheme", RRF_RT_REG_DWORD, nullptr, &v, &cb) == ERROR_SUCCESS)
    return v == 0;
  return false;
}
static bool EffectiveDark() { return g_set.theme == 2 || (g_set.theme == 0 && IsSystemDark()); }

static void ApplyThemeNative() {
  BOOL dark = EffectiveDark();
  if (FAILED(DwmSetWindowAttribute(g_hwnd, 20 /*DWMWA_USE_IMMERSIVE_DARK_MODE*/, &dark, sizeof dark)))
    DwmSetWindowAttribute(g_hwnd, 19, &dark, sizeof dark);
  if (g_ctrl) {
    auto c2 = g_ctrl.as<ICoreWebView2Controller2>(IID_ICoreWebView2Controller2);
    if (c2) {
      COREWEBVIEW2_COLOR col = dark ? COREWEBVIEW2_COLOR{255, 13, 17, 23} : COREWEBVIEW2_COLOR{255, 255, 255, 255};
      c2->put_DefaultBackgroundColor(col);
    }
  }
  if (g_wv) {
    auto w13 = g_wv.as<ICoreWebView2_13>(IID_ICoreWebView2_13);
    Com<ICoreWebView2Profile> prof;
    if (w13 && SUCCEEDED(w13->get_Profile(prof.put())) && prof) {
      prof->put_PreferredColorScheme(g_set.theme == 1   ? COREWEBVIEW2_PREFERRED_COLOR_SCHEME_LIGHT
                                     : g_set.theme == 2 ? COREWEBVIEW2_PREFERRED_COLOR_SCHEME_DARK
                                                        : COREWEBVIEW2_PREFERRED_COLOR_SCHEME_AUTO);
    }
  }
  InvalidateRect(g_hwnd, nullptr, TRUE);
}

static void UpdateMenuChecks() {
  CheckMenuRadioItem(g_themeMenu, IDM_THEME_SYS, IDM_THEME_DARK, IDM_THEME_SYS + g_set.theme, MF_BYCOMMAND);
}

static void SetTheme(int t) {
  g_set.theme = t;
  ApplyThemeNative();
  UpdateMenuChecks();
  RunJS(std::wstring(L"window.mdview&&mdview.setTheme('") + (t == 1 ? L"light" : t == 2 ? L"dark" : L"") + L"')");
}

static void SetFont(int px) {
  if (px < 10) px = 10;
  if (px > 40) px = 40;
  g_set.fontPx = px;
  RunJS(L"window.mdview&&mdview.setFontSize(" + std::to_wstring(px) + L")");
}

// ───────────────────────── 레이아웃 / 찾기 막대 ─────────────────────────
static int Dpi() { return (int)GetDpiForWindow(g_hwnd); }
static int Sc(int v) { return MulDiv(v, Dpi(), 96); }

static void RecreateUiFont() {
  NONCLIENTMETRICSW ncm = {sizeof(ncm)};
  SystemParametersInfoForDpi(SPI_GETNONCLIENTMETRICS, sizeof ncm, &ncm, 0, Dpi());
  HFONT f = CreateFontIndirectW(&ncm.lfMessageFont);
  for (HWND h : {g_findEdit, g_findCount, g_findPrev, g_findNext, g_findClose})
    if (h) SendMessageW(h, WM_SETFONT, (WPARAM)f, TRUE);
  if (g_uiFont) DeleteObject(g_uiFont);
  g_uiFont = f;
}

static void LayoutFailUi();
static void Layout() {
  RECT rc;
  GetClientRect(g_hwnd, &rc);
  int barH = g_findVisible ? Sc(36) : 0;
  if (g_findVisible) {
    int pad = Sc(6), h = barH - 2 * pad, x = pad;
    MoveWindow(g_findEdit, x, pad, Sc(260), h, TRUE); x += Sc(260) + pad;
    MoveWindow(g_findPrev, x, pad, Sc(32), h, TRUE); x += Sc(32) + Sc(2);
    MoveWindow(g_findNext, x, pad, Sc(32), h, TRUE); x += Sc(32) + pad;
    MoveWindow(g_findCount, x, pad + Sc(3), Sc(140), h - Sc(3), TRUE);
    MoveWindow(g_findClose, rc.right - pad - Sc(32), pad, Sc(32), h, TRUE);
  }
  if (g_ctrl) {
    RECT b = rc;
    b.top += barH;
    g_ctrl->put_Bounds(b);
  }
  LayoutFailUi();
}

static void SetFindCount(int idx, int total) {
  wchar_t b[64];
  if (total <= 0) lstrcpyW(b, GetWindowTextLengthW(g_findEdit) ? T(L"결과 없음", L"No results") : L"");
  else wsprintfW(b, L"%d / %d", idx + 1, total);
  SetWindowTextW(g_findCount, b);
}

static void ShowFind(bool show) {
  g_findVisible = show;
  int sw = show ? SW_SHOW : SW_HIDE;
  for (HWND h : {g_findEdit, g_findCount, g_findPrev, g_findNext, g_findClose}) ShowWindow(h, sw);
  Layout();
  if (show) {
    SetFocus(g_findEdit);
    SendMessageW(g_findEdit, EM_SETSEL, 0, -1);
  } else {
    RunJS(L"window.mdview&&mdview.clearFind()");
    g_findTotal = 0;
    if (g_ctrl) g_ctrl->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
  }
}

static std::wstring FindText() {
  int n = GetWindowTextLengthW(g_findEdit);
  std::wstring s(n + 1, 0);
  GetWindowTextW(g_findEdit, &s[0], n + 1);
  s.resize(n);
  return s;
}

static void DoFind() {
  RunJS(L"window.mdview?mdview.find(" + JsQuote(FindText()) + L"):0", [](const std::string &r) {
    g_findTotal = atoi(r.c_str());
    SetFindCount(0, g_findTotal);
  });
}

static void FindStep(bool next) {
  if (!g_findVisible) { ShowFind(true); return; }
  if (g_findTotal <= 0) { DoFind(); return; }
  RunJS(next ? L"mdview.findNext()" : L"mdview.findPrev()", [](const std::string &r) {
    SetFindCount(atoi(r.c_str()), g_findTotal);
  });
}

static LRESULT CALLBACK FindEditProc(HWND h, UINT m, WPARAM w, LPARAM l, UINT_PTR, DWORD_PTR) {
  if (m == WM_KEYDOWN) {
    if (w == VK_RETURN) { FindStep(!(GetKeyState(VK_SHIFT) & 0x8000)); return 0; }
    if (w == VK_ESCAPE) { ShowFind(false); return 0; }
  }
  if (m == WM_CHAR && (w == L'\r' || w == 0x1B)) return 0;  // 경고음 방지
  return DefSubclassProc(h, m, w, l);
}

static void CreateFindBar() {
  DWORD st = WS_CHILD | WS_TABSTOP;
  g_findEdit = CreateWindowExW(WS_EX_CLIENTEDGE, L"EDIT", L"", st | ES_AUTOHSCROLL, 0, 0, 0, 0, g_hwnd,
                               (HMENU)IDC_FIND_EDIT, g_inst, nullptr);
  SendMessageW(g_findEdit, EM_SETCUEBANNER, TRUE, (LPARAM)T(L"문서에서 찾기", L"Find in document"));
  g_findPrev = CreateWindowExW(0, L"BUTTON", L"\u25B2", st | BS_PUSHBUTTON, 0, 0, 0, 0, g_hwnd,
                               (HMENU)IDC_FIND_PREV, g_inst, nullptr);
  g_findNext = CreateWindowExW(0, L"BUTTON", L"\u25BC", st | BS_PUSHBUTTON, 0, 0, 0, 0, g_hwnd,
                               (HMENU)IDC_FIND_NEXT, g_inst, nullptr);
  g_findCount = CreateWindowExW(0, L"STATIC", L"", WS_CHILD | SS_LEFT, 0, 0, 0, 0, g_hwnd,
                                (HMENU)IDC_FIND_COUNT, g_inst, nullptr);
  g_findClose = CreateWindowExW(0, L"BUTTON", L"\u2715", st | BS_PUSHBUTTON, 0, 0, 0, 0, g_hwnd,
                                (HMENU)IDC_FIND_CLOSE, g_inst, nullptr);
  SetWindowSubclass(g_findEdit, FindEditProc, 1, 0);
  RecreateUiFont();
}

// ───────────────────────── 최근 파일 / 제목 / 시작 화면 ─────────────────────────
static std::wstring BaseName(const std::wstring &p) {
  size_t s = p.find_last_of(L"\\/");
  return s == std::wstring::npos ? p : p.substr(s + 1);
}

static void RebuildRecentMenu() {
  while (GetMenuItemCount(g_recentMenu) > 0) DeleteMenu(g_recentMenu, 0, MF_BYPOSITION);
  if (g_set.recent.empty()) {
    AppendMenuW(g_recentMenu, MF_STRING | MF_GRAYED, 0, T(L"(없음)", L"(empty)"));
    return;
  }
  for (size_t i = 0; i < g_set.recent.size(); i++) {
    wchar_t compact[80];
    PathCompactPathExW(compact, g_set.recent[i].c_str(), 60, 0);
    std::wstring label = L"&" + std::to_wstring((i + 1) % 10) + L"  ";
    for (wchar_t c : std::wstring(compact)) { label += c; if (c == L'&') label += L'&'; }
    AppendMenuW(g_recentMenu, MF_STRING, IDM_RECENT_BASE + i, label.c_str());
  }
  AppendMenuW(g_recentMenu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(g_recentMenu, MF_STRING, IDM_RECENT_CLEAR, T(L"목록 지우기", L"Clear list"));
}

static void AddRecent(const std::wstring &path) {
  auto &r = g_set.recent;
  for (size_t i = 0; i < r.size(); i++)
    if (!lstrcmpiW(r[i].c_str(), path.c_str())) { r.erase(r.begin() + i); break; }
  r.insert(r.begin(), path);
  if (r.size() > 10) r.resize(10);
  RebuildRecentMenu();
  SaveRecent();
}

static void UpdateTitle() {
  std::wstring t = T(L"MD 뷰어", L"MD Viewer");
  if (!g_docPath.empty()) t = BaseName(g_docPath) + L" - " + t;
  SetWindowTextW(g_hwnd, t.c_str());
}

static std::string MdEscape(const std::wstring &s) {
  std::string r;
  for (char c : U8(s)) {
    if (strchr("\\`*_{}[]()<>#+-.!|&", c)) r += '\\';
    r += c;
  }
  return r;
}

static void ShowWelcome() {
  std::string md;
  if (g_ko) {
    md = "# MD 뷰어\n\n마크다운(.md)·HTML(.html) 파일을 이 창에 **끌어다 놓거나** `Ctrl+O`로 여세요.\n\n"
         "| 단축키 | 기능 |\n|---|---|\n| `Ctrl+O` | 파일 열기 |\n| `Ctrl+F`, `F3`, `Shift+F3` | 찾기, 다음, 이전 |\n"
         "| `Ctrl+T` | 목차 |\n| `Ctrl` `+` / `-` / `0` | 글자 크게 / 작게 / 기본 |\n| `F5` | 다시 불러오기 |\n"
         "| `Esc` | 표·이미지 크게 보기 닫기 |\n| `Backspace`, `Alt+←` | 이전 문서 |\n\n";
    if (!g_set.recent.empty()) md += "## 최근 파일\n\n";
  } else {
    md = "# MD Viewer\n\n**Drop** a Markdown (.md) or HTML (.html) file here or press `Ctrl+O`.\n\n"
         "| Shortcut | Action |\n|---|---|\n| `Ctrl+O` | Open |\n| `Ctrl+F`, `F3`, `Shift+F3` | Find, next, previous |\n"
         "| `Ctrl+T` | Table of contents |\n| `Ctrl` `+` / `-` / `0` | Font size |\n| `F5` | Reload |\n"
         "| `Esc` | Close table/image view |\n| `Backspace`, `Alt+←` | Previous document |\n\n";
    if (!g_set.recent.empty()) md += "## Recent files\n\n";
  }
  for (size_t i = 0; i < g_set.recent.size(); i++)
    md += "- [" + MdEscape(BaseName(g_set.recent[i])) + "](mdview-recent:" + std::to_string(i) + ")  \n  <small>" +
          MdEscape(g_set.recent[i]) + "</small>\n";
  g_gen++;
  g_page = BuildPage(md, HtmlAttrs());
  g_pageIsWelcome = true;
  g_docPath.clear();
  g_docDir.clear();
  UpdateTitle();
  Navigate();
}

// ───────────────────────── 문서 열기 ─────────────────────────
static void OpenDocument(const std::wstring &path, bool pushHistory = true) { StartLoad(path, false, pushHistory); }

static void OnLoaded(LoadResult *res) {
  g_loadsInFlight--;
  if (res->gen != g_gen) { delete res; return; }  // 더 새 요청이 있음
  if (res->err) {
    wchar_t msg[MAX_PATH * 5];
    wsprintfW(msg, T(L"파일을 열 수 없습니다.\n\n%s\n\n(오류 %lu)", L"Cannot open the file.\n\n%s\n\n(error %lu)"),
              res->path.c_str(), res->err);
    if (!res->keepScroll) MessageBoxW(g_hwnd, msg, T(L"MD 뷰어", L"MD Viewer"), MB_ICONWARNING);
    if (g_page.empty()) ShowWelcome();
    delete res;
    return;
  }
  if (res->pushHistory && !g_docPath.empty() && lstrcmpiW(g_docPath.c_str(), res->path.c_str()))
    g_history.push_back(g_docPath);
  bool sameDoc = !lstrcmpiW(g_docPath.c_str(), res->path.c_str());
  g_docPath = res->path;
  g_docDir = g_docPath.substr(0, g_docPath.find_last_of(L'\\'));
  g_docTime = res->mtime;
  g_docSize = res->size;
  g_page = std::move(res->page);
  g_pageIsWelcome = false;
  if (!sameDoc || !res->keepScroll) AddRecent(g_docPath);
  UpdateTitle();
  bool keep = res->keepScroll;
  delete res;
  if (keep && g_wvReady) {
    RunJS(L"window.mdview?mdview.scrollRatio():-1", [](const std::string &r) {
      g_restoreRatio = atof(r.c_str());
      Navigate();
    });
  } else {
    g_restoreRatio = -1;
    Navigate();
  }
}

static void OpenDialog() {
  wchar_t file[MAX_PATH * 4] = L"";
  OPENFILENAMEW ofn = {sizeof(ofn)};
  ofn.hwndOwner = g_hwnd;
  ofn.lpstrFilter =
      g_ko ? L"Markdown/HTML (*.md;*.markdown;*.html;*.htm)\0*.md;*.markdown;*.mdown;*.mkd;*.html;*.htm\0"
             L"마크다운 (*.md;*.markdown)\0*.md;*.markdown;*.mdown;*.mkd\0HTML (*.html;*.htm)\0*.html;*.htm\0"
             L"텍스트 (*.txt)\0*.txt\0모든 파일 (*.*)\0*.*\0"
           : L"Markdown/HTML (*.md;*.markdown;*.html;*.htm)\0*.md;*.markdown;*.mdown;*.mkd;*.html;*.htm\0"
             L"Markdown (*.md;*.markdown)\0*.md;*.markdown;*.mdown;*.mkd\0HTML (*.html;*.htm)\0*.html;*.htm\0"
             L"Text (*.txt)\0*.txt\0All files (*.*)\0*.*\0";
  ofn.lpstrFile = file;
  ofn.nMaxFile = ARRAYSIZE(file);
  ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_EXPLORER;
  std::wstring initDir = g_docDir;
  if (!initDir.empty()) ofn.lpstrInitialDir = initDir.c_str();
  if (GetOpenFileNameW(&ofn)) OpenDocument(file);
}

static void GoBackDoc() {
  if (g_history.empty()) return;
  std::wstring p = g_history.back();
  g_history.pop_back();
  OpenDocument(p, false);
}

// Esc/Backspace: 먼저 mdview.back()으로 모달을 닫아 보고, 아니면 앱 동작(찾기 닫기 / 이전 문서)
static void OnBackKey(bool isEsc) {
  RunJS(L"window.mdview?mdview.back():false", [isEsc](const std::string &r) {
    if (r == "true") return;
    if (isEsc) { if (g_findVisible) ShowFind(false); }
    else GoBackDoc();
  });
}

// ───────────────────────── 링크 / 외부 열기 ─────────────────────────
static void OpenExternal(const std::wstring &url) {
  if (mv_classify_link(U8(url).c_str()) != 1) return;  // http/https/mailto만
  ShellExecuteW(g_hwnd, L"open", url.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
}

static std::wstring PercentDecode(const std::wstring &s) {
  std::string bytes = U8(s), out;
  for (size_t i = 0; i < bytes.size(); i++) {
    if (bytes[i] == '%' && i + 2 < bytes.size() && isxdigit((unsigned char)bytes[i + 1]) &&
        isxdigit((unsigned char)bytes[i + 2])) {
      out += (char)strtol(bytes.substr(i + 1, 2).c_str(), nullptr, 16);
      i += 2;
    } else {
      out += bytes[i];
    }
  }
  return W(out);
}

// 문서 폴더 기준 상대 경로 → 절대 경로 (드라이브/UNC 금지)
static bool ResolveRelative(std::wstring rel, std::wstring &out) {
  if (g_docDir.empty()) return false;
  rel = rel.substr(0, rel.find_first_of(L"?#"));
  rel = PercentDecode(rel);
  if (rel.empty() || rel.find(L':') != std::wstring::npos) return false;
  for (auto &c : rel) if (c == L'/') c = L'\\';
  while (!rel.empty() && rel[0] == L'\\') rel.erase(0, 1);
  wchar_t full[MAX_PATH * 4];
  std::wstring joined = g_docDir + L"\\" + rel;
  DWORD n = GetFullPathNameW(joined.c_str(), ARRAYSIZE(full), full, nullptr);
  if (!n || n >= ARRAYSIZE(full)) return false;
  out.assign(full, n);
  return true;
}

static void OnLink(const std::wstring &href) {
  if (g_pageIsWelcome && href.rfind(L"mdview-recent:", 0) == 0) {
    size_t i = (size_t)_wtoi(href.c_str() + 14);
    if (i < g_set.recent.size()) OpenDocument(g_set.recent[i]);
    return;
  }
  switch (mv_classify_link(U8(href).c_str())) {
    case 1: OpenExternal(href); break;
    case 2: {
      std::wstring p;
      if (ResolveRelative(href, p)) OpenDocument(p);
      break;
    }
    default: break;  // javascript: 등은 무시
  }
}

static bool FileUrlToPath(const std::wstring &url, std::wstring &out) {
  if (_wcsnicmp(url.c_str(), L"file:", 5) != 0) return false;
  wchar_t buf[MAX_PATH * 4];
  DWORD n = ARRAYSIZE(buf);
  if (FAILED(PathCreateFromUrlW(url.c_str(), buf, &n, 0))) return false;
  out = buf;
  return true;
}

static std::wstring PageUrlFor(const std::wstring &dir, unsigned gen) {
  std::wstring segs;  // "C/Users/..." 또는 "UNC/server/share/..."
  std::wstring d = dir;
  if (d.rfind(L"\\\\?\\", 0) == 0) d = d.substr(4);
  if (d.size() >= 2 && d[1] == L':') segs = std::wstring(1, (wchar_t)towupper(d[0])) + d.substr(2);
  else if (d.rfind(L"\\\\", 0) == 0) segs = L"UNC\\" + d.substr(2);
  std::string u8 = U8(segs), enc;
  static const char hx[] = "0123456789ABCDEF";
  for (unsigned char c : u8) {
    if (c == '\\') enc += '/';
    else if (isalnum(c) || c == '-' || c == '_' || c == '.' || c == '~') enc += (char)c;
    else { enc += '%'; enc += hx[c >> 4]; enc += hx[c & 15]; }
  }
  while (!enc.empty() && enc.back() == '/') enc.pop_back();
  std::wstring url = std::wstring(kHost) + W(enc);
  if (url.back() == L'/') url.pop_back();
  return url + kPageName + L"?g=" + std::to_wstring(gen);
}

// https://mdview.localhost/C/a/b.png → C:\a\b.png (우리 호스트가 아니거나 형식이 틀리면 false)
static bool HostUrlToPath(const std::wstring &url, std::wstring &out) {
  size_t hn = wcslen(kHost);
  if (_wcsnicmp(url.c_str(), kHost, hn) != 0) return false;
  std::wstring rest = PercentDecode(url.substr(hn, url.find_first_of(L"?#", hn) - hn));
  for (auto &c : rest) if (c == L'/') c = L'\\';
  std::wstring p;
  if (rest.size() >= 2 && iswalpha(rest[0]) && rest[1] == L'\\') p = std::wstring(1, rest[0]) + L":" + rest.substr(1);
  else if (rest.size() == 1 && iswalpha(rest[0])) p = std::wstring(1, rest[0]) + L":\\";
  else if (_wcsnicmp(rest.c_str(), L"UNC\\", 4) == 0) p = L"\\\\" + rest.substr(4);
  else return false;
  wchar_t full[MAX_PATH * 4];
  DWORD n = GetFullPathNameW(p.c_str(), ARRAYSIZE(full), full, nullptr);
  if (!n || n >= ARRAYSIZE(full)) return false;
  out.assign(full, n);
  return true;
}

static bool IsPageUrl(const std::wstring &url) {
  std::wstring path = url.substr(0, url.find_first_of(L"?#"));
  size_t kn = wcslen(kPageName);
  return _wcsnicmp(url.c_str(), kHost, wcslen(kHost)) == 0 && path.size() >= kn &&
         _wcsicmp(path.c_str() + path.size() - kn, kPageName) == 0;
}

// ───────────────────────── 기본 앱 등록 (HKCU, 관리자 권한 불필요) ─────────────────────────
static const wchar_t kProgId[] = L"MDViewer.Markdown";
static const wchar_t *const kExts[] = {L".md", L".markdown", L".mdown", L".mkd"};
static const wchar_t *const kHtmlExts[] = {L".html", L".htm"};  // 별도 동의 시에만, 기본값은 절대 바꾸지 않음

static bool RegSet(const std::wstring &key, const wchar_t *name, const std::wstring &val) {
  HKEY k;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, key.c_str(), 0, nullptr, 0, KEY_SET_VALUE, nullptr, &k, nullptr) != ERROR_SUCCESS)
    return false;
  LSTATUS st = RegSetValueExW(k, name, 0, REG_SZ, (const BYTE *)val.c_str(), (DWORD)((val.size() + 1) * sizeof(wchar_t)));
  RegCloseKey(k);
  return st == ERROR_SUCCESS;
}

static std::wstring RegGet(const std::wstring &key, const wchar_t *name) {
  wchar_t buf[512];
  DWORD cb = sizeof buf;
  if (RegGetValueW(HKEY_CURRENT_USER, key.c_str(), name, RRF_RT_REG_SZ, nullptr, buf, &cb) == ERROR_SUCCESS) return buf;
  return {};
}

static void RegisterAssoc() {
  if (MessageBoxW(g_hwnd,
                  T(L".md 파일을 MD 뷰어로 열 수 있게 현재 사용자 계정에 등록합니다(관리자 권한 불필요).\n\n"
                    L"exe 파일을 다른 곳으로 옮기면 다시 등록해야 합니다. 계속할까요?",
                    L"Register MD Viewer for .md files for the current user (no admin needed).\n\n"
                    L"If you move the exe later, register again. Continue?"),
                  T(L"기본 앱으로 등록", L"Register as default app"), MB_YESNO | MB_ICONQUESTION) != IDYES)
    return;
  wchar_t exe[MAX_PATH * 4];
  GetModuleFileNameW(nullptr, exe, ARRAYSIZE(exe));
  std::wstring cmd = L"\"" + std::wstring(exe) + L"\" \"%1\"";
  std::wstring cls = L"Software\\Classes\\";
  bool ok = RegSet(cls + kProgId, nullptr, T(L"마크다운 문서", L"Markdown document"));
  ok &= RegSet(cls + kProgId + L"\\DefaultIcon", nullptr, L"\"" + std::wstring(exe) + L"\",0");
  ok &= RegSet(cls + kProgId + L"\\shell\\open\\command", nullptr, cmd);
  std::wstring app = cls + L"Applications\\MDViewer.exe";
  ok &= RegSet(app, L"FriendlyAppName", T(L"MD 뷰어", L"MD Viewer"));
  ok &= RegSet(app + L"\\shell\\open\\command", nullptr, cmd);
  for (auto e : kExts) {
    ok &= RegSet(cls + e + L"\\OpenWithProgids", kProgId, L"");
    RegSet(app + L"\\SupportedTypes", e, L"");
    if (RegGet(cls + e, nullptr).empty()) RegSet(cls + e, nullptr, kProgId);
  }
  // HTML은 브라우저 기본값을 건드리지 않도록 따로 묻고, "연결 프로그램" 목록에만 추가한다.
  if (MessageBoxW(g_hwnd,
                  T(L"HTML 파일(.html/.htm)도 '연결 프로그램' 목록에 추가할까요?\n\n"
                    L"웹 브라우저의 기본 설정은 바뀌지 않습니다.",
                    L"Also add MD Viewer to the 'Open with' list for HTML files (.html/.htm)?\n\n"
                    L"Your default web browser is not changed."),
                  T(L"HTML 연결 (선택)", L"HTML (optional)"), MB_YESNO | MB_ICONQUESTION | MB_DEFBUTTON2) == IDYES) {
    for (auto e : kHtmlExts) {
      ok &= RegSet(cls + e + L"\\OpenWithProgids", kProgId, L"");
      RegSet(app + L"\\SupportedTypes", e, L"");
    }
  }
  SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
  if (!ok) {
    MessageBoxW(g_hwnd, T(L"등록 중 오류가 났습니다.", L"Registration failed."), T(L"MD 뷰어", L"MD Viewer"), MB_ICONWARNING);
    return;
  }
  MessageBoxW(g_hwnd,
              T(L"등록했습니다.\n\nWindows 10/11에서는 기본 앱을 사용자가 직접 골라야 합니다. 다음 창에서 'MD 뷰어'를 고르고 "
                L"'항상 이 앱을 사용'을 선택하세요.",
                L"Registered.\n\nWindows 10/11 requires you to pick the default app yourself. In the next dialog choose "
                L"'MD Viewer' and 'Always'."),
              T(L"MD 뷰어", L"MD Viewer"), MB_ICONINFORMATION);
  OPENASINFO oai = {};
  std::wstring sample = g_docPath.empty() ? std::wstring(L"README.md") : g_docPath;
  oai.pcszFile = sample.c_str();
  oai.oaifInFlags = OAIF_ALLOW_REGISTRATION | OAIF_REGISTER_EXT;
  SHOpenWithDialog(g_hwnd, &oai);
}

static void UnregisterAssoc() {
  std::wstring cls = L"Software\\Classes\\";
  RegDeleteTreeW(HKEY_CURRENT_USER, (cls + kProgId).c_str());
  RegDeleteTreeW(HKEY_CURRENT_USER, (cls + L"Applications\\MDViewer.exe").c_str());
  for (auto e : kHtmlExts) {
    HKEY k;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, (cls + e + L"\\OpenWithProgids").c_str(), 0, KEY_SET_VALUE, &k) == ERROR_SUCCESS) {
      RegDeleteValueW(k, kProgId);
      RegCloseKey(k);
    }
  }
  for (auto e : kExts) {
    HKEY k;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, (cls + e + L"\\OpenWithProgids").c_str(), 0, KEY_SET_VALUE, &k) == ERROR_SUCCESS) {
      RegDeleteValueW(k, kProgId);
      RegCloseKey(k);
    }
    if (RegGet(cls + e, nullptr) == kProgId &&
        RegOpenKeyExW(HKEY_CURRENT_USER, (cls + e).c_str(), 0, KEY_SET_VALUE, &k) == ERROR_SUCCESS) {
      RegDeleteValueW(k, nullptr);
      RegCloseKey(k);
    }
  }
  SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
  MessageBoxW(g_hwnd, T(L"등록을 해제했습니다.", L"Unregistered."), T(L"MD 뷰어", L"MD Viewer"), MB_ICONINFORMATION);
}

// ───────────────────────── 목차 ─────────────────────────
static void ShowToc() {
  RunJS(L"window.mdview?mdview.toc():'[]'", [](const std::string &r) {
    JVal outer, arr;
    // 결과는 "JSON 문자열을 담은 JSON 문자열"
    if (!JParser(r).parse(outer) || outer.t != JVal::Str || !JParser(outer.s).parse(arr) || arr.t != JVal::Arr) return;
    HMENU m = CreatePopupMenu();
    g_tocIds.clear();
    for (auto &it : arr.a) {
      const JVal *lv = it.get("level"), *tx = it.get("text"), *id = it.get("id");
      if (!tx || !id || g_tocIds.size() >= 999) continue;
      int level = lv ? (int)lv->n : 1;
      std::wstring label(std::max(0, level - 1) * 3, L' ');
      std::wstring text = W(tx->s);
      if (text.size() > 80) text = text.substr(0, 80) + L"…";
      for (wchar_t c : text) { label += c; if (c == L'&') label += L'&'; }
      AppendMenuW(m, MF_STRING, IDM_TOC_BASE + g_tocIds.size(), label.c_str());
      g_tocIds.push_back(W(id->s));
    }
    if (g_tocIds.empty()) AppendMenuW(m, MF_STRING | MF_GRAYED, 0, T(L"제목이 없습니다", L"No headings"));
    POINT pt = {Sc(8), g_findVisible ? Sc(36) : 0};
    ClientToScreen(g_hwnd, &pt);
    int cmd = TrackPopupMenu(m, TPM_RETURNCMD | TPM_LEFTALIGN | TPM_TOPALIGN, pt.x, pt.y, 0, g_hwnd, nullptr);
    DestroyMenu(m);
    if (cmd >= IDM_TOC_BASE && cmd < IDM_TOC_BASE + (int)g_tocIds.size())
      RunJS(L"mdview.scrollTo(" + JsQuote(g_tocIds[cmd - IDM_TOC_BASE]) + L")");
  });
}

// ───────────────────────── WebView2 생성 ─────────────────────────
// viewer.js는 iOS(webkit.messageHandlers)·Android(MdviewBridge)만 안다. WebView2의 chrome.webview를
// MdviewBridge 이름으로 노출하고, Esc/Backspace/Ctrl+휠을 네이티브로 전달한다. (CSP와 무관하게 실행되는 주입 스크립트)
static const wchar_t kBridgeJs[] =
    LR"JS((function(){var wv=window.chrome&&window.chrome.webview;if(!wv)return;
try{Object.defineProperty(window,'MdviewBridge',{value:Object.freeze({postMessage:function(m){wv.postMessage(String(m));}}),configurable:false,writable:false});}catch(e){}
function send(t,p){wv.postMessage(JSON.stringify({type:t,payload:p}));}
window.addEventListener('keydown',function(e){var t=e.target;if(t&&(t.isContentEditable||/^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName)))return;
if(e.key==='Escape'&&!e.ctrlKey&&!e.altKey){e.preventDefault();send('key','esc');}
else if((e.key==='Backspace'&&!e.ctrlKey&&!e.altKey)||(e.key==='ArrowLeft'&&e.altKey)||e.key==='BrowserBack'){e.preventDefault();send('key','back');}},true);
window.addEventListener('wheel',function(e){if(e.ctrlKey){e.preventDefault();send('zoom',e.deltaY<0?1:-1);}},{passive:false,capture:true});
window.addEventListener('mouseup',function(e){if(e.button===3){e.preventDefault();send('key','back');}},true);
})();)JS";

static void StartWebView();

static void ServeResource(ICoreWebView2WebResourceRequestedEventArgs *args) {
  Com<ICoreWebView2WebResourceRequest> req;
  if (FAILED(args->get_Request(req.put())) || !req) return;
  CoStr uri;
  req->get_Uri(&uri.p);
  std::wstring u = uri.str();
  Com<ICoreWebView2WebResourceResponse> resp;
  auto respond = [&](const void *data, size_t n, int status, const wchar_t *reason, const wchar_t *headers) {
    Com<IStream> st;
    if (data) st.attach(SHCreateMemStream((const BYTE *)data, (UINT)n));
    if (SUCCEEDED(g_env->CreateWebResourceResponse(st.get(), status, reason, headers, resp.put())) && resp)
      args->put_Response(resp.get());
  };
  if (_wcsnicmp(u.c_str(), kHost, wcslen(kHost)) != 0) {
    // 외부(네트워크) 요청 차단. data: URL은 이 이벤트를 거치지 않는다.
    respond(nullptr, 0, 403, L"Blocked", L"");
    return;
  }
  if (IsPageUrl(u)) {
    respond(g_page.data(), g_page.size(), 200, L"OK", L"Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store");
    return;
  }
  // 문서 속 상대 경로 이미지. 이미지 확장자만 내준다.
  std::wstring path;
  std::string data;
  const wchar_t *mime = nullptr;
  if (HostUrlToPath(u, path)) {
    size_t dot = path.find_last_of(L'.');
    std::wstring ext = dot == std::wstring::npos ? L"" : path.substr(dot + 1);
    CharLowerBuffW(&ext[0], (DWORD)ext.size());
    static const struct { const wchar_t *e, *m; } kMimes[] = {
      {L"png", L"image/png"}, {L"jpg", L"image/jpeg"}, {L"jpeg", L"image/jpeg"}, {L"gif", L"image/gif"},
      {L"webp", L"image/webp"}, {L"svg", L"image/svg+xml"}, {L"bmp", L"image/bmp"}, {L"ico", L"image/x-icon"},
      {L"avif", L"image/avif"}};
    for (auto &mm : kMimes) if (ext == mm.e) mime = mm.m;
  }
  if (!mime || !ReadWholeFile(path, data, nullptr, nullptr, nullptr)) {
    respond(nullptr, 0, 404, L"Not Found", L"");
    return;
  }
  std::wstring headers = std::wstring(L"Content-Type: ") + mime + L"\r\nX-Content-Type-Options: nosniff";
  respond(data.data(), data.size(), 200, L"OK", headers.c_str());
}

static void OnWebMessage(const std::string &json) {
  JVal v;
  if (!JParser(json).parse(v) || v.t != JVal::Obj) return;
  const JVal *type = v.get("type"), *payload = v.get("payload");
  if (!type || type->t != JVal::Str) return;
  const std::string &t = type->s;
  if (t == "ready") {
    if (g_restoreRatio >= 0) {
      wchar_t js[96];
      swprintf(js, 96, L"mdview.restoreScroll(%.6f)", g_restoreRatio);
      RunJS(js);
      g_restoreRatio = -1;
    }
    g_modalOpen = false;
    if (g_findVisible) SetFindCount(0, g_findTotal = 0);
  } else if (t == "link" && payload && payload->t == JVal::Str) {
    OnLink(W(payload->s));
  } else if (t == "modal" && payload) {
    g_modalOpen = payload->b;
  } else if (t == "key" && payload && payload->t == JVal::Str) {
    OnBackKey(payload->s == "esc");
  } else if (t == "zoom" && payload) {
    SetFont(g_set.fontPx + (payload->n > 0 ? 1 : -1));
  }
}

static void OnNavigationStarting(ICoreWebView2NavigationStartingEventArgs *args) {
  CoStr uri;
  args->get_Uri(&uri.p);
  std::wstring u = uri.str();
  // 우리 페이지(같은 로드 번호 g=)만 허용. URL 정규화 차이에 흔들리지 않도록 번호로 비교한다.
  auto genOf = [](const std::wstring &x) { size_t q = x.rfind(L"?g="); return q == std::wstring::npos ? std::wstring() : x.substr(q); };
  if (IsPageUrl(u) && !g_pageUrl.empty() && genOf(u) == genOf(g_pageUrl)) return;
  args->put_Cancel(TRUE);
  BOOL user = FALSE;
  args->get_IsUserInitiated(&user);
  std::wstring path;
  if (IsPageUrl(u)) {
    OnBackKey(false);  // 마우스 뒤로 버튼 등 WebView 기록 이동 → 이전 문서
  } else if (FileUrlToPath(u, path)) {
    OpenDocument(path);  // 파일을 WebView에 끌어다 놓으면 file:// 이동이 일어난다
  } else if (HostUrlToPath(u, path)) {
    if (mv_classify_link(U8(BaseName(path)).c_str()) == 2) OpenDocument(path);  // 표 전체화면 안의 상대 .md 링크 등
  } else if (user) {
    OpenExternal(u);  // http/https/mailto만 OS로
  }
}

static void OnControllerCreated(ICoreWebView2Controller *ctrl) {
  g_ctrl.attach(ctrl);
  ctrl->AddRef();
  ctrl->get_CoreWebView2(g_wv.put());
  Com<ICoreWebView2Settings> s;
  g_wv->get_Settings(s.put());
  if (s) {
    wchar_t dev[8] = L"";
    GetEnvironmentVariableW(L"MDVIEWER_DEVTOOLS", dev, 8);
    s->put_AreDevToolsEnabled(dev[0] == L'1');
    s->put_AreDefaultScriptDialogsEnabled(FALSE);
    s->put_IsStatusBarEnabled(FALSE);
    s->put_IsZoomControlEnabled(FALSE);
    s->put_IsWebMessageEnabled(TRUE);
    s->put_AreHostObjectsAllowed(FALSE);
    if (auto s3 = s.as<ICoreWebView2Settings3>(IID_ICoreWebView2Settings3)) s3->put_AreBrowserAcceleratorKeysEnabled(FALSE);
    if (auto s4 = s.as<ICoreWebView2Settings4>(IID_ICoreWebView2Settings4)) {
      s4->put_IsPasswordAutosaveEnabled(FALSE);
      s4->put_IsGeneralAutofillEnabled(FALSE);
    }
    if (auto s6 = s.as<ICoreWebView2Settings6>(IID_ICoreWebView2Settings6)) s6->put_IsSwipeNavigationEnabled(FALSE);
  }
  EventRegistrationToken tok;
  auto h1 = Make<ICoreWebView2WebResourceRequestedEventHandler>(
      [](ICoreWebView2 *, ICoreWebView2WebResourceRequestedEventArgs *a) -> HRESULT { ServeResource(a); return S_OK; });
  g_wv->AddWebResourceRequestedFilter(L"*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL);
  g_wv->add_WebResourceRequested(h1, &tok);
  h1->Release();
  auto h2 = Make<ICoreWebView2WebMessageReceivedEventHandler>(
      [](ICoreWebView2 *, ICoreWebView2WebMessageReceivedEventArgs *a) -> HRESULT {
        CoStr s;
        if (SUCCEEDED(a->TryGetWebMessageAsString(&s.p)) && s.p) OnWebMessage(U8(s.str()));
        return S_OK;
      });
  g_wv->add_WebMessageReceived(h2, &tok);
  h2->Release();
  auto h3 = Make<ICoreWebView2NavigationStartingEventHandler>(
      [](ICoreWebView2 *, ICoreWebView2NavigationStartingEventArgs *a) -> HRESULT { OnNavigationStarting(a); return S_OK; });
  g_wv->add_NavigationStarting(h3, &tok);
  h3->Release();
  auto h4 = Make<ICoreWebView2NewWindowRequestedEventHandler>(
      [](ICoreWebView2 *, ICoreWebView2NewWindowRequestedEventArgs *a) -> HRESULT {
        a->put_Handled(TRUE);  // 새 창은 절대 만들지 않는다
        CoStr uri;
        a->get_Uri(&uri.p);
        BOOL user = FALSE;
        a->get_IsUserInitiated(&user);
        std::wstring path;
        if (FileUrlToPath(uri.str(), path)) OpenDocument(path);
        else if (user) OpenExternal(uri.str());
        return S_OK;
      });
  g_wv->add_NewWindowRequested(h4, &tok);
  h4->Release();
  auto h5 = Make<ICoreWebView2PermissionRequestedEventHandler>(
      [](ICoreWebView2 *, ICoreWebView2PermissionRequestedEventArgs *a) -> HRESULT {
        a->put_State(COREWEBVIEW2_PERMISSION_STATE_DENY);
        return S_OK;
      });
  g_wv->add_PermissionRequested(h5, &tok);
  h5->Release();
  if (auto w4 = g_wv.as<ICoreWebView2_4>(IID_ICoreWebView2_4)) {
    auto h6 = Make<ICoreWebView2DownloadStartingEventHandler>(
        [](ICoreWebView2 *, ICoreWebView2DownloadStartingEventArgs *a) -> HRESULT { a->put_Cancel(TRUE); return S_OK; });
    w4->add_DownloadStarting(h6, &tok);
    h6->Release();
  }
  auto h7 = Make<ICoreWebView2ProcessFailedEventHandler>(
      [](ICoreWebView2 *, ICoreWebView2ProcessFailedEventArgs *a) -> HRESULT {
        COREWEBVIEW2_PROCESS_FAILED_KIND k;
        a->get_ProcessFailedKind(&k);
        if (k == COREWEBVIEW2_PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED) {
          // WebView 전체를 다시 만든다
          g_wvReady = false;
          if (g_ctrl) g_ctrl->Close();
          g_wv.reset();
          g_ctrl.reset();
          g_env.reset();
          StartWebView();
        } else if (k == COREWEBVIEW2_PROCESS_FAILED_KIND_RENDER_PROCESS_EXITED ||
                   k == COREWEBVIEW2_PROCESS_FAILED_KIND_RENDER_PROCESS_UNRESPONSIVE) {
          g_gen++;
          Navigate();
        }
        return S_OK;
      });
  g_wv->add_ProcessFailed(h7, &tok);
  h7->Release();
  auto h8 = Make<ICoreWebView2AcceleratorKeyPressedEventHandler>(
      [](ICoreWebView2Controller *, ICoreWebView2AcceleratorKeyPressedEventArgs *a) -> HRESULT {
        COREWEBVIEW2_KEY_EVENT_KIND kind;
        a->get_KeyEventKind(&kind);
        if (kind != COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN && kind != COREWEBVIEW2_KEY_EVENT_KIND_SYSTEM_KEY_DOWN) return S_OK;
        UINT vk = 0;
        a->get_VirtualKey(&vk);
        BYTE mods = FVIRTKEY;
        if (GetKeyState(VK_CONTROL) & 0x8000) mods |= FCONTROL;
        if (GetKeyState(VK_SHIFT) & 0x8000) mods |= FSHIFT;
        if (GetKeyState(VK_MENU) & 0x8000) mods |= FALT;
        for (auto &ac : g_accels) {
          if (ac.key == vk && ac.fVirt == mods) {
            a->put_Handled(TRUE);
            PostMessageW(g_hwnd, WM_COMMAND, ac.cmd, 0);
            break;
          }
        }
        return S_OK;
      });
  g_ctrl->add_AcceleratorKeyPressed(h8, &tok);
  h8->Release();

  ApplyThemeNative();
  Layout();
  auto h9 = Make<ICoreWebView2AddScriptToExecuteOnDocumentCreatedCompletedHandler>(
      [](HRESULT, LPCWSTR) -> HRESULT {
        g_wvReady = true;
        if (!g_page.empty()) Navigate();
        else if (g_loadsInFlight == 0) ShowWelcome();
        return S_OK;
      });
  g_wv->AddScriptToExecuteOnDocumentCreated(kBridgeJs, h9);
  h9->Release();
  g_ctrl->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
}

// WebView2를 쓸 수 없을 때: 모달 창 대신 창 안에 안내문 + [WebView2 받기] [다시 시도] 버튼을 보여 준다.
// (스토어 인증 기기·런타임 없는 Win10에서도 앱이 "멈춘 것처럼" 보이지 않게)
static HWND g_failText, g_failDownload, g_failRetry;
static const wchar_t kWv2Bootstrapper[] = L"https://go.microsoft.com/fwlink/p/?LinkId=2124703";

static void LayoutFailUi() {
  if (!g_failText) return;
  RECT rc;
  GetClientRect(g_hwnd, &rc);
  int w = std::min<int>(rc.right - Sc(48), Sc(560)), x = (rc.right - w) / 2, y = std::max<int>(Sc(24), rc.bottom / 2 - Sc(130));
  MoveWindow(g_failText, x, y, w, Sc(170), TRUE);
  int bw = Sc(200), bh = Sc(34), gap = Sc(12), bx = (rc.right - (2 * bw + gap)) / 2, by = y + Sc(180);
  MoveWindow(g_failDownload, bx, by, bw, bh, TRUE);
  MoveWindow(g_failRetry, bx + bw + gap, by, bw, bh, TRUE);
}

static void WebViewMissing(HRESULT hr) {
  if (g_wvFailed) return;  // 환경/컨트롤러 단계에서 두 번 불려도 한 번만
  g_wvFailed = true;
  std::wstring dll, ver;
  bool runtimeFound = Wv2FindRuntime(g_exeDir, &dll, &ver);
  wchar_t msg[1024];
  if (!runtimeFound)
    wsprintfW(msg, T(L"문서를 표시하려면 Microsoft Edge WebView2 런타임이 필요합니다.\n\n"
                     L"Microsoft가 무료로 제공하며 Windows 11과 대부분의 Windows 10에는 이미 설치되어 있습니다. "
                     L"아래 [WebView2 받기]로 설치한 뒤 [다시 시도]를 누르세요.",
                     L"Microsoft Edge WebView2 Runtime is required to display documents.\n\n"
                     L"It is free from Microsoft and already installed on Windows 11 and most Windows 10 PCs. "
                     L"Install it with [Get WebView2], then press [Try again]."));
  else
    wsprintfW(msg, T(L"문서 표시 엔진(WebView2)을 시작하지 못했습니다. (오류 0x%08X)\n\n"
                     L"잠시 후 [다시 시도]를 누르세요. 계속되면 WebView2 런타임을 다시 설치해 보세요.",
                     L"Could not start the document engine (WebView2). (error 0x%08X)\n\n"
                     L"Press [Try again]. If it keeps failing, reinstall the WebView2 Runtime."),
              (unsigned)hr);
  if (!g_failText) {
    g_failText = CreateWindowExW(0, L"STATIC", L"", WS_CHILD | SS_CENTER, 0, 0, 0, 0, g_hwnd, nullptr, g_inst, nullptr);
    g_failDownload = CreateWindowExW(0, L"BUTTON", T(L"WebView2 받기", L"Get WebView2"), WS_CHILD | WS_TABSTOP | BS_PUSHBUTTON,
                                     0, 0, 0, 0, g_hwnd, (HMENU)IDC_WV_DOWNLOAD, g_inst, nullptr);
    g_failRetry = CreateWindowExW(0, L"BUTTON", T(L"다시 시도", L"Try again"), WS_CHILD | WS_TABSTOP | BS_DEFPUSHBUTTON, 0,
                                  0, 0, 0, g_hwnd, (HMENU)IDC_WV_RETRY, g_inst, nullptr);
    for (HWND hw : {g_failText, g_failDownload, g_failRetry}) SendMessageW(hw, WM_SETFONT, (WPARAM)g_uiFont, TRUE);
  }
  SetWindowTextW(g_failText, msg);
  for (HWND hw : {g_failText, g_failDownload, g_failRetry}) ShowWindow(hw, SW_SHOW);
  LayoutFailUi();
  SetFocus(runtimeFound ? g_failRetry : g_failDownload);
}

static void StartWebView();
static void RetryWebView() {
  for (HWND hw : {g_failText, g_failDownload, g_failRetry}) if (hw) ShowWindow(hw, SW_HIDE);
  g_wvFailed = false;
  g_wvReady = false;
  if (g_ctrl) g_ctrl->Close();
  g_wv.reset();
  g_ctrl.reset();
  g_env.reset();
  StartWebView();
}

static void StartWebView() {
  std::wstring udf = g_dataDir + L"\\WebView2";
  auto h = Make<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
      [](HRESULT hr, ICoreWebView2Environment *env) -> HRESULT {
        if (FAILED(hr) || !env) { WebViewMissing(hr); return S_OK; }
        g_env.attach(env);
        env->AddRef();
        auto hc = Make<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
            [](HRESULT hr2, ICoreWebView2Controller *c) -> HRESULT {
              if (FAILED(hr2) || !c) { WebViewMissing(hr2); return S_OK; }
              OnControllerCreated(c);
              return S_OK;
            });
        HRESULT hr3 = env->CreateCoreWebView2Controller(g_hwnd, hc);
        hc->Release();
        if (FAILED(hr3)) WebViewMissing(hr3);
        return S_OK;
      });
  std::wstring ver;
  HRESULT hr = Wv2CreateEnvironment(g_exeDir, udf.c_str(), h, &ver);
  h->Release();
  if (FAILED(hr)) WebViewMissing(hr);
}

// ───────────────────────── 메뉴 / 단축키 ─────────────────────────
static void BuildMenu() {
  g_menu = CreateMenu();
  HMENU file = CreatePopupMenu();
  g_recentMenu = CreatePopupMenu();
  AppendMenuW(file, MF_STRING, IDM_OPEN, T(L"열기(&O)...\tCtrl+O", L"&Open...\tCtrl+O"));
  AppendMenuW(file, MF_POPUP, (UINT_PTR)g_recentMenu, T(L"최근 파일(&R)", L"&Recent files"));
  AppendMenuW(file, MF_STRING, IDM_RELOAD, T(L"다시 불러오기\tF5", L"Reload\tF5"));
  AppendMenuW(file, MF_STRING, IDM_SHOWFOLDER, T(L"폴더에서 보기", L"Show in folder"));
  AppendMenuW(file, MF_STRING, IDM_PRINT, T(L"인쇄(&P)...\tCtrl+P", L"&Print...\tCtrl+P"));
  AppendMenuW(file, MF_SEPARATOR, 0, nullptr);
  if (!IsPackaged()) {  // 스토어판은 파일 연결을 패키지 매니페스트가 맡는다
    AppendMenuW(file, MF_STRING, IDM_REGISTER, T(L".md 기본 앱으로 등록...", L"Register as .md app..."));
    AppendMenuW(file, MF_STRING, IDM_UNREGISTER, T(L"기본 앱 등록 해제", L"Unregister"));
    AppendMenuW(file, MF_SEPARATOR, 0, nullptr);
  }
  AppendMenuW(file, MF_STRING, IDM_EXIT, T(L"끝내기(&X)\tAlt+F4", L"E&xit\tAlt+F4"));
  HMENU view = CreatePopupMenu();
  HMENU theme = CreatePopupMenu();
  AppendMenuW(theme, MF_STRING, IDM_THEME_SYS, T(L"시스템 설정 따름", L"Use system setting"));
  AppendMenuW(theme, MF_STRING, IDM_THEME_LIGHT, T(L"라이트", L"Light"));
  AppendMenuW(theme, MF_STRING, IDM_THEME_DARK, T(L"다크", L"Dark"));
  AppendMenuW(view, MF_STRING, IDM_FIND, T(L"찾기(&F)...\tCtrl+F", L"&Find...\tCtrl+F"));
  AppendMenuW(view, MF_STRING, IDM_FINDNEXT, T(L"다음 찾기\tF3", L"Find next\tF3"));
  AppendMenuW(view, MF_STRING, IDM_FINDPREV, T(L"이전 찾기\tShift+F3", L"Find previous\tShift+F3"));
  AppendMenuW(view, MF_STRING, IDM_TOC, T(L"목차(&T)\tCtrl+T", L"&Contents\tCtrl+T"));
  AppendMenuW(view, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(view, MF_STRING, IDM_FONT_INC, T(L"글자 크게\tCtrl++", L"Larger text\tCtrl++"));
  AppendMenuW(view, MF_STRING, IDM_FONT_DEC, T(L"글자 작게\tCtrl+-", L"Smaller text\tCtrl+-"));
  AppendMenuW(view, MF_STRING, IDM_FONT_RESET, T(L"기본 크기\tCtrl+0", L"Default size\tCtrl+0"));
  AppendMenuW(view, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(view, MF_POPUP, (UINT_PTR)theme, T(L"테마", L"Theme"));
  AppendMenuW(view, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(view, MF_STRING, IDM_BACK, T(L"이전 문서\tAlt+←", L"Previous document\tAlt+Left"));
  HMENU help = CreatePopupMenu();
  AppendMenuW(help, MF_STRING, IDM_ABOUT, T(L"MD 뷰어 정보", L"About MD Viewer"));
  AppendMenuW(g_menu, MF_POPUP, (UINT_PTR)file, T(L"파일(&F)", L"&File"));
  AppendMenuW(g_menu, MF_POPUP, (UINT_PTR)view, T(L"보기(&V)", L"&View"));
  AppendMenuW(g_menu, MF_STRING, IDM_TOC, T(L"목차(&T)", L"&Contents"));
  AppendMenuW(g_menu, MF_POPUP, (UINT_PTR)help, T(L"도움말(&H)", L"&Help"));
  g_themeMenu = theme;
  RebuildRecentMenu();
  UpdateMenuChecks();

  g_accels = {
      {FVIRTKEY | FCONTROL, 'O', IDM_OPEN},
      {FVIRTKEY | FCONTROL, 'F', IDM_FIND},
      {FVIRTKEY, VK_F3, IDM_FINDNEXT},
      {FVIRTKEY | FSHIFT, VK_F3, IDM_FINDPREV},
      {FVIRTKEY | FCONTROL, 'G', IDM_FINDNEXT},
      {FVIRTKEY | FCONTROL | FSHIFT, 'G', IDM_FINDPREV},
      {FVIRTKEY | FCONTROL, 'T', IDM_TOC},
      {FVIRTKEY | FCONTROL, VK_OEM_PLUS, IDM_FONT_INC},
      {FVIRTKEY | FCONTROL | FSHIFT, VK_OEM_PLUS, IDM_FONT_INC},
      {FVIRTKEY | FCONTROL, VK_ADD, IDM_FONT_INC},
      {FVIRTKEY | FCONTROL, VK_OEM_MINUS, IDM_FONT_DEC},
      {FVIRTKEY | FCONTROL, VK_SUBTRACT, IDM_FONT_DEC},
      {FVIRTKEY | FCONTROL, '0', IDM_FONT_RESET},
      {FVIRTKEY | FCONTROL, VK_NUMPAD0, IDM_FONT_RESET},
      {FVIRTKEY, VK_F5, IDM_RELOAD},
      {FVIRTKEY | FCONTROL, 'R', IDM_RELOAD},
      {FVIRTKEY | FCONTROL, 'P', IDM_PRINT},
      {FVIRTKEY | FCONTROL, 'W', IDM_CLOSEWIN},
      {FVIRTKEY | FALT, VK_LEFT, IDM_BACK},
  };
  g_accel = CreateAcceleratorTableW(g_accels.data(), (int)g_accels.size());
}

static void OnCommand(int id) {
  if (id >= IDM_RECENT_BASE && id < IDM_RECENT_BASE + 10) {
    size_t i = (size_t)(id - IDM_RECENT_BASE);
    if (i < g_set.recent.size()) OpenDocument(g_set.recent[i]);
    return;
  }
  switch (id) {
    case IDM_OPEN: OpenDialog(); break;
    case IDM_RELOAD:
      if (!g_docPath.empty()) StartLoad(g_docPath, true, false);
      break;
    case IDM_SHOWFOLDER:
      if (!g_docPath.empty()) {
        std::wstring args = L"/select,\"" + g_docPath + L"\"";
        ShellExecuteW(g_hwnd, nullptr, L"explorer.exe", args.c_str(), nullptr, SW_SHOWNORMAL);
      }
      break;
    case IDM_PRINT:
      if (auto w16 = g_wv.as<ICoreWebView2_16>(IID_ICoreWebView2_16)) w16->ShowPrintUI(COREWEBVIEW2_PRINT_DIALOG_KIND_BROWSER);
      break;
    case IDM_REGISTER: if (!IsPackaged()) RegisterAssoc(); break;
    case IDM_UNREGISTER: if (!IsPackaged()) UnregisterAssoc(); break;
    case IDM_EXIT:
    case IDM_CLOSEWIN: PostMessageW(g_hwnd, WM_CLOSE, 0, 0); break;
    case IDM_FIND: ShowFind(true); break;
    case IDM_FINDNEXT: FindStep(true); break;
    case IDM_FINDPREV: FindStep(false); break;
    case IDM_TOC: ShowToc(); break;
    case IDM_FONT_INC: SetFont(g_set.fontPx + 1); break;
    case IDM_FONT_DEC: SetFont(g_set.fontPx - 1); break;
    case IDM_FONT_RESET: SetFont(16); break;
    case IDM_THEME_SYS: SetTheme(0); break;
    case IDM_THEME_LIGHT: SetTheme(1); break;
    case IDM_THEME_DARK: SetTheme(2); break;
    case IDM_BACK: OnBackKey(false); break;
    case IDM_RECENT_CLEAR:
      g_set.recent.clear();
      RebuildRecentMenu();
      SaveRecent();
      break;
    case IDM_ABOUT: {
      std::wstring msg = std::wstring(T(L"MD 뷰어 ", L"MD Viewer ")) + APP_VERSION +
                         T(L"\n\n빠르고 가벼운 무료 마크다운 뷰어. 광고·결제·데이터 수집 없음.\n\n",
                           L"\n\nA fast, free Markdown viewer. No ads, no payments, no data collection.\n\n") +
                         L"cmark-gfm " + W(CMARK_GFM_VERSION_STRING) + L" (BSD-2-Clause)\n" +
                         L"Microsoft Edge WebView2\n" + T(L"\n설정 폴더: ", L"\nData folder: ") + g_dataDir;
      MessageBoxW(g_hwnd, msg.c_str(), T(L"MD 뷰어 정보", L"About MD Viewer"), MB_ICONINFORMATION);
      break;
    }
  }
}

// ───────────────────────── 창 프로시저 ─────────────────────────
static LRESULT CALLBACK WndProc(HWND h, UINT m, WPARAM w, LPARAM l) {
  switch (m) {
    case WM_SIZE:
      Layout();
      return 0;
    case WM_CTLCOLORSTATIC:
      if ((HWND)l == g_failText) {
        bool dark = EffectiveDark();
        SetTextColor((HDC)w, dark ? RGB(230, 237, 243) : RGB(31, 35, 40));
        SetBkColor((HDC)w, dark ? RGB(13, 17, 23) : RGB(255, 255, 255));
        static HBRUSH light = CreateSolidBrush(RGB(255, 255, 255)), darkBr = CreateSolidBrush(RGB(13, 17, 23));
        return (LRESULT)(dark ? darkBr : light);
      }
      break;
    case WM_ERASEBKGND: {
      RECT rc;
      GetClientRect(h, &rc);
      HBRUSH br = CreateSolidBrush(EffectiveDark() ? RGB(13, 17, 23) : RGB(255, 255, 255));
      FillRect((HDC)w, &rc, br);
      DeleteObject(br);
      return 1;
    }
    case WM_COMMAND: {
      int id = LOWORD(w), code = HIWORD(w);
      if (id == IDC_FIND_EDIT) {
        if (code == EN_CHANGE) SetTimer(h, TIMER_FIND, 150, nullptr);
        return 0;
      }
      if (id == IDC_FIND_PREV) { FindStep(false); return 0; }
      if (id == IDC_FIND_NEXT) { FindStep(true); return 0; }
      if (id == IDC_FIND_CLOSE) { ShowFind(false); return 0; }
      if (id == IDC_WV_DOWNLOAD) {
        ShellExecuteW(h, L"open", kWv2Bootstrapper, nullptr, nullptr, SW_SHOWNORMAL);
        return 0;
      }
      if (id == IDC_WV_RETRY) { RetryWebView(); return 0; }
      OnCommand(id);
      return 0;
    }
    case WM_TIMER:
      if (w == TIMER_FIND) {
        KillTimer(h, TIMER_FIND);
        DoFind();
      } else if (w == TIMER_WATCH && !g_docPath.empty() && g_loadsInFlight == 0) {
        // 자동 새로고침: 수정 시각·크기가 바뀌면 스크롤 위치를 유지한 채 다시 그린다
        WIN32_FILE_ATTRIBUTE_DATA fa;
        if (GetFileAttributesExW(g_docPath.c_str(), GetFileExInfoStandard, &fa)) {
          ULONGLONG sz = ((ULONGLONG)fa.nFileSizeHigh << 32) | fa.nFileSizeLow;
          if (CompareFileTime(&fa.ftLastWriteTime, &g_docTime) != 0 || sz != g_docSize) {
            g_docTime = fa.ftLastWriteTime;
            g_docSize = sz;
            StartLoad(g_docPath, true, false);
          }
        }
      }
      return 0;
    case WM_APP_LOADED:
      OnLoaded((LoadResult *)l);
      return 0;
    case WM_DROPFILES: {
      wchar_t f[MAX_PATH * 4];
      if (DragQueryFileW((HDROP)w, 0, f, ARRAYSIZE(f))) OpenDocument(f);
      DragFinish((HDROP)w);
      return 0;
    }
    case WM_SETFOCUS:
      if (g_ctrl && !g_findVisible) g_ctrl->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
      return 0;
    case WM_MOVE:
    case WM_MOVING:
      if (g_ctrl) g_ctrl->NotifyParentWindowPositionChanged();
      break;
    case WM_DPICHANGED: {
      RECT *r = (RECT *)l;
      SetWindowPos(h, nullptr, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
      RecreateUiFont();
      Layout();
      return 0;
    }
    case WM_SETTINGCHANGE:
      if (l && !lstrcmpW((LPCWSTR)l, L"ImmersiveColorSet")) ApplyThemeNative();
      break;
    case WM_CLOSE:
      SaveSettings();
      DestroyWindow(h);
      return 0;
    case WM_DESTROY:
      if (g_ctrl) g_ctrl->Close();
      g_wv.reset();
      g_ctrl.reset();
      g_env.reset();
      PostQuitMessage(0);
      return 0;
  }
  return DefWindowProcW(h, m, w, l);
}

// ───────────────────────── 자가 진단 (MDViewer.exe --selftest) ─────────────────────────
// 실제 Windows에서 UI 없이 핵심 로직을 확인한다. 결과는 메시지 상자 + 데이터 폴더의 selftest.txt.
static int SelfTest() {
  std::wstring rep;
  int fails = 0;
  auto check = [&](bool ok, const wchar_t *name) {
    rep += (ok ? L"[OK]   " : L"[FAIL] ");
    rep += name;
    rep += L"\r\n";
    if (!ok) fails++;
  };
  check(!g_tpl.empty() && !g_css.empty() && !g_js.empty(), L"내장 리소스(template/css/js)");
  check(g_tpl.find("img-src 'self' ") != std::string::npos, L"CSP img-src 'self' 패치");
  std::string page = BuildPage("# 제목\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n<script>alert(1)</script>\n", HtmlAttrs());
  check(page.find("{{") == std::string::npos, L"자리표시자 모두 치환");
  check(page.find("<table>") != std::string::npos, L"GFM 표 렌더");
  check(page.find("<script>alert") == std::string::npos, L"tagfilter가 문서 <script> 무력화");
  std::string hp = BuildPage("<h1>HTML</h1><p>{{NONCE}}</p>", HtmlAttrs(), true);
  check(hp.find("<h1>HTML</h1><p>{{NONCE}}</p>") != std::string::npos, L"HTML 문서는 원문 그대로 CONTENT");
  check(mv_is_html_path("C:\\a\\B.HTM") && !mv_is_html_path("a.md"), L"HTML 확장자 판별");
  size_t n1 = page.find("nonce-"), n2 = page.find("nonce=\"");
  check(n1 != std::string::npos && n2 != std::string::npos && page.compare(n1 + 6, 32, page, n2 + 7, 32) == 0,
        L"nonce 2곳 일치");
  std::wstring u = PageUrlFor(L"C:\\문서 폴더\\a#b", 7), back;
  check(u == L"https://mdview.localhost/C/%EB%AC%B8%EC%84%9C%20%ED%8F%B4%EB%8D%94/a%23b/__mdview__.html?g=7", L"페이지 URL 인코딩");
  check(HostUrlToPath(L"https://mdview.localhost/C/%EB%AC%B8%EC%84%9C%20%ED%8F%B4%EB%8D%94/img/x.png", back) &&
            back == L"C:\\문서 폴더\\img\\x.png", L"URL → 경로");
  check(HostUrlToPath(L"https://mdview.localhost/UNC/srv/share/x.png", back) && back == L"\\\\srv\\share\\x.png", L"UNC 경로");
  check(!HostUrlToPath(L"https://evil.com/C/x.png", back), L"다른 호스트 거부");
  check(IsPageUrl(L"https://mdview.localhost/C/d/__mdview__.html?g=3") && !IsPageUrl(L"https://mdview.localhost/C/d/a.png"),
        L"페이지 URL 판별");
  check(ToUtf8(std::string("\xEF\xBB\xBF#a")) == "#a", L"UTF-8 BOM 제거");
  check(ToUtf8(std::string("\xFF\xFE#\0a\0", 6)) == "#a", L"UTF-16LE 변환");
  if (GetACP() == 949) check(ToUtf8(std::string("\xC7\xD1\xB1\xDB")) == "\xED\x95\x9C\xEA\xB8\x80", L"CP949(한글) 변환");
  std::wstring dll, ver;
  bool rt = Wv2FindRuntime(g_exeDir, &dll, &ver);
  check(rt, L"WebView2 런타임 찾기");
  rep += L"\r\nWebView2: " + (rt ? ver + L"\r\n  " + dll : std::wstring(L"없음")) + L"\r\n";
  rep += L"데이터 폴더: " + g_dataDir + L"\r\n";
  rep += L"실행 형태: " + (IsPackaged() ? L"MSIX 패키지 (" + g_packageFamily + L")" : std::wstring(L"포터블 exe")) + L"\r\n";
  std::wstring out = g_dataDir + L"\\selftest.txt";
  HANDLE h = CreateFileW(out.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr);
  if (h != INVALID_HANDLE_VALUE) {
    std::string u8 = "\xEF\xBB\xBF" + U8(rep);
    DWORD wr;
    WriteFile(h, u8.data(), (DWORD)u8.size(), &wr, nullptr);
    CloseHandle(h);
  }
  MessageBoxW(nullptr, rep.c_str(), fails ? L"MD 뷰어 자가 진단: 실패 있음" : L"MD 뷰어 자가 진단: 모두 통과",
              fails ? MB_ICONWARNING : MB_ICONINFORMATION);
  return fails ? 1 : 0;
}

// ───────────────────────── 진입점 ─────────────────────────
int WINAPI WinMain(HINSTANCE inst, HINSTANCE, LPSTR, int show) {
  g_inst = inst;
  g_ko = PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_KOREAN;
  CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  INITCOMMONCONTROLSEX icc = {sizeof icc, ICC_STANDARD_CLASSES};
  InitCommonControlsEx(&icc);

  InitPaths();
  LoadSettings();
  LoadWebAssets();

  // 명령줄 첫 번째 인자 = 열 파일 ("연결 프로그램", 파일을 exe에 끌어다 놓기)
  std::wstring argFile;
  bool selftest = false;
  int argc = 0;
  LPWSTR *argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  for (int i = 1; argv && i < argc; i++) {
    if (!lstrcmpiW(argv[i], L"--selftest")) { selftest = true; continue; }
    if (argv[i][0] == L'-' && argv[i][1] == L'-') continue;
    argFile = argv[i];
    break;
  }
  if (argv) LocalFree(argv);
  if (selftest) return SelfTest();

  WNDCLASSEXW wc = {sizeof wc};
  wc.lpfnWndProc = WndProc;
  wc.hInstance = inst;
  wc.hIcon = LoadIconW(inst, MAKEINTRESOURCEW(IDI_APP));
  wc.hIconSm = (HICON)LoadImageW(inst, MAKEINTRESOURCEW(IDI_APP), IMAGE_ICON, GetSystemMetrics(SM_CXSMICON),
                                 GetSystemMetrics(SM_CYSMICON), 0);
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.lpszClassName = L"MDViewerWindow";
  RegisterClassExW(&wc);
  BuildMenu();

  int x = CW_USEDEFAULT, y = CW_USEDEFAULT, cw = CW_USEDEFAULT, ch = CW_USEDEFAULT;
  if (g_set.rc.right > g_set.rc.left) {
    x = g_set.rc.left;
    y = g_set.rc.top;
    cw = g_set.rc.right - g_set.rc.left;
    ch = g_set.rc.bottom - g_set.rc.top;
  }
  g_hwnd = CreateWindowExW(0, wc.lpszClassName, T(L"MD 뷰어", L"MD Viewer"), WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, x, y,
                           cw, ch, nullptr, g_menu, inst, nullptr);
  if (!g_hwnd) return 1;
  if (cw == CW_USEDEFAULT) {
    // 첫 실행: 화면에 맞춰 읽기 좋은 크기
    RECT wa;
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &wa, 0);
    int W_ = std::min<int>(MulDiv(980, Dpi(), 96), wa.right - wa.left);
    int H_ = std::min<int>(MulDiv(1000, Dpi(), 96), wa.bottom - wa.top);
    SetWindowPos(g_hwnd, nullptr, wa.left + (wa.right - wa.left - W_) / 2, wa.top + (wa.bottom - wa.top - H_) / 2, W_, H_,
                 SWP_NOZORDER);
  }
  // 속도: 파일 읽기·파싱(작업 스레드)과 WebView2 환경 생성(별도 프로세스)을 동시에 시작한다.
  CreateFindBar();  // UI 글꼴도 여기서 준비(WebView2 실패 안내가 즉시 뜰 수 있음)
  if (!argFile.empty()) StartLoad(argFile, false, false);
  StartWebView();

  DragAcceptFiles(g_hwnd, TRUE);
  ApplyThemeNative();
  ShowWindow(g_hwnd, g_set.maximized ? SW_SHOWMAXIMIZED : show);
  UpdateWindow(g_hwnd);
  SetTimer(g_hwnd, TIMER_WATCH, 800, nullptr);

  MSG msg;
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    if (TranslateAcceleratorW(g_hwnd, g_accel, &msg)) continue;
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }
  CoUninitialize();
  return 0;
}
