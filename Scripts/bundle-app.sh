#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

# Both Homebrew and the local build use this exact bundle layout and signing policy.
if [[ $# != 2 || ! -f "$1" || -L "$1" || "$2" != */cleanupcrew.app ]]; then
    echo "Usage: Scripts/bundle-app.sh executable new-directory/cleanupcrew.app" >&2
    exit 2
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
APP="$2"
BINARY="$APP/Contents/MacOS/cleanupcrew"
umask 022
mkdir "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun strip -S -x -o "$BINARY" "$1"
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
install -m 644 "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"
install -m 644 "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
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
  <key>CFBundleIconFile</key>
  <string>AppIcon.icns</string>
  <key>CFBundleIdentifier</key>
  <string>local.cleanupcrew</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>cleanupcrew</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.2.0</string>
  <key>CFBundleVersion</key>
  <string>5</string>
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
