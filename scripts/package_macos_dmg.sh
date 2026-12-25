#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="${ROOT_DIR}/dist/Stelafen.app"
OUT_DMG="${1:-${ROOT_DIR}/dist/Stelafen-0.1.0-macOS-arm64.dmg}"

if [[ ! -d "${APP_BUNDLE}" ]]; then
  echo "Error: ${APP_BUNDLE} not found. Run ./scripts/build_macos_app.sh release first." >&2
  exit 1
fi

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGE_DIR}"' EXIT

ditto "${APP_BUNDLE}" "${STAGE_DIR}/Stelafen.app"
ln -s /Applications "${STAGE_DIR}/Applications"

mkdir -p "$(dirname "${OUT_DMG}")"
rm -f "${OUT_DMG}"

hdiutil create -volname "Stelafen 0.1.0" -srcfolder "${STAGE_DIR}" -ov -format UDZO "${OUT_DMG}"
hdiutil verify "${OUT_DMG}"

echo "Packaged DMG: ${OUT_DMG}"
shasum -a 256 "${OUT_DMG}"
