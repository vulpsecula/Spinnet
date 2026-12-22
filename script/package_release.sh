#!/usr/bin/env bash
# Packages a release: an Official Build in the release configuration, signed
# with the Vulpsecula Software certificate, as Spinnet.app inside an unsigned
# DMG, and the update feed that offers it to installed copies.
#
#   ./script/package_release.sh 1.0.0-beta.3 --notes notes.md
#
# The label is the Host version from HostCompatibility.swift, optionally
# followed by a pre-release suffix such as -beta.1; the tag is v<label>.
# It builds from a clean checkout of HEAD and never touches the running Host.
# --notes is the Markdown the update window shows. --new-feed starts the feed
# instead of adding to the published one.
#
# Updates are signed with the Sparkle key in this Mac's login Keychain, under
# the account "spinnet". SPINNET_UPDATE_KEY_FILE names a key file instead, and
# SPINNET_PUBLISHED_FEED another feed to add to; both are for testing.
set -euo pipefail

usage() {
    printf 'usage: %s VERSION[-PRERELEASE] [--notes FILE] [--new-feed]\n' "$0"
}
[[ $# -ge 1 ]] || { usage >&2; exit 2; }
case "$1" in -h|--help) usage; exit 0 ;; esac
LABEL="$1"
shift
NOTES=""
NEW_FEED=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --notes) [[ $# -ge 2 && -f "$2" ]] || { usage >&2; exit 2; }; NOTES="$2"; shift 2 ;;
        --new-feed) NEW_FEED=1; shift ;;
        *) usage >&2; exit 2 ;;
    esac
done

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_SOURCE="$ROOT_DIR/Sources/SpinnetCore/Plugins/HostCompatibility.swift"
APP_VERSION="$(sed -nE 's/^[[:space:]]*public static let currentString = "([0-9]+\.[0-9]+\.[0-9]+)"[[:space:]]*$/\1/p' "$VERSION_SOURCE")"
if [[ ! "$LABEL" =~ ^${APP_VERSION//./\\.}(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?$ ]]; then
    echo "error: release label $LABEL must be the Host version $APP_VERSION, optionally with a suffix such as -beta.1" >&2
    exit 2
fi

# A release is reproducible from its tag: nothing uncommitted may go in.
if ! git -C "$ROOT_DIR" diff --quiet HEAD --; then
    echo "error: commit or stash tracked changes first; a release builds exactly HEAD" >&2
    exit 1
fi

# Every release is signed with the same certificate, or macOS treats the
# update as a new app and drops its Accessibility consent.
RELEASE_SIGNING_NAME="Vulpsecula Software"
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null |
    awk -v name="\"$RELEASE_SIGNING_NAME\"" 'index($0, name) { print $2; exit }')"
if [[ -z "$IDENTITY" ]]; then
    echo "error: the $RELEASE_SIGNING_NAME code-signing certificate is not in the Keychain" >&2
    exit 1
fi

# The DMG window layout is written by dmgbuild, run through uv.
DMGBUILD_VERSION="1.6.5"
command -v uvx >/dev/null || { echo "error: uv is needed to run dmgbuild (brew install uv)" >&2; exit 1; }

# Sparkle's signing tools come with the package's own Sparkle version.
swift package --package-path "$ROOT_DIR" resolve
SPARKLE_BIN="$ROOT_DIR/.build/artifacts/sparkle/Sparkle/bin"
SIGN_ARGUMENTS=(--account spinnet)
if [[ -n "${SPINNET_UPDATE_KEY_FILE:-}" ]]; then
    SIGN_ARGUMENTS=(--ed-key-file "$SPINNET_UPDATE_KEY_FILE")
elif ! KEYCHAIN_PUBLIC_KEY="$("$SPARKLE_BIN/generate_keys" --account spinnet -p)"; then
    echo "error: the Sparkle signing key is not in the Keychain (HANDBOOK.md, Source and binaries)" >&2
    exit 1
fi

OUTPUT_DIR="$ROOT_DIR/dist/release"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/spinnet-release.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
DMG="$OUTPUT_DIR/Spinnet-$LABEL.dmg"
APPCAST="$OUTPUT_DIR/appcast.xml"

# The new feed continues the published one, checked before the long build.
FEED_ARGUMENTS=(--new-feed)
if [[ "$NEW_FEED" == 0 ]]; then
    PUBLISHED="$WORK_DIR/published.xml"
    curl -fsSL "${SPINNET_PUBLISHED_FEED:-https://spinnet.vulpsecula.com/appcast.xml}" -o "$PUBLISHED"
    if ! "$SPARKLE_BIN/sign_update" "${SIGN_ARGUMENTS[@]}" --verify "$PUBLISHED"; then
        echo "error: the published feed is missing or not signed with this key; the first release needs --new-feed" >&2
        exit 1
    fi
    FEED_ARGUMENTS=(--feed "$PUBLISHED")
fi

SPINNET_OFFICIAL_BUILD=1 SPINNET_RELEASE_LABEL="$LABEL" SPINNET_BUILD_CONFIGURATION=release SPINNET_DIST_DIR="$WORK_DIR/build" \
    SPINNET_CODESIGN_IDENTITY="$IDENTITY" SPINNET_ALLOW_ADHOC_SIGNING=0 \
    "$ROOT_DIR/script/build_and_run.sh" --package

# The bundle is named for the product; renaming it keeps its signature.
STAGE="$WORK_DIR/stage"
mkdir -p "$STAGE"
ditto "$WORK_DIR/build/SpinnetHost.app" "$STAGE/Spinnet.app"
codesign --verify --deep --strict "$STAGE/Spinnet.app"
app_info() { plutil -extract "$1" raw -o - "$STAGE/Spinnet.app/Contents/Info.plist"; }
if [[ -z "${SPINNET_UPDATE_KEY_FILE:-}" && "$(app_info SUPublicEDKey)" != "$KEYCHAIN_PUBLIC_KEY" ]]; then
    echo "error: the app trusts another Sparkle key than the one in the Keychain; it would refuse every update" >&2
    exit 1
fi

mkdir -p "$OUTPUT_DIR"
rm -f "$DMG" "$DMG.sha256" "$APPCAST"
# The DMG itself stays unsigned. macOS checks a signed disk image when it is
# opened, and without notarization it blocks it, so a signed DMG made people
# choose Open Anyway twice: once for the DMG, once for the app. The app
# inside is still signed, and the published SHA-256 covers the DMG.
# dmgbuild lays out the window (background arrow, icon places) without
# scripting Finder; dmg_settings.py describes it.
uvx --from "dmgbuild==$DMGBUILD_VERSION" dmgbuild -s "$ROOT_DIR/script/dmg_settings.py" \
    -D app="$STAGE/Spinnet.app" -D background="$ROOT_DIR/Resources/DMGBackground.tiff" \
    "Spinnet $LABEL" "$DMG"
# Check the app as it ships, inside the DMG: install.sh verifies it the same
# strict way, and Finder metadata on the bundle would fail that.
MOUNT="$WORK_DIR/mount"
mkdir "$MOUNT"
hdiutil attach "$DMG" -nobrowse -readonly -noautoopen -mountpoint "$MOUNT" -quiet
if ! codesign --verify --deep --strict "$MOUNT/Spinnet.app"; then
    hdiutil detach "$MOUNT" -quiet
    echo "error: Spinnet.app in the DMG fails a strict signature check" >&2
    exit 1
fi
hdiutil detach "$MOUNT" -quiet
(cd "$OUTPUT_DIR" && shasum -a 256 "$(basename "$DMG")" >"$(basename "$DMG").sha256")

"$ROOT_DIR/script/update_appcast.py" "${FEED_ARGUMENTS[@]}" ${NOTES:+--notes "$NOTES"} \
    --bundle-id "$(app_info CFBundleIdentifier)" --label "$LABEL" --build "$(app_info CFBundleVersion)" \
    --minimum-system "$(app_info LSMinimumSystemVersion)" --archive "$DMG" \
    --signature "$("$SPARKLE_BIN/sign_update" "${SIGN_ARGUMENTS[@]}" -p "$DMG")" --output "$WORK_DIR/appcast.xml"
"$SPARKLE_BIN/sign_update" "${SIGN_ARGUMENTS[@]}" "$WORK_DIR/appcast.xml"
"$SPARKLE_BIN/sign_update" "${SIGN_ARGUMENTS[@]}" --verify "$WORK_DIR/appcast.xml"
mv "$WORK_DIR/appcast.xml" "$APPCAST"

echo "Packaged $DMG"
cat "$DMG.sha256"
echo "Signed $APPCAST: publish it at the feed address only after the DMG is on the v$LABEL release"
