#!/bin/bash
# Microsoft Store 업로드용 MSIX(x64, arm64)를 맥에서 만든다. 서명은 스토어가 한다(업로드용은 미서명이 정상).
#
# 사용법 (Partner Center → 앱 → 제품 관리 → 제품 ID 화면의 값을 그대로):
#   IDENTITY_NAME="12345HarryCode.MDViewer" \
#   PUBLISHER="CN=XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX" \
#   PUBLISHER_DISPLAY_NAME="해리코드" \
#   VERSION=1.0.0.0 bash windows/store/make_msix.sh
# 값을 안 주면 자리표시자(PLACEHOLDER)로 만든다 → 그 패키지는 스토어에 올리면 거절된다(형식 점검용).
#
# 필요: zig(../build.sh), python3+Pillow(자산), makemsix(Microsoft msix-packaging SDK, --pack 빌드).
#   makemsix가 없으면 MAKEMSIX=/경로/makemsix 로 지정하거나, 아래 "makemsix 빌드" 안내대로 한 번 빌드한다:
#   git clone --depth 1 https://github.com/microsoft/msix-packaging.git && cd msix-packaging &&
#   brew install cmake && ./makemac.sh --pack -arch arm64 --skip-samples --skip-tests
#   → .vs/bin/makemsix, .vs/lib/libmsix.dylib 를 windows/build/makemsix/{bin,lib}/ 에 복사
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
WIN="$(cd "$HERE/.." && pwd)"
IDENTITY_NAME="${IDENTITY_NAME:-HarryCode.MDViewer}"
PUBLISHER="${PUBLISHER:-CN=PLACEHOLDER-FROM-PARTNER-CENTER}"
PUBLISHER_DISPLAY_NAME="${PUBLISHER_DISPLAY_NAME:-HarryCode}"
VERSION="${VERSION:-1.0.0.0}"
MAKEMSIX="${MAKEMSIX:-$WIN/build/makemsix/bin/makemsix}"
[ -x "$MAKEMSIX" ] || { echo "makemsix 없음: $MAKEMSIX (스크립트 머리말 참고)"; exit 1; }
case "$VERSION" in *.0) ;; *) echo "스토어 규칙: VERSION 마지막 자리는 0이어야 함 ($VERSION)"; exit 1 ;; esac
if [[ "$PUBLISHER" == *PLACEHOLDER* ]]; then echo "⚠️  PUBLISHER가 자리표시자입니다. 스토어 업로드용이 아닙니다."; fi

xml_escape() { python3 -c 'import sys,html;print(html.escape(sys.argv[1],quote=True))' "$1"; }

bash "$WIN/build.sh" all
python3 "$HERE/make_assets.py" >/dev/null
OUT="$WIN/dist/store"
mkdir -p "$OUT"

for arch in x64 arm64; do
  exe="$WIN/dist/MDViewer.exe"; [ "$arch" = arm64 ] && exe="$WIN/dist/MDViewer-arm64.exe"
  stage="$WIN/build/msix/$arch"
  mkdir -p "$stage/Assets"
  cp "$exe" "$stage/MDViewer.exe"
  cp "$HERE"/Assets/*.png "$stage/Assets/"
  python3 - "$HERE/AppxManifest.template.xml" "$stage/AppxManifest.xml" \
    "$(xml_escape "$IDENTITY_NAME")" "$(xml_escape "$PUBLISHER")" "$(xml_escape "$PUBLISHER_DISPLAY_NAME")" "$VERSION" "$arch" <<'PY'
import sys
src, dst, name, pub, pubname, ver, arch = sys.argv[1:]
s = open(src, encoding='utf-8').read()
for k, v in {'@IDENTITY_NAME@': name, '@PUBLISHER@': pub, '@PUBLISHER_DISPLAY_NAME@': pubname, '@VERSION@': ver, '@ARCH@': arch}.items():
    s = s.replace(k, v)
assert not any(k in s for k in ('@IDENTITY_NAME@', '@PUBLISHER@', '@VERSION@', '@ARCH@')), 'unfilled placeholder'
open(dst, 'w', encoding='utf-8').write(s)
PY
  pkg="$OUT/MDViewer_${VERSION}_${arch}.msix"
  DYLD_LIBRARY_PATH="$(dirname "$MAKEMSIX")/../lib" "$MAKEMSIX" pack -d "$stage" -p "$pkg" >/dev/null
  ls -l "$pkg"
done

# 검증: makemsix unpack으로 블록맵 해시·매니페스트 스키마를 다시 읽어 본다(서명 검사는 건너뜀: 스토어가 서명).
for arch in x64 arm64; do
  chk="$WIN/build/msix/verify_$arch"
  mkdir -p "$chk"
  DYLD_LIBRARY_PATH="$(dirname "$MAKEMSIX")/../lib" "$MAKEMSIX" unpack -p "$OUT/MDViewer_${VERSION}_${arch}.msix" -d "$chk" -ss >/dev/null
  cmp -s "$chk/MDViewer.exe" "$WIN/build/msix/$arch/MDViewer.exe" && echo "verify OK: $arch"
done
# .msixbundle은 만들지 않는다: makemsix(맥)는 참조형(flat) 번들만 지원하고 스토어는 받지 않는다.
# Partner Center 패키지 화면에 x64, arm64 .msix 두 개를 함께 올리면 된다.
echo "업로드: Partner Center → 패키지 → $OUT/MDViewer_${VERSION}_x64.msix, MDViewer_${VERSION}_arm64.msix"
