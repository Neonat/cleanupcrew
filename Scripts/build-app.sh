#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$ROOT"
if [[ $# -gt 1 || ${1:-} == -* ]]; then
    echo "Usage: Scripts/build-app.sh [local-output-directory]" >&2
    exit 2
fi
OUT="${1:-$ROOT/dist}"
[[ ! -L "$OUT" ]] || { echo "Choose an output directory without a symbolic link." >&2; exit 1; }
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd -P)"
STAGE="$(mktemp -d "$OUT/build.XXXXXX")"
APP="$STAGE/cleanupcrew.app"
BINARY="$APP/Contents/MacOS/cleanupcrew"
export CLANG_MODULE_CACHE_PATH="$STAGE/module-cache"

# Start with a fresh executable and an empty bundle. Never package a previous build or a local profile.
swift build -c release --product cleanupcrew --scratch-path "$STAGE/work" --cache-path "$STAGE/cache" \
    --disable-local-rpath -Xswiftc -debug-prefix-map -Xswiftc "$ROOT=."

umask 022
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun strip -S -x -o "$BINARY" "$STAGE/work/release/cleanupcrew"
chmod 755 "$BINARY"
# Some SwiftPM versions add a build-machine-only Xcode path to the Mach-O load commands.
# Edit only the new, stripped copy before signing. Keep the original build output untouched.
paths="$(otool -l "$BINARY" | awk '$1=="cmd" && $2=="LC_RPATH" {r=1} r && $1=="path" {
    sub(/^[[:space:]]*path /, ""); sub(/ \(offset [0-9]+\)$/, ""); print; r=0
}')"
while IFS= read -r entry; do
    case "$entry" in
        */Toolchains/*.xctoolchain/usr/lib/swift*/macosx) xcrun install_name_tool -delete_rpath "$entry" "$BINARY" ;;
    esac
done <<< "$paths"
install -m 644 LICENSE "$APP/Contents/Resources/LICENSE"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>cleanupcrew</string>
  <key>CFBundleIdentifier</key>
  <string>local.cleanupcrew</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>cleanupcrew</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.1.1</string>
  <key>CFBundleVersion</key>
  <string>3</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSDownloadsFolderUsageDescription</key>
  <string>Preview files, save reports and move the files you approve in Downloads.</string>
  <key>NSDocumentsFolderUsageDescription</key>
  <string>Preview, report on and organize the folder you choose in Documents.</string>
  <key>NSDesktopFolderUsageDescription</key>
  <string>Preview, report on and organize the folder you choose on the Desktop.</string>
  <key>NSHumanReadableCopyright</key>
  <string>Copyright © 2026 Nat. MIT license.</string>
</dict>
</plist>
PLIST

codesign --force --sign - --options runtime --timestamp=none "$APP"
"$ROOT/Scripts/verify-app.sh" --local "$APP"
DESTINATION="$OUT/cleanupcrew.app"
if [[ -e "$DESTINATION" || -L "$DESTINATION" ]]; then
    mv "$DESTINATION" "$STAGE/previous.app"
fi
mv "$APP" "$DESTINATION"
echo "Local use only — $DESTINATION"
