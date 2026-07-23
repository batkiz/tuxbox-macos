#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
OUTPUT_DIR="${PROJECT_DIR}/dist"
BUILD_DIR="${PROJECT_DIR}/.build"
MODULE_CACHE="${TMPDIR:-/tmp}/tuxbox-swift-module-cache"

cd "${PROJECT_DIR}"
CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
    swift build --disable-sandbox -c release --product TuxBoxApp
CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
    swift build --disable-sandbox -c release --product TuxBoxDriver
CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
    swift build --disable-sandbox -c release --product TuxBoxVirtualHIDHelper

rm -rf "${OUTPUT_DIR}/TuxBox.app" "${OUTPUT_DIR}/TuxBox Driver.app"
rm -f "${OUTPUT_DIR}/TuxBoxVirtualHIDHelper"
mkdir -p \
    "${OUTPUT_DIR}/TuxBox.app/Contents/MacOS" \
    "${OUTPUT_DIR}/TuxBox.app/Contents/Resources" \
    "${OUTPUT_DIR}/TuxBox Driver.app/Contents/MacOS"
cp "${BUILD_DIR}/release/TuxBoxApp" "${OUTPUT_DIR}/TuxBox.app/Contents/MacOS/TuxBoxApp"
cp "${BUILD_DIR}/release/TuxBoxDriver" "${OUTPUT_DIR}/TuxBox Driver.app/Contents/MacOS/TuxBoxDriver"
cp "${BUILD_DIR}/release/TuxBoxVirtualHIDHelper" "${OUTPUT_DIR}/TuxBoxVirtualHIDHelper"
ditto \
    "${BUILD_DIR}/release/TuxBoxMac_TuxBoxApp.bundle" \
    "${OUTPUT_DIR}/TuxBox.app/Contents/Resources/TuxBoxMac_TuxBoxApp.bundle"
cp "${PROJECT_DIR}/Resources/Info-App.plist" "${OUTPUT_DIR}/TuxBox.app/Contents/Info.plist"
cp "${PROJECT_DIR}/Resources/Info-Driver.plist" "${OUTPUT_DIR}/TuxBox Driver.app/Contents/Info.plist"

codesign --force --deep --sign - "${OUTPUT_DIR}/TuxBox.app"
codesign --force --deep --sign - "${OUTPUT_DIR}/TuxBox Driver.app"
echo "Built apps and ${OUTPUT_DIR}/TuxBoxVirtualHIDHelper"
