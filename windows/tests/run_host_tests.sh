#!/bin/bash
# 맥(호스트)에서 Windows 앱의 비UI 로직(cmark-gfm + mdview + 페이지 조립 + 링크 분류)을 검증한다.
# core/build/mdview_cli 출력과 바이트 단위로 비교한다.
set -euo pipefail
shopt -s nullglob
HERE="$(cd "$(dirname "$0")" && pwd)"
WIN="$(cd "$HERE/.." && pwd)"
CORE="$(cd "$WIN/../core" && pwd)"
OUT="$WIN/build/host-test"
mkdir -p "$OUT/obj" "$OUT/pages" "$OUT/cli"

CMARK_SRC=$(ls "$CORE"/cmark-gfm/src/*.c | grep -v '/main.c$')
EXT_SRC=$(ls "$CORE"/cmark-gfm/extensions/*.c)
CFLAGS=(-O2 -std=c99 -w -DCMARK_GFM_STATIC_DEFINE -DCMARK_GFM_EXTENSIONS_STATIC_DEFINE
  -I"$WIN/src/compat" -I"$WIN/src/gen" -I"$CORE/cmark-gfm/src" -I"$CORE/cmark-gfm/extensions"
  -I"$CORE/mdview" -I"$WIN/src")

cc "${CFLAGS[@]}" -o "$OUT/test_page" $CMARK_SRC $EXT_SRC "$CORE/mdview/mdview.c" "$WIN/src/page.c" "$HERE/test_page.c"

SAMPLES=("$CORE"/samples/*.md "$CORE"/samples/*.html "$CORE"/samples/*.htm)
"$OUT/test_page" "$CORE/web" "$OUT/pages" "${SAMPLES[@]}"

if [ -x "$CORE/build/mdview_cli" ]; then
  status=0
  for s in "${SAMPLES[@]}"; do
    b="$(basename "$s")"
    "$CORE/build/mdview_cli" "$CORE/web" "$s" "$OUT/cli/$b.html" >/dev/null
    if cmp -s "$OUT/cli/$b.html" "$OUT/pages/$b.html"; then
      echo "SAME as mdview_cli: $b"
    else
      echo "DIFF vs mdview_cli: $b"; status=1
    fi
  done
  exit $status
else
  echo "core/build/mdview_cli 없음: 비교 생략"
fi
