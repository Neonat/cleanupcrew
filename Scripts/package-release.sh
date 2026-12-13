#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$ROOT"

fail() { echo "Packaging stopped — $*" >&2; exit 1; }
MODE="${1:-}"
case "$MODE" in
    --check) [[ $# == 1 ]] || fail "Use --check without credentials." ;;
    --release)
        [[ $# == 3 && "$2" =~ ^[A-Z0-9]{10}$ && -n "$3" && "$3" != -* ]] ||
            fail "Provide an Apple team ID and the name of a notarytool Keychain profile."
        TEAM="$2"
        PROFILE="$3"
        IDENTITY="$(security find-identity -v -p codesigning |
            awk -v team="($TEAM)\"" '/"Developer ID Application: / && $NF == team {print $2}')"
        [[ "$IDENTITY" =~ ^[0-9a-fA-F]{40}$ ]] ||
            fail "Expected exactly one usable Developer ID Application identity for this team."
        xcrun --find notarytool >/dev/null
        xcrun --find stapler >/dev/null
        ;;
    *) fail "Use --check for a local rehearsal or --release TEAM_ID KEYCHAIN_PROFILE to submit to Apple." ;;
esac

changes="$(git status --porcelain --untracked-files=all)"
[[ -z "$changes" ]] || fail "Commit the reviewed changes first. Only a clean Git snapshot can be packaged."
COMMIT="$(git rev-parse --verify HEAD)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cleanupcrew-check.XXXXXX")"
WORK="$(cd "$WORK" && pwd -P)"
echo "Checking $COMMIT in $WORK"
mkdir "$WORK/source" "$WORK/fixtures" "$WORK/unpacked"
git archive --format=tar "$COMMIT" Package.swift Sources Tests Scripts Resources/AppIcon.icns LICENSE | tar -xf - -C "$WORK/source"
cd "$WORK/source"
export CLEANUPCREW_TEST_DIRECTORY="$WORK/fixtures"
export CLANG_MODULE_CACHE_PATH="$WORK/test-modules"
swift test -c release --scratch-path "$WORK/tests" --cache-path "$WORK/cache"
Scripts/build-app.sh "$WORK/local"
APP="$WORK/local/cleanupcrew.app"

# A rehearsal has no access to the signing or upload steps and produces no release folder.
if [[ "$MODE" == --check ]]; then
    ditto -c -k --keepParent --norsrc "$APP" "$WORK/local-test-only.zip"
    ditto -x -k "$WORK/local-test-only.zip" "$WORK/unpacked"
    CHECKED="$WORK/unpacked/cleanupcrew.app"
    Scripts/verify-app.sh --local "$CHECKED"
    cmp Resources/AppIcon.icns "$CHECKED/Contents/Resources/AppIcon.icns" || fail "Packaged icon differs from the committed artwork."
    if Scripts/verify-app.sh --release "$CHECKED" AAAAAAAAAA >"$WORK/expected-rejection.log" 2>&1; then
        fail "Release verification unexpectedly accepted a local signature."
    fi
    echo "Local rehearsal passed. The release check rejected the ad hoc bundle as expected."
    exit 0
fi

codesign --force --sign "$IDENTITY" --options runtime --timestamp "$APP"
Scripts/verify-app.sh --signed "$APP" "$TEAM"
ditto -c -k --keepParent --norsrc "$APP" "$WORK/submission-only.zip"
xcrun notarytool submit "$WORK/submission-only.zip" --keychain-profile "$PROFILE" \
    --wait --no-progress --output-format plist > "$WORK/notary-result.plist"
status="$(plutil -extract status raw "$WORK/notary-result.plist")"
[[ "$status" == Accepted ]] || fail "Apple returned $status. Inspect the submission in $WORK."
xcrun stapler staple "$APP"

# Only the final archive is eligible for publication. Verify its extracted contents.
VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
ARCH="$(lipo -archs "$APP/Contents/MacOS/cleanupcrew")"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ && "$ARCH" =~ ^(arm64|x86_64)$ ]] || fail "Unexpected version or architecture."
NAME="cleanupcrew-$VERSION-$ARCH.zip"
mkdir "$WORK/candidate"
ditto -c -k --keepParent --norsrc "$APP" "$WORK/candidate/$NAME"
ditto -x -k "$WORK/candidate/$NAME" "$WORK/unpacked"
Scripts/verify-app.sh --release "$WORK/unpacked/cleanupcrew.app" "$TEAM"
cmp Resources/AppIcon.icns "$WORK/unpacked/cleanupcrew.app/Contents/Resources/AppIcon.icns" || fail "Release icon differs from the committed artwork."
(
    cd "$WORK/candidate"
    shasum -a 256 "$NAME" > "$NAME.sha256"
    shasum -a 256 -c "$NAME.sha256"
)
[[ ! -L "$ROOT/dist" ]] || fail "Choose a checkout without a linked dist directory."
mkdir -p "$ROOT/dist"
RELEASE="$(mktemp -d "$ROOT/dist/release.XXXXXX")"
mv "$WORK/candidate" "$RELEASE/verified"
echo "Verified $COMMIT for team $TEAM. Review $RELEASE/verified before publishing."
