#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p .build/cache .build/module-cache dist

export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/module-cache"
export SWIFTPM_CACHE_PATH="$ROOT_DIR/.build/cache"

swift build -c release --disable-sandbox --cache-path "$ROOT_DIR/.build/cache"

BUILD_DIR="$(mktemp -d "$ROOT_DIR/dist/build.XXXXXX")"
APP_DIR="$BUILD_DIR/cleanupcrew.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

xcrun strip -S -x -o "$MACOS_DIR/cleanupcrew" "$ROOT_DIR/.build/release/cleanupcrew"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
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
  <string>1.1</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHumanReadableCopyright</key>
  <string>Built locally for personal Downloads cleanup.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP_DIR"
codesign --verify --strict "$APP_DIR"

DESTINATION="$ROOT_DIR/dist/cleanupcrew.app"
if [[ -e "$DESTINATION" ]]; then
  mv "$DESTINATION" "$BUILD_DIR/previous.app"
fi
mv "$APP_DIR" "$DESTINATION"
echo "Built $DESTINATION"
