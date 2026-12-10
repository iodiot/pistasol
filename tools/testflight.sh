#!/bin/bash
# Archives Pista Sol and uploads it to App Store Connect, where it appears in TestFlight.
#
#   tools/testflight.sh            archive and export an .ipa into build-store/
#   tools/testflight.sh --upload   archive and upload
#
# Raise CURRENT_PROJECT_VERSION in the project first: App Store Connect takes each build number once.
set -euo pipefail

cd "$(dirname "$0")/.."
UPLOAD=0
[[ "${1:-}" == "--upload" ]] && UPLOAD=1

setting() { awk -F' = |;' -v key="$1" '$1 ~ key {print $2; exit}' app/PistaSol.xcodeproj/project.pbxproj; }
NAME="PistaSol-$(setting MARKETING_VERSION)-$(setting CURRENT_PROJECT_VERSION)"
OUT=build-store
ARCHIVE="$OUT/$NAME.xcarchive"

if [[ "$UPLOAD" == 1 && -n "$(git status --porcelain)" ]]; then
  echo "Commit your changes before uploading, so the build matches a commit." >&2
  exit 1
fi
mkdir -p "$OUT"
rm -rf "$ARCHIVE" "${OUT:?}/$NAME"

echo "Archiving $NAME"
xcodebuild -project app/PistaSol.xcodeproj -scheme PistaSol -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath "$OUT/derived" \
  -archivePath "$ARCHIVE" -allowProvisioningUpdates archive > "$OUT/$NAME-archive.log" 2>&1 || {
    grep -E "error:" "$OUT/$NAME-archive.log" | sort -u >&2
    exit 1
  }

# The shipped app must not carry local directory paths.
if grep -raq -E "/Users/[^/]+/" "$ARCHIVE/Products"; then
  echo "The archived app contains a local user path:" >&2
  grep -rao -E "/Users/[^/]+/[[:print:]]{0,80}" "$ARCHIVE/Products" | sort -u | head >&2
  exit 1
fi

OPTIONS="$OUT/$NAME-ExportOptions.plist"
cp release/app-store/ExportOptions.plist "$OPTIONS"
[[ "$UPLOAD" == 1 ]] && /usr/libexec/PlistBuddy -c "Set :destination upload" "$OPTIONS"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/$NAME" \
  -exportOptionsPlist "$OPTIONS" -allowProvisioningUpdates 2>&1 | grep -vE "^$|IDEDistribution" | tail -8
