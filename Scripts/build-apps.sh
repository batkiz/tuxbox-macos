#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
OUTPUT_DIR="${PROJECT_DIR}/dist"
RELEASE_TAG="${1:-}"
TAG_PATTERN='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
if (( $# > 1 )) || [[ -n "$RELEASE_TAG" && ! "$RELEASE_TAG" =~ $TAG_PATTERN ]]; then
    echo "Usage: $0 [vMAJOR.MINOR.PATCH]" >&2
    exit 2
fi

MODULE_CACHE="${TMPDIR:-/tmp}/tuxbox-swift-module-cache"
ICON_BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tuxbox-app-icon.XXXXXX")"
ICON_CATALOG="${ICON_BUILD_DIR}/Assets.xcassets"
ICON_SET="${ICON_CATALOG}/AppIcon.appiconset"

trap 'rm -rf "${ICON_BUILD_DIR}"' EXIT

cd "${PROJECT_DIR}"
export CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}"
build_args=(--disable-sandbox -c release --product TuxBoxApp)
if [[ -n "$RELEASE_TAG" ]]; then
    build_args+=(--arch arm64 --arch x86_64)
fi
swift build "${build_args[@]}"
BIN_DIR="$(swift build "${build_args[@]}" --show-bin-path)"
APP="${OUTPUT_DIR}/TuxBox.app"
mkdir -p "${OUTPUT_DIR}"
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN_DIR}/TuxBoxApp" "${APP}/Contents/MacOS/TuxBoxApp"
ditto "${BIN_DIR}/TuxBoxMac_TuxBoxApp.bundle" "${APP}/Contents/Resources/TuxBoxMac_TuxBoxApp.bundle"
cp "${PROJECT_DIR}/Resources/Info-App.plist" "${APP}/Contents/Info.plist"
if [[ -n "$RELEASE_TAG" ]]; then
    for arch in arm64 x86_64; do
        lipo "${APP}/Contents/MacOS/TuxBoxApp" -verify_arch "$arch"
    done
    plutil -replace CFBundleShortVersionString -string "${RELEASE_TAG#v}" "${APP}/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "${GITHUB_RUN_NUMBER:-1}" "${APP}/Contents/Info.plist"
    cp LICENSE THIRD_PARTY_NOTICES.md "${APP}/Contents/Resources/"
fi

mkdir -p "${ICON_SET}"
cp "${PROJECT_DIR}/Resources/AppIcon/AppIcon.appiconset/Contents.json" "${ICON_SET}/Contents.json"
xcrun swift \
    "${PROJECT_DIR}/Scripts/render-app-icon.swift" \
    "${PROJECT_DIR}/icon.svg" \
    "${ICON_SET}"
xcrun actool \
    "${ICON_CATALOG}" \
    --compile "${OUTPUT_DIR}/TuxBox.app/Contents/Resources" \
    --platform macosx \
    --minimum-deployment-target 13.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "${ICON_BUILD_DIR}/IconInfo.plist"

plutil -lint "${APP}/Contents/Info.plist"
codesign --force --deep --sign - "${APP}"
codesign --verify --strict --deep "${APP}"
echo "Built ${APP}"

if [[ -n "$RELEASE_TAG" ]]; then
    cd "$OUTPUT_DIR"
    archive="TuxBox-${RELEASE_TAG}-macOS-universal.zip"
    ditto -c -k --keepParent "$APP" "$archive"
    shasum -a 256 "$archive" > "$archive.sha256"
    echo "Packaged ${OUTPUT_DIR}/$archive"
fi
