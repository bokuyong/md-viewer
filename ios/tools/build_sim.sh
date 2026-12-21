#!/bin/sh
# 시뮬레이터용 빌드. 사용: sh ios/tools/build_sim.sh [Debug|Release] [simulator-udid]
set -e
cd "$(dirname "$0")/.."
CONF=${1:-Debug}
DEST=${2:+id=$2}
DEST=${DEST:-"name=iPhone 17 Pro Max"}
python3 tools/gen_xcodeproj.py
xcodebuild -project MDViewer.xcodeproj -scheme MDViewer -configuration "$CONF" \
  -destination "platform=iOS Simulator,$DEST" -derivedDataPath build/DerivedData build | grep -E "error:|warning: .*\.swift|BUILD (SUCCEEDED|FAILED)"
echo "app: $(pwd)/build/DerivedData/Build/Products/$CONF-iphonesimulator/MDViewer.app"
