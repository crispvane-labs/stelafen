#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Stelafen"
BUILD_CONFIG="${1:-debug}"
EXTRA_FLAG="${2:-}"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"
SIGN_IDENTITY="${STELAFEN_SIGNING_IDENTITY:--}"

case "${BUILD_CONFIG}" in
  debug|release) ;;
  *)
    echo "Usage: $0 [debug|release] [--disable-sandbox]" >&2
    exit 1
    ;;
esac

cd "${ROOT_DIR}"

if [[ "${EXTRA_FLAG}" == "--disable-sandbox" ]]; then
  swift build --disable-sandbox -c "${BUILD_CONFIG}"
  BIN_PATH="$(swift build --disable-sandbox -c "${BUILD_CONFIG}" --show-bin-path)/${APP_NAME}"
else
  swift build -c "${BUILD_CONFIG}"
  BIN_PATH="$(swift build -c "${BUILD_CONFIG}" --show-bin-path)/${APP_NAME}"
fi

if [[ ! -f "${BIN_PATH}" ]]; then
  echo "Error: compiled binary not found at ${BIN_PATH}" >&2
  exit 1
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
if [[ "${BUILD_CONFIG}" == "release" ]]; then
  strip -x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
fi

cp "${ROOT_DIR}/AppBundle/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "${ROOT_DIR}/AppBundle/PrivacyInfo.xcprivacy" "${APP_BUNDLE}/Contents/Resources/PrivacyInfo.xcprivacy"
if [[ -f "${ROOT_DIR}/AppBundle/AppIcon.icns" ]]; then
  cp "${ROOT_DIR}/AppBundle/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

xattr -cr "${APP_BUNDLE}" 2>/dev/null || true

if [[ "${SIGN_IDENTITY}" == "-" ]]; then
  codesign --force --options runtime --sign - \
    --entitlements "${ROOT_DIR}/AppBundle/Stelafen.entitlements" \
    "${APP_BUNDLE}"
else
  codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY}" \
    --entitlements "${ROOT_DIR}/AppBundle/Stelafen.entitlements" \
    "${APP_BUNDLE}"
fi

codesign --verify --deep --strict "${APP_BUNDLE}"

echo "Built sandboxed macOS app bundle at: ${APP_BUNDLE} (${BUILD_CONFIG})"
