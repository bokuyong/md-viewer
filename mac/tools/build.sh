#!/bin/sh
# 맥 앱 Release 유니버설 빌드 → 서명 → dist/MD 뷰어.app + zip
# 사용: sh tools/build.sh   (mac/ 에서)
set -eu
cd "$(dirname "$0")/.."
IDENTITY="${IDENTITY:-Apple Development}"   # 배포용: IDENTITY="Developer ID Application: ..." 로 바꾼 뒤 공증 필요
xcodegen generate --quiet
xcodebuild -project MDViewerMac.xcodeproj -scheme MDViewerMac -configuration Release \
  -derivedDataPath build/DerivedData -destination 'generic/platform=macOS' \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM="${TEAM_ID:-}" OTHER_SWIFT_FLAGS='$(inherited) -DMDVIEW_DIAG' build -quiet
SRC="build/DerivedData/Build/Products/Release/MDViewer.app"
APP="dist/MD 뷰어.app"
mkdir -p dist
[ -e "$APP" ] && find "$APP" -delete
ditto --noextattr --norsrc "$SRC" "$APP"
xattr -cr "$APP"
codesign --force --timestamp=none --options runtime \
  --entitlements MDViewerMac/Resources/MDViewerMac.entitlements \
  --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
ZIP="dist/MD-Viewer-mac.zip"
[ -e "$ZIP" ] && find "$ZIP" -delete
ditto -c -k --keepParent "$APP" "$ZIP"
lipo -info "$APP/Contents/MacOS/MDViewer"
du -sh "$APP" "$ZIP"
