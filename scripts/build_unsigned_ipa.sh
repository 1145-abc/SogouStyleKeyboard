#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${PROJECT_DIR}/build"
OUT_IPA="${BUILD_DIR}/SogouStyleKB-unsigned.ipa"

rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}/Payload"

echo "[1/3] Building SogouStyleKB (Release, iphoneos, unsigned for self-signing)..."
xcodebuild \
  -project "${PROJECT_DIR}/SogouStyleKB.xcodeproj" \
  -scheme "SogouStyleKB" \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath "${BUILD_DIR}/DerivedData" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  AD_HOC_CODE_SIGNING_ALLOWED=YES \
  build

APP_PATH="${BUILD_DIR}/DerivedData/Build/Products/Release-iphoneos/SogouStyleKB.app"
if [ ! -d "${APP_PATH}" ]; then
  echo "Error: Built .app not found at ${APP_PATH}"
  exit 1
fi

echo "[2/3] Verifying embedded Keyboard Extension (.appex)..."
if [ ! -d "${APP_PATH}/PlugIns/SogouStyleKeyboardExtension.appex" ]; then
  echo "Error: PlugIns/SogouStyleKeyboardExtension.appex missing from app bundle!"
  exit 1
fi

echo "[3/3] Packaging unsigned IPA -> ${OUT_IPA}"
cp -R "${APP_PATH}" "${BUILD_DIR}/Payload/"
(cd "${BUILD_DIR}" && zip -qr "${OUT_IPA}" Payload)

echo "Done! Ready for self-signing (AltStore / SideStore / Sideloadly / TrollStore / ESign):"
echo "  ${OUT_IPA}"
