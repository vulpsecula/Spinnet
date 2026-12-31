#!/usr/bin/env bash
set -euo pipefail

usage() {
    printf 'usage: %s [--official] [--test] [--install-plugins DIR] [--import-configuration FILE] [run|--debug|--logs|--telemetry|--verify|--lifecycle-check]\n' "$0"
    printf '       %s [--official] [--test] --package\n' "$0"
    printf '       %s [--official] --test --erase\n' "$0"
    printf '       %s [--official] [--test] --export-configuration FILE\n' "$0"
    printf '\n--test, --install-plugins, --import-configuration, --export-configuration and --lifecycle-check require Debug.\n'
    printf '%s\n' '--install-plugins installs or updates all .spinnetplugin packages in DIR or DIR/Plugins and accepts their requested access.'
    printf '%s\n' '--import-configuration replaces your Menu, Plugins and settings without Undo. It accepts the access recorded in a .spinnetconfig file or unpacked folder.'
    printf '%s\n' '--export-configuration writes the saved configuration to FILE without building or quitting the matching Debug app.'
    printf '%s\n' '--verify opens the app in the background and checks it stays up for five seconds. Debug also reports installed Plugin versions from disk.'
    printf '%s\n' '--official (or SPINNET_OFFICIAL_BUILD=1) builds an Official Build, with its Trial and Activation.'
    printf '%s\n' '--test builds Spinnet Test. Each launcher start clears its own saved data before imports and installations.'
    printf '%s\n' '--test --erase quits it and erases everything it saved. System Permissions stay, so you grant them once.'
    printf '%s\n' 'SPINNET_BUILD_CONFIGURATION=release builds Release. SPINNET_DIST_DIR overrides dist/.'
    printf '%s\n' 'Release DMGs are made by script/package_release.sh.'
}
reject_arguments() {
    usage >&2
    exit 2
}

# Validate before consulting signing identities, building or touching the
# running app. In particular, help and spelling errors must be inert.
# An Official Build has a Trial and takes an Activation Code; every other
# build is a source build and is never limited. It builds in its own scratch
# directory so switching does not rebuild the everyday one.
OFFICIAL_BUILD="${SPINNET_OFFICIAL_BUILD:-0}"
if [[ "${1-}" == --official ]]; then
    OFFICIAL_BUILD=1
    shift
fi
[[ "$OFFICIAL_BUILD" == 0 || "$OFFICIAL_BUILD" == 1 ]] || reject_arguments
# Spinnet Test is an app of its own, so whatever happens to it, and however it
# is reopened, the Spinnet in use keeps its saved data.
TEST_BUILD=0
if [[ "${1-}" == --test ]]; then
    TEST_BUILD=1
    shift
fi
SWIFT_BUILD_ARGUMENTS=()
if [[ "$OFFICIAL_BUILD" == 1 && "$TEST_BUILD" == 1 ]]; then
    SWIFT_BUILD_ARGUMENTS=(--scratch-path .build/official-test -Xswiftc -DSPINNET_OFFICIAL_BUILD -Xswiftc -DSPINNET_TEST_BUILD)
elif [[ "$OFFICIAL_BUILD" == 1 ]]; then
    SWIFT_BUILD_ARGUMENTS=(--scratch-path .build/official -Xswiftc -DSPINNET_OFFICIAL_BUILD)
elif [[ "$TEST_BUILD" == 1 ]]; then
    SWIFT_BUILD_ARGUMENTS=(--scratch-path .build/test -Xswiftc -DSPINNET_TEST_BUILD)
fi
# Release packaging (script/package_release.sh) builds the release
# configuration, which leaves out DEBUG-only Developer tools.
BUILD_CONFIGURATION="${SPINNET_BUILD_CONFIGURATION:-debug}"
[[ "$BUILD_CONFIGURATION" == debug || "$BUILD_CONFIGURATION" == release ]] || reject_arguments
[[ "$TEST_BUILD" == 0 || "$BUILD_CONFIGURATION" == debug ]] || reject_arguments
SWIFT_BUILD_ARGUMENTS+=(-c "$BUILD_CONFIGURATION")
absolute_path() {
    case "$1" in
        /*) printf '%s' "$1" ;;
        *) printf '%s/%s' "$PWD" "$1" ;;
    esac
}
EXPORT_FILE=""
if [[ "${1-}" == --export-configuration ]]; then
    [[ $# -eq 2 && -n "$2" && "$BUILD_CONFIGURATION" == debug ]] || reject_arguments
    EXPORT_FILE="$(absolute_path "$2")"
    set -- --export-configuration
fi
INSTALL_PLUGINS_DIR=""
IMPORT_SOURCE=""
while [[ "${1-}" == --install-plugins || "${1-}" == --import-configuration ]]; do
    [[ $# -ge 2 && -n "$2" && "$BUILD_CONFIGURATION" == debug ]] || reject_arguments
    if [[ "$1" == --install-plugins ]]; then INSTALL_PLUGINS_DIR="$2"; else IMPORT_SOURCE="$(absolute_path "$2")"; fi
    shift 2
    case "${1-run}" in
        run|--lifecycle-check|--debug|debug|--logs|logs|--telemetry|telemetry|--verify|verify) ;;
        --install-plugins|--import-configuration) ;;
        *) reject_arguments ;;
    esac
done
MODE="${1-run}"
case "$MODE" in
    -h|--help)
        [[ $# -eq 1 ]] || reject_arguments
        usage
        exit 0
        ;;
    --erase)
        [[ $# -eq 1 && "$TEST_BUILD" == 1 && -z "$INSTALL_PLUGINS_DIR$IMPORT_SOURCE" ]] || reject_arguments
        ;;
    --export-configuration)
        [[ -n "$EXPORT_FILE" ]] || reject_arguments
        ;;
    --lifecycle-check)
        [[ $# -eq 1 && "$BUILD_CONFIGURATION" == debug ]] || reject_arguments
        ;;
    run|--package|--debug|debug|--logs|logs|--telemetry|telemetry|--verify|verify)
        [[ $# -le 1 ]] || reject_arguments
        ;;
    *) reject_arguments ;;
esac

APP_NAME="SpinnetHost"
DISPLAY_NAME="Spinnet"
# The release configuration is Spinnet itself; the debug configuration is a
# separate development app, so the two never share System Permissions,
# settings, saved data or the Root helper. SpinnetBuildIdentity.swift holds
# the same identities for the code.
if [[ "$BUILD_CONFIGURATION" == release ]]; then
    BUNDLE_ID="com.vulpsecula.SpinnetHost"
    ID_PREFIX="com.vulpsecula.SpinnetHost"
elif [[ "$TEST_BUILD" == 1 ]]; then
    BUNDLE_ID="com.vulpsecula.SpinnetHost.test"
    ID_PREFIX="com.vulpsecula.SpinnetHost.test"
    DISPLAY_NAME="Spinnet Test"
else
    BUNDLE_ID="com.vulpsecula.SpinnetHost.dev"
    ID_PREFIX="com.vulpsecula.SpinnetHost.dev"
fi
MIN_SYSTEM_VERSION="13.0"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -n "$INSTALL_PLUGINS_DIR" ]]; then
    if [[ ! -d "$INSTALL_PLUGINS_DIR" ]]; then
        echo "error: missing Plugin package directory: $INSTALL_PLUGINS_DIR" >&2
        exit 1
    fi
    INSTALL_PLUGINS_DIR="$(cd "$INSTALL_PLUGINS_DIR" && pwd)"
fi
if [[ -n "$IMPORT_SOURCE" && ! -e "$IMPORT_SOURCE" ]]; then
    echo "error: missing configuration: $IMPORT_SOURCE" >&2
    exit 1
fi
VERSION_SOURCE="$ROOT_DIR/Sources/SpinnetCore/Plugins/HostCompatibility.swift"
APP_VERSION="$(sed -nE 's/^[[:space:]]*public static let currentString = "([0-9]+\.[0-9]+\.[0-9]+)"[[:space:]]*$/\1/p' "$VERSION_SOURCE")"
if [[ ! "$APP_VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "error: cannot read the Host release version from $VERSION_SOURCE" >&2
    exit 1
fi
RELEASE_LABEL="${SPINNET_RELEASE_LABEL:-$APP_VERSION}"
if [[ ! "$RELEASE_LABEL" =~ ^${APP_VERSION//./\\.}(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?$ ]]; then
    echo "error: release label $RELEASE_LABEL must be the Host version $APP_VERSION, optionally with a suffix such as -beta.1" >&2
    exit 1
fi
DIST_DIR="${SPINNET_DIST_DIR:-$ROOT_DIR/dist}"
# Beside the everyday app, which a test run neither replaces nor quits.
if [[ "$TEST_BUILD" == 1 ]]; then DIST_DIR="$DIST_DIR/test"; fi
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
HOST_ENTITLEMENTS="$ROOT_DIR/Resources/SpinnetHost.entitlements"
ALLOW_ADHOC_SIGNING="${SPINNET_ALLOW_ADHOC_SIGNING:-0}"

quit_test_app() {
    pkill -f "$APP_BINARY" >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        [[ -n "$(pgrep -f "$APP_BINARY" || true)" ]] || return 0
        sleep 0.5
    done
    echo "error: Spinnet Test is still running; quit it and try again" >&2
    return 1
}

if [[ "$MODE" == --erase ]]; then
    if [[ ! -x "$APP_BINARY" ]]; then
        echo "error: no Spinnet Test in $DIST_DIR; run $0 --test first" >&2
        exit 1
    fi
    quit_test_app
    "$APP_BINARY" --erase-test-data
    echo "Erased everything Spinnet Test saved"
    exit 0
fi
if [[ "$MODE" == --export-configuration ]]; then
    if [[ ! -x "$APP_BINARY" ]]; then
        echo "error: no $DISPLAY_NAME in $DIST_DIR; build it first" >&2
        exit 1
    fi
    # Debug and Release share the output path. Release would open a second Host.
    if [[ "$(plutil -extract CFBundleIdentifier raw -o - "$INFO_PLIST")" != "$BUNDLE_ID" ]]; then
        echo "error: build the matching Debug app in $DIST_DIR before exporting a configuration" >&2
        exit 1
    fi
    "$APP_BINARY" --export-configuration "$EXPORT_FILE"
    exit 0
fi
if [[ "$TEST_BUILD" == 1 && "$MODE" != --package ]]; then
    quit_test_app
    if [[ -n "$(pgrep -x "$APP_NAME" || true)" ]]; then
        echo "error: another Spinnet is running and would answer the same trigger; quit it, then run this again" >&2
        exit 1
    fi
fi

HELPER_SPECS=(
    'SpinnetPluginHelper|'
    "SpinnetAppScriptRunner|$ID_PREFIX.app-script-runner"
    "SpinnetToolTaskRunner|$ID_PREFIX.task-runner"
    "SpinnetHomebrewAskpass|$ID_PREFIX.homebrew-askpass"
)

# Official Builds ship signed with Spinnet's own self-signed certificate, so
# Accessibility consent survives updates; it is preferred whenever present.
# Without it, an Apple Development identity serves local development.
RELEASE_SIGNING_NAME="Vulpsecula Software"
SIGNING_IDENTITY="${SPINNET_CODESIGN_IDENTITY:-}"
if [[ -z "$SIGNING_IDENTITY" ]]; then
    SIGNING_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -v name="\"$RELEASE_SIGNING_NAME\"" '
        index($0, name) && !release { release = $2 }
        /Apple Development:/ && !development { development = $2 }
        END { print (release ? release : development) }')"
fi

if [[ "$SIGNING_IDENTITY" == "-" && "$ALLOW_ADHOC_SIGNING" != "1" ]]; then
    echo "error: ad-hoc signing is disabled because it invalidates Accessibility consent." >&2
    echo "       Use the Vulpsecula Software or an Apple Development identity, or set SPINNET_ALLOW_ADHOC_SIGNING=1 for a deliberate permission-free run." >&2
    exit 1
fi

if [[ -z "$SIGNING_IDENTITY" && "$ALLOW_ADHOC_SIGNING" != "1" ]]; then
    echo "error: no stable code-signing identity found; refusing ad-hoc signing because it invalidates Accessibility consent." >&2
    echo "       Install/select the Vulpsecula Software or an Apple Development identity, or set SPINNET_ALLOW_ADHOC_SIGNING=1 for a deliberate permission-free run." >&2
    exit 1
fi

# Only a released Official Build updates itself. A source build must never be
# replaced by an Official Build, which has a Trial, so it carries no feed.
# The public half of the key package_release.sh signs updates with; the
# private half stays in the release Mac's Keychain (HANDBOOK.md, Source and binaries).
UPDATE_FEED_URL="${SPINNET_UPDATE_FEED_URL:-https://spinnet.vulpsecula.com/appcast.xml}"
UPDATE_PUBLIC_KEY="${SPINNET_UPDATE_PUBLIC_KEY:-KBnWfef8W5qYKwqSpnbnp+J0E0J0DT/5KVZ9mARXSNI=}"
UPDATE_KEYS=""
if [[ "$OFFICIAL_BUILD" == 1 && "$BUILD_CONFIGURATION" == release ]]; then
    if [[ ! "$UPDATE_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
        echo "error: an Official release build needs the Sparkle public key in UPDATE_PUBLIC_KEY (script/build_and_run.sh)" >&2
        exit 1
    fi
    UPDATE_KEYS="  <key>SUFeedURL</key>
  <string>$UPDATE_FEED_URL</string>
  <key>SUPublicEDKey</key>
  <string>$UPDATE_PUBLIC_KEY</string>
  <key>SUEnableAutomaticChecks</key>
  <true/>
  <key>SUVerifyUpdateBeforeExtraction</key>
  <true/>
  <key>SURequireSignedFeed</key>
  <true/>
  <key>SURequireFeedBundleIdentifier</key>
  <true/>
  <key>SUAllowsPackageUpdates</key>
  <false/>"
fi

# Only an installed release opens configuration files: a development build
# would take them over in Finder from the Spinnet in use.
DOCUMENT_KEYS=""
if [[ "$BUILD_CONFIGURATION" == release ]]; then
    DOCUMENT_KEYS="  <key>UTExportedTypeDeclarations</key>
  <array>
    <dict>
      <key>UTTypeIdentifier</key>
      <string>com.vulpsecula.spinnet.configuration</string>
      <key>UTTypeDescription</key>
      <string>Spinnet Configuration</string>
      <key>UTTypeConformsTo</key>
      <array>
        <string>public.data</string>
      </array>
      <key>UTTypeTagSpecification</key>
      <dict>
        <key>public.filename-extension</key>
        <array>
          <string>spinnetconfig</string>
        </array>
      </dict>
    </dict>
  </array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key>
      <string>Spinnet Configuration</string>
      <key>CFBundleTypeRole</key>
      <string>Viewer</string>
      <key>LSHandlerRank</key>
      <string>Owner</string>
      <key>LSItemContentTypes</key>
      <array>
        <string>com.vulpsecula.spinnet.configuration</string>
      </array>
    </dict>
  </array>"
fi

SOURCE_REVISION="$(git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [[ "$SOURCE_REVISION" != unknown ]] && ! git -C "$ROOT_DIR" diff --quiet HEAD -- 2>/dev/null; then
    SOURCE_REVISION="$SOURCE_REVISION-dirty"
fi

# Sparkle compares builds by CFBundleVersion. The number of commits grows
# with every release from main and is the same for anyone building the tag.
BUILD_NUMBER="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || true)"
if [[ ! "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
    if [[ -n "$UPDATE_KEYS" ]]; then
        echo "error: cannot count this checkout's commits for CFBundleVersion" >&2
        exit 1
    fi
    BUILD_NUMBER=0
fi

if [[ "$MODE" != "--package" ]]; then
    pkill -f "$APP_BINARY" >/dev/null 2>&1 || true
fi

# SwiftPM records the deployment target as the SDK an executable was linked
# with, so AppKit gives the Host the behaviour of an app linked on macOS 13:
# every view clips to its bounds and controls keep their old look, unlike
# the tests and the Design boards. Record the SDK the build actually uses.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
SWIFT_BUILD_ARGUMENTS+=(-Xlinker -platform_version -Xlinker macos -Xlinker "$MIN_SYSTEM_VERSION" -Xlinker "$SDK_VERSION")

cd "$ROOT_DIR"
swift build ${SWIFT_BUILD_ARGUMENTS[@]+"${SWIFT_BUILD_ARGUMENTS[@]}"} --product "$APP_NAME"
for specification in "${HELPER_SPECS[@]}"; do
    swift build ${SWIFT_BUILD_ARGUMENTS[@]+"${SWIFT_BUILD_ARGUMENTS[@]}"} --product "${specification%%|*}"
done
BUILD_DIR="$(swift build ${SWIFT_BUILD_ARGUMENTS[@]+"${SWIFT_BUILD_ARGUMENTS[@]}"} --show-bin-path)"
BUILD_BINARY="$BUILD_DIR/$APP_NAME"
if ! xcrun vtool -show-build "$BUILD_BINARY" | grep -Eq "^ +sdk $SDK_VERSION\$"; then
    echo "error: $APP_NAME was not linked against the macOS $SDK_VERSION SDK; AppKit would run it with macOS 13 behaviour" >&2
    xcrun vtool -show-build "$BUILD_BINARY" >&2
    exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS" "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_BINARY"
chmod +x "$APP_BINARY"
SPARKLE="$APP_CONTENTS/Frameworks/Sparkle.framework"
mkdir -p "$APP_CONTENTS/Frameworks"
cp -R "$BUILD_DIR/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE/XPCServices" "$SPARKLE/Versions/B/XPCServices"
# Library validation is off for the Host (SpinnetHost.entitlements), so it may
# look for the framework only in its own sealed bundle: drop the build
# machine's search paths.
while IFS= read -r search_path; do
    xcrun install_name_tool -delete_rpath "$search_path" "$APP_BINARY"
done < <(xcrun otool -l "$APP_BINARY" | awk '/LC_RPATH/ { found = 1 } found && $1 == "path" { sub(/^ *path /, ""); sub(/ \(offset [0-9]+\)$/, ""); if ($0 != "/usr/lib/swift") print; found = 0 }')
xcrun install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP_BINARY"
mkdir -p "$APP_CONTENTS/Helpers"
for specification in "${HELPER_SPECS[@]}"; do
    tool="${specification%%|*}"
    cp "$BUILD_DIR/$tool" "$APP_CONTENTS/Helpers/$tool"
    chmod +x "$APP_CONTENTS/Helpers/$tool"
done
# Core no longer has runtime resources. Do not package its obsolete SwiftPM
# bundle if an incremental build left the retired Ruby adapters behind.

# The Host's compiled String Catalog goes into the app's own resources, so
# the Host and AppKit both run in the interface language General chooses.
HOST_RESOURCES="$BUILD_DIR/Spinnet_SpinnetHost.bundle/Contents/Resources"
if [[ ! -f "$HOST_RESOURCES/zh-Hans.lproj/Localizable.strings" ]]; then
    echo "error: missing the Host's compiled String Catalog in $HOST_RESOURCES" >&2
    exit 1
fi
cp -R "$HOST_RESOURCES/"*.lproj "$APP_RESOURCES/"
mkdir -p "$APP_RESOURCES/en.lproj"
cp "$HOST_RESOURCES/StatusItemTemplate.pdf" "$APP_RESOURCES/StatusItemTemplate.pdf"
cp "$HOST_RESOURCES/HubSpinnetSubject.png" "$APP_RESOURCES/HubSpinnetSubject.png"
for picture in StageVideo.mp4 StageVideoDark.mp4 StagePoster.jpg StagePosterDark.jpg; do
    cp "$HOST_RESOURCES/$picture" "$APP_RESOURCES/$picture"
done
cp "$HOST_RESOURCES/LucideIcons.deflate" "$APP_RESOURCES/LucideIcons.deflate"
cp "$HOST_RESOURCES/Lucide-LICENSE.txt" "$APP_RESOURCES/Lucide-LICENSE.txt"
cp "$HOST_RESOURCES/Sparkle-LICENSE.txt" "$APP_RESOURCES/Sparkle-LICENSE.txt"
xcrun actool "$ROOT_DIR/Resources/AppIcon.icon" \
    --compile "$APP_RESOURCES" \
    --output-partial-info-plist "$DIST_DIR/AppIcon-info.plist" \
    --app-icon AppIcon --platform macosx \
    --minimum-deployment-target "$MIN_SYSTEM_VERSION" \
    --output-format human-readable-text

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleName</key>
  <string>$DISPLAY_NAME</string>
  <key>CFBundleDisplayName</key>
  <string>$DISPLAY_NAME</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIconName</key>
  <string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>en</string>
    <string>zh-Hans</string>
  </array>
  <key>CFBundleShortVersionString</key>
  <string>$APP_VERSION</string>
  <key>CFBundleVersion</key>
  <string>$BUILD_NUMBER</string>
  <key>SpinnetReleaseLabel</key>
  <string>$RELEASE_LABEL</string>
  <key>SpinnetSourceRevision</key>
  <string>$SOURCE_REVISION</string>
$UPDATE_KEYS
$DOCUMENT_KEYS
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>Spinnet runs App Scripts supplied by Plugins you allow to control an App, including reading and changing its content.</string>
</dict>
</plist>
PLIST

if [[ "$ALLOW_ADHOC_SIGNING" == "1" && ( -z "$SIGNING_IDENTITY" || "$SIGNING_IDENTITY" == "-" ) ]]; then
    SIGNING_ARGUMENTS=(--force --sign -)
else
    SIGNING_ARGUMENTS=(--force --options runtime --sign "$SIGNING_IDENTITY")
fi
for specification in "${HELPER_SPECS[@]}"; do
    tool="${specification%%|*}"
    identifier="${specification#*|}"
    arguments=("${SIGNING_ARGUMENTS[@]}")
    if [[ -n "$identifier" ]]; then arguments+=(--identifier "$identifier"); fi
    if [[ "$tool" == "SpinnetAppScriptRunner" ]]; then
        arguments+=(--entitlements "$ROOT_DIR/Resources/SpinnetAppScriptRunner.entitlements")
    fi
    codesign "${arguments[@]}" "$APP_CONTENTS/Helpers/$tool"
done
# Sparkle's own tools first, then the framework that seals them.
for nested in Versions/B/Autoupdate Versions/B/Updater.app ""; do
    codesign "${SIGNING_ARGUMENTS[@]}" "$SPARKLE${nested:+/$nested}"
done
codesign "${SIGNING_ARGUMENTS[@]}" --entitlements "$HOST_ENTITLEMENTS" "$APP_BUNDLE"
if [[ "$ALLOW_ADHOC_SIGNING" == "1" && ( -z "$SIGNING_IDENTITY" || "$SIGNING_IDENTITY" == "-" ) ]]; then
    echo "warning: ad-hoc signed app; Accessibility consent will not persist across code changes" >&2
else
    echo "Signed with code-signing identity $SIGNING_IDENTITY"
fi
codesign --verify --deep --strict "$APP_BUNDLE"
"$APP_CONTENTS/Helpers/SpinnetToolTaskRunner" --verify-resources
"$APP_CONTENTS/Helpers/SpinnetHomebrewAskpass" --verify
"$APP_BINARY" --verify-localizations
if [[ -n "$SIGNING_IDENTITY" && "$SIGNING_IDENTITY" != "-" ]]; then
    if ! "$APP_BINARY" --verify-homebrew-transport; then
        echo "error: the signed Task runner refused this Host's signature; Homebrew Tasks would fail with runner_refused" >&2
        exit 1
    fi
fi
if [[ "$TEST_BUILD" == 1 && "$MODE" != --package ]]; then
    "$APP_BINARY" --erase-test-data
fi
if [[ -n "$IMPORT_SOURCE" ]]; then
    echo "Importing the configuration $IMPORT_SOURCE"
    "$APP_BINARY" --import-configuration "$IMPORT_SOURCE"
fi
if [[ -n "$INSTALL_PLUGINS_DIR" ]]; then
    echo "Installing Plugin packages from $INSTALL_PLUGINS_DIR"
    "$APP_BINARY" --install-plugins "$INSTALL_PLUGINS_DIR"
fi

open_app() {
    /usr/bin/open -n "$@" "$APP_BUNDLE"
}

case "$MODE" in
    --package)
        ;;
    run)
        open_app
        ;;
    --lifecycle-check)
        /usr/bin/open -n "$APP_BUNDLE" --args --lifecycle-check
        ;;
    --debug|debug)
        lldb -- "$APP_BINARY"
        ;;
    --logs|logs)
        open_app
        /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
        ;;
    --telemetry|telemetry)
        open_app
        /usr/bin/log stream --info --style compact --predicate "subsystem == \"com.vulpsecula.Spinnet\""
        ;;
    --verify|verify)
        open_app -g
        for second in 1 2 3 4 5; do
            sleep 1
            if ! pgrep -f "$APP_BINARY" >/dev/null; then
                echo "$APP_NAME exited after ${second}s" >&2
                exit 1
            fi
        done
        echo "Running $APP_BUNDLE"
        if [[ "$BUILD_CONFIGURATION" == debug ]]; then
            echo "Installed Plugins, as saved on disk:"
            if ! "$APP_BINARY" --report-installed-plugins; then
                echo "warning: the running Host refuses an installed Plugin; see Settings → Menu" >&2
            fi
        fi
        ;;
    *)
        reject_arguments
        ;;
esac
