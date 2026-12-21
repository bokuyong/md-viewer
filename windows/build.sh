#!/bin/bash
# MD 뷰어 Windows 빌드 (맥/리눅스에서 크로스 컴파일). 결과: dist/MDViewer.exe (x64), dist/MDViewer-arm64.exe
# 필요: zig (brew install zig). 사용법: ./build.sh [x64|arm64|all] (기본 all)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$(cd "$HERE/../core" && pwd)"
ZIG="${ZIG:-zig}"
WHAT="${1:-all}"
command -v "$ZIG" >/dev/null || { echo "zig가 필요합니다: brew install zig"; exit 1; }

STAGE="$HERE/build/stage"
mkdir -p "$STAGE/web" "$HERE/dist"
cp "$HERE/res/app.rc" "$HERE/res/app.manifest" "$HERE/res/app.ico" "$HERE/src/resource.h" "$STAGE/"
cp "$CORE/web/template.html" "$CORE/web/viewer.css" "$CORE/web/viewer.js" "$STAGE/web/"

CMARK_SRC=$(ls "$CORE"/cmark-gfm/src/*.c | grep -v '/main.c$')
EXT_SRC=$(ls "$CORE"/cmark-gfm/extensions/*.c)
INC=(-I"$HERE/src/compat" -I"$HERE/src/gen" -I"$CORE/cmark-gfm/src" -I"$CORE/cmark-gfm/extensions"
     -I"$CORE/mdview" -I"$HERE/src" -I"$HERE/third_party/webview2/include")
DEFS=(-DNDEBUG -DCMARK_GFM_STATIC_DEFINE -DCMARK_GFM_EXTENSIONS_STATIC_DEFINE)
OPT=(-O2 -ffunction-sections -fdata-sections)
LIBS=(-luser32 -lgdi32 -lshell32 -lole32 -loleaut32 -lshlwapi -lcomdlg32 -lcomctl32 -ladvapi32 -ldwmapi -lbcrypt -luuid)

build_arch() {
  local arch="$1" triple out
  case "$arch" in
    x64) triple=x86_64-windows-gnu; out="$HERE/dist/MDViewer.exe" ;;
    arm64) triple=aarch64-windows-gnu; out="$HERE/dist/MDViewer-arm64.exe" ;;
    *) echo "unknown arch $arch"; exit 1 ;;
  esac
  local obj="$HERE/build/$arch"
  mkdir -p "$obj"
  echo "== $arch ($triple)"
  # 리소스
  (cd "$STAGE" && "$ZIG" rc /nologo /c 65001 /i "$STAGE" /fo "$obj/app.res" app.rc)
  # C (cmark-gfm + mdview + page) — 병렬 컴파일
  local objs=() pids=()
  for f in $CMARK_SRC $EXT_SRC "$CORE/mdview/mdview.c" "$HERE/src/page.c"; do
    local o="$obj/$(basename "$(dirname "$f")")_$(basename "${f%.c}").o"
    objs+=("$o")
    "$ZIG" cc -target "$triple" -std=c99 -w "${OPT[@]}" "${DEFS[@]}" "${INC[@]}" -c "$f" -o "$o" &
    pids+=($!)
  done
  for f in "$HERE/src/main.cpp" "$HERE/src/wv2loader.cpp"; do
    local o="$obj/$(basename "${f%.cpp}").o"
    objs+=("$o")
    "$ZIG" c++ -target "$triple" -std=c++17 -fno-exceptions -fno-rtti -Wall -Wno-unknown-pragmas \
      -Wno-missing-braces -Wno-unused-function "${OPT[@]}" "${DEFS[@]}" "${INC[@]}" -c "$f" -o "$o" &
    pids+=($!)
  done
  for p in "${pids[@]}"; do wait "$p"; done
  "$ZIG" c++ -target "$triple" -o "$out" "${objs[@]}" "$obj/app.res" "${LIBS[@]}" \
    -Wl,--subsystem,windows -Wl,--gc-sections -s -static
  ls -l "$out"
}

case "$WHAT" in
  x64|arm64) build_arch "$WHAT" ;;
  all) build_arch x64; build_arch arm64 ;;
  *) echo "usage: $0 [x64|arm64|all]"; exit 1 ;;
esac
