#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Stelafen"
BUILD_CONFIG="${1:-debug}"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"

cd "${ROOT_DIR}"
EXTRA_FLAGS=()
if [[ "${2:-}" == "--disable-sandbox" ]]; then
  EXTRA_FLAGS+=(--disable-sandbox)
fi
swift build "${EXTRA_FLAGS[@]}" -c "${BUILD_CONFIG}"

BIN_PATH="$(swift build "${EXTRA_FLAGS[@]}" -c "${BUILD_CONFIG}" --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
  echo "Error: compiled binary not found at ${BIN_PATH}" >&2
  exit 1
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ROOT_DIR}/AppBundle/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "${ROOT_DIR}/AppBundle/PrivacyInfo.xcprivacy" "${APP_BUNDLE}/Contents/Resources/PrivacyInfo.xcprivacy"
if [[ -f "${ROOT_DIR}/AppBundle/AppIcon.icns" ]]; then
  cp "${ROOT_DIR}/AppBundle/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - --entitlements "${ROOT_DIR}/AppBundle/Stelafen.entitlements" "${APP_BUNDLE}"

echo "Built sandboxed macOS app bundle at: ${APP_BUNDLE}"
