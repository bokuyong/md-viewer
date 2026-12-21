#!/bin/sh
# Mac App Store 스크린샷(2880x1800) 촬영: 진단 빌드(dist/)를 1440x900pt 창으로 띄워 캡처(레티나 2배) → 알파 제거.
# 사용: sh tools/store_shots.sh   (mac/ 에서, 2배 배율 모니터 필요)
set -u
cd "$(dirname "$0")/.."
APP="$PWD/dist/MD 뷰어.app"
OUT=../store/mac/screenshots; mkdir -p $OUT build/raw
D=../store/ios/screenshot_docs; M=verification/store_docs
win() { build/winid "$(pgrep -f 'app/Contents/MacOS/MDViewer' | head -1)" | head -1 | cut -d' ' -f1; }
quit() { osascript -e 'tell application id "com.harrycode.mdviewer" to quit' >/dev/null 2>&1; sleep 1; pkill -f 'app/Contents/MacOS/MDViewer'; sleep 0.5; }
shot() { W=$(win); screencapture -x -o -l "$W" "build/raw/$1.png" && build/flatten "build/raw/$1.png" "$OUT/$1.png" && sips -g pixelWidth -g pixelHeight "$OUT/$1.png" | tail -2 | tr '\n' ' ' && echo " $1"; }
run() { theme=$1; shift; open -a "$APP" "$@" --args -MDViewWindowSize 1440x900 -theme "$theme" -fontSize 16 -sidebarVisible YES; sleep 3
  osascript -e 'tell application id "com.harrycode.mdviewer" to activate' >/dev/null 2>&1; sleep 0.5; }

quit
run light "$D/2027_정부지원사업_비교.md"; shot mac_01_표_크게보기; quit
run light "$M/신규_서비스_기획서.md"; shot mac_02_목차; quit
run light "$D/서비스_견적서.html"; shot mac_03_HTML문서; quit
cp ../store/ios/screenshot_docs/주간_회의록.md $M/주간_회의록.md
run light "$M/주간_회의록.md"
printf '| **맥 버전 출시** | 개발 | **오늘 ✅** |\n' >> $M/주간_회의록.md; sleep 0.8; shot mac_04_자동새로고침; quit
run dark "$D/상반기_실적_보고.md"; shot mac_05_다크모드; quit
