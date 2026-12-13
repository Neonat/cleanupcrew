#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C

fail() { echo "Verification failed — $*" >&2; exit 1; }

MODE="${1:-}"
APP="${2:-}"
TEAM="${3:-}"
case "$MODE" in
    --local) [[ $# == 2 ]] || fail "Expected a local app path." ;;
    --signed|--release) [[ $# == 3 && "$TEAM" =~ ^[A-Z0-9]{10}$ ]] || fail "Expected an app path and Apple team ID." ;;
    *) fail "Use --local APP, --signed APP TEAM_ID or --release APP TEAM_ID." ;;
esac

[[ -d "$APP" && ! -L "$APP" ]] || fail "Expected an app bundle."
cd "$APP"
APP="$PWD"
BIN=Contents/MacOS/cleanupcrew
INFO=Contents/Info.plist
ICON=Contents/Resources/AppIcon.icns
for item in "$BIN" "$INFO" "$ICON" Contents/Resources/LICENSE Contents/_CodeSignature/CodeResources; do
    [[ -f "$item" && ! -L "$item" ]] || fail "Missing regular file $item."
done
[[ -x "$BIN" ]] || fail "The app is missing an executable."
# Stapling adds Contents/CodeResources alongside the code signature.
unexpected="$(find . \( -type l -o \( ! -type d ! -type f \) \) -print)"
[[ -z "$unexpected" ]] || fail "Found links or special files."
unexpected="$(find . ! -path . ! -path ./Contents ! -path ./Contents/MacOS ! -path "./$BIN" \
    ! -path "./$INFO" ! -path ./Contents/Resources ! -path "./$ICON" ! -path ./Contents/Resources/LICENSE \
    ! -path ./Contents/_CodeSignature ! -path ./Contents/_CodeSignature/CodeResources \
    ! -path ./Contents/CodeResources -print)"
[[ -z "$unexpected" ]] || fail "Bundle has unexpected contents."
if [[ "$MODE" != --release && -e Contents/CodeResources ]]; then fail "Unexpected ticket in the staging bundle."; fi

plutil -lint "$INFO"
[[ "$(plutil -extract CFBundleIconFile raw "$INFO")" == "${ICON##*/}" ]] || fail "Unexpected bundle icon."
[[ "$(plutil -extract CFBundleIdentifier raw "$INFO")" == local.cleanupcrew ]] || fail "Unexpected bundle ID."
[[ "$(plutil -extract CFBundleExecutable raw "$INFO")" == cleanupcrew ]] || fail "Unexpected executable."
[[ "$(plutil -extract LSMinimumSystemVersion raw "$INFO")" == 14.0 ]] || fail "Unexpected minimum macOS version."
codesign --verify --all-architectures --strict --verbose=2 "$APP"
details="$(codesign --display --verbose=4 "$APP" 2>&1)"
[[ "$details" == *"flags="*"(runtime)"* || "$details" == *"flags="*"(adhoc,runtime)"* ]] || fail "Hardened Runtime is required."
entitlements="$(codesign --display --entitlements - --xml "$APP" 2>/dev/null)"
[[ -z "$entitlements" ]] || fail "Unexpected entitlements. Review every capability before allowing it."

libraries="$(otool -L "$BIN")"
awk 'NR > 1 && $1 !~ /^\/(System\/Library|usr\/lib)\// {exit 1}' <<< "$libraries" || fail "Found a non-system dependency."
commands="$(otool -l "$BIN")"
awk '$1=="cmd" && $2=="LC_RPATH" {r=1} r && $1=="path" {if ($2!="/usr/lib/swift") exit 1; r=0}' \
    <<< "$commands" || fail "Found an unexpected library search path."
if LC_ALL=C grep -aE '/Users/|/private/(var|tmp)/|/Volumes/' "$BIN" >/dev/null; then fail "Binary contains a local path."; fi

if [[ "$MODE" == --local ]]; then
    [[ "$details" == *"Signature=adhoc"* ]] || fail "Expected local ad hoc signing."
    echo "Local signature and bundle checked. Public distribution is blocked."
    exit 0
fi

# Apple's Developer ID Application certificate chain and the intended publisher must both match.
requirement="anchor apple generic and identifier \"local.cleanupcrew\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"$TEAM\""
codesign --verify --all-architectures --strict -R="$requirement" "$APP"
[[ "$details" == *"Timestamp="* ]] || fail "Missing secure timestamp."
if [[ "$MODE" == --signed ]]; then
    echo "Developer ID verified for submission. Notarization still required."
    exit 0
fi

xcrun stapler validate "$APP"
syspolicy_check distribution "$APP"
spctl --assess --type execute --verbose=2 "$APP"
echo "Developer ID, notarization ticket and macOS distribution checks passed."
