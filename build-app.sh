#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

APP_NAME="DayCue"
BUNDLE_DIR="$SCRIPT_DIR/build/${APP_NAME}.app"

echo "Building ${APP_NAME} (release)..."
swift build -c release --disable-sandbox

BIN_PATH="$(swift build -c release --disable-sandbox --show-bin-path)/${APP_NAME}"

echo "Assembling ${BUNDLE_DIR}..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR/Contents/MacOS"
mkdir -p "$BUNDLE_DIR/Contents/Resources"

cp "$BIN_PATH" "$BUNDLE_DIR/Contents/MacOS/${APP_NAME}"
cp "$SCRIPT_DIR/Resources/Info.plist" "$BUNDLE_DIR/Contents/Info.plist"
printf "APPL????" > "$BUNDLE_DIR/Contents/PkgInfo"

echo "Signing ${BUNDLE_DIR} (ad-hoc)..."
codesign --force --deep --sign - --identifier com.kris.daycue "$BUNDLE_DIR"

echo "Built: $BUNDLE_DIR"

if [[ "${1:-}" == "--install" ]]; then
  INSTALL_DIR="${2:-$HOME/Applications}"
  mkdir -p "$INSTALL_DIR"
  pkill -f "${APP_NAME}.app/Contents/MacOS/${APP_NAME}" 2>/dev/null || true
  sleep 1
  rm -rf "$INSTALL_DIR/${APP_NAME}.app"
  cp -R "$BUNDLE_DIR" "$INSTALL_DIR/${APP_NAME}.app"
  xattr -dr com.apple.quarantine "$INSTALL_DIR/${APP_NAME}.app" 2>/dev/null || true
  echo "Installed to: $INSTALL_DIR/${APP_NAME}.app"
  open -a "$INSTALL_DIR/${APP_NAME}.app"
fi
