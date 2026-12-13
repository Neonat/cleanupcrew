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
export CLANG_MODULE_CACHE_PATH="$STAGE/module-cache"

# Start with a fresh executable and an empty bundle. Never package a previous build or a local profile.
swift build -c release --product cleanupcrew --scratch-path "$STAGE/work" --cache-path "$STAGE/cache" \
    --disable-local-rpath -Xswiftc -debug-prefix-map -Xswiftc "$ROOT=."

"$ROOT/Scripts/bundle-app.sh" "$STAGE/work/release/cleanupcrew" "$APP"
DESTINATION="$OUT/cleanupcrew.app"
if [[ -e "$DESTINATION" || -L "$DESTINATION" ]]; then
    mv "$DESTINATION" "$STAGE/previous.app"
fi
mv "$APP" "$DESTINATION"
echo "Local use only — $DESTINATION"
