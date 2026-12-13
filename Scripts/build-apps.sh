#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
OUTPUT_DIR="${PROJECT_DIR}/dist"
BUILD_DIR="${PROJECT_DIR}/.build"
MODULE_CACHE="${TMPDIR:-/tmp}/tuxbox-swift-module-cache"
ICON_BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tuxbox-app-icon.XXXXXX")"
ICON_CATALOG="${ICON_BUILD_DIR}/Assets.xcassets"
ICON_SET="${ICON_CATALOG}/AppIcon.appiconset"

trap 'rm -rf "${ICON_BUILD_DIR}"' EXIT

cd "${PROJECT_DIR}"
CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
    swift build --disable-sandbox -c release --product TuxBoxApp
APP="${OUTPUT_DIR}/TuxBox.app"
mkdir -p "${OUTPUT_DIR}"
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BUILD_DIR}/release/TuxBoxApp" "${APP}/Contents/MacOS/TuxBoxApp"
ditto "${BUILD_DIR}/release/TuxBoxMac_TuxBoxApp.bundle" "${APP}/Contents/Resources/TuxBoxMac_TuxBoxApp.bundle"
cp "${PROJECT_DIR}/Resources/Info-App.plist" "${APP}/Contents/Info.plist"

mkdir -p "${ICON_SET}"
cp "${PROJECT_DIR}/Resources/AppIcon/AppIcon.appiconset/Contents.json" "${ICON_SET}/Contents.json"
CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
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
