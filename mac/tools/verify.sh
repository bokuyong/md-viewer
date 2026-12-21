#!/bin/sh
# 검증: 샘플을 열고 창을 캡처, 타이밍/자동검증 로그를 verification/ 에 남긴다.  (mac/ 에서 sh tools/verify.sh)
set -u
cd "$(dirname "$0")/.."
APP="$PWD/dist/MD 뷰어.app"
OUT=verification
S=../core/samples
mkdir -p $OUT
swiftc -O tools/winid.swift -o build/winid 2>/dev/null || true
win() { build/winid "$(pgrep -f 'app/Contents/MacOS/MDViewer' | head -1)" | head -1 | cut -d' ' -f1; }
shot() { W=$(win); [ -n "$W" ] && screencapture -x -o -l "$W" "$OUT/$1.png" && echo "captured $1"; }
quit() { osascript -e 'tell application id "com.harrycode.mdviewer.mac" to quit' >/dev/null 2>&1; sleep 1; pkill -f 'app/Contents/MacOS/MDViewer'; sleep 0.5; }
START=$(date '+%Y-%m-%d %H:%M:%S')

quit
open -a "$APP" "$S/01_표.md" --args -MDViewAutotest YES; sleep 2.2; shot 01_표_modal; sleep 3.5; shot 01_표; quit
open -a "$APP" "$S/02_base64.md" --args -MDViewAutotest YES; sleep 2.5; shot 02_base64; quit
open -a "$APP" "$S/03_보안.md" --args -MDViewAutotest YES; sleep 2.5; shot 03_보안; quit
open -a "$APP" "$S/04_대용량.md"; sleep 2.5; shot 04_대용량; quit
open -a "$APP" "$S/05_html문서.html" --args -MDViewAutotest YES; sleep 2.5; shot 05_html문서_modal; sleep 4; shot 05_html문서; quit

# 파일 변경 자동 다시 불러오기: 사본을 열어 두고 내용을 바꾼다(편집기식 원자적 저장 포함)
T=$OUT/reload_test.md
printf '# 자동 새로고침 테스트\n\n처음 내용\n' > $T
open -a "$APP" "$T" --args -MDViewAutotest YES; sleep 2.5; shot reload_1_before
printf '# 자동 새로고침 테스트\n\n**바뀐 내용 1** (직접 쓰기)\n' > $T; sleep 1.5; shot reload_2_write
printf '# 자동 새로고침 테스트\n\n**바뀐 내용 2** (원자적 저장: 임시 파일 → 이름 바꾸기)\n\n| a | b |\n|---|---|\n| 1 | 2 |\n' > $OUT/.tmp_reload && python3 -c "import os;os.replace('$OUT/.tmp_reload','$T')"; sleep 1.5; shot reload_3_atomic
quit

# HTML 파일도 자동 다시 불러오기
H=$OUT/reload_test.html
printf '<h1>HTML 새로고침</h1><p>처음</p>' > $H
open -a "$APP" "$H" --args -MDViewAutotest YES; sleep 2.5
printf '<h1>HTML 새로고침</h1><p style="color:#c00"><b>바뀐 HTML</b></p>' > $H; sleep 1.5; shot reload_4_html
quit

/usr/bin/log show --start "$START" --predicate 'subsystem == "com.harrycode.mdviewer.mac"' --style compact | cut -c1-23,80- > $OUT/timings.log
cat $OUT/timings.log
