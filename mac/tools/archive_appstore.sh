#!/bin/sh
# Mac App Store 아카이브 + App Store Connect 업로드.
# 사용: TEAM_ID=XXXXXXXXXX sh tools/archive_appstore.sh [export|upload]   (mac/ 에서, Xcode에 Apple 계정 로그인 필요)
# 팀 ID 는 파일에 적지 않고 환경 변수로만 넘긴다.
set -eu
cd "$(dirname "$0")/.."
: "${TEAM_ID:?TEAM_ID 환경 변수가 필요합니다}"
MODE="${1:-upload}"
xcodegen generate --quiet
ARCHIVE=build/MDViewerMac.xcarchive
[ -e "$ARCHIVE" ] && find "$ARCHIVE" -delete
xcodebuild -project MDViewerMac.xcodeproj -scheme MDViewerMac -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData-store \
  -archivePath "$ARCHIVE" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Automatic \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO archive 2>&1 | tee build/archive.log | grep -E "error:|warning:|ARCHIVE (SUCCEEDED|FAILED)"
OPTS=build/ExportOptions-$MODE.plist
DEST=upload; [ "$MODE" = export ] && DEST=export
cat > "$OPTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$DEST</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>uploadSymbols</key><true/>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath build/export-$MODE \
  -exportOptionsPlist "$OPTS" -allowProvisioningUpdates 2>&1 | tee build/export-$MODE.log | grep -vE "^\s*$" | tail -25
