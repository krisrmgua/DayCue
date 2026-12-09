#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

APP_NAME="DayCue"
BUNDLE_ID="app.daycue"
BUNDLE_DIR="$SCRIPT_DIR/build/${APP_NAME}.app"
REQ_FILE="$SCRIPT_DIR/build/daycue.req"

echo "Building ${APP_NAME} (release)..."
swift build -c release --disable-sandbox

BIN_PATH="$(swift build -c release --disable-sandbox --show-bin-path)/${APP_NAME}"

echo "Assembling ${BUNDLE_DIR}..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR/Contents/MacOS"
mkdir -p "$BUNDLE_DIR/Contents/Resources"
mkdir -p "$SCRIPT_DIR/build"

cp "$BIN_PATH" "$BUNDLE_DIR/Contents/MacOS/${APP_NAME}"
cp "$SCRIPT_DIR/Resources/Info.plist" "$BUNDLE_DIR/Contents/Info.plist"
if [[ -d "$SCRIPT_DIR/Resources/MenuBarIcons" ]]; then
  mkdir -p "$BUNDLE_DIR/Contents/Resources/MenuBarIcons"
  cp -R "$SCRIPT_DIR/Resources/MenuBarIcons/." "$BUNDLE_DIR/Contents/Resources/MenuBarIcons/"
fi
printf "APPL????" > "$BUNDLE_DIR/Contents/PkgInfo"

# Version from the latest release tag (v1.2.3), set by the release workflow when a PR
# lands on main. Build number is the short commit hash so every build is distinct.
VERSION="$(git -C "$SCRIPT_DIR" describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null | sed 's/^v//' || true)"
VERSION="${VERSION:-0.0.0}"
BUILD="$(git -C "$SCRIPT_DIR" rev-parse --short HEAD 2>/dev/null || echo dev)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD" \
  "$BUNDLE_DIR/Contents/Info.plist"
echo "Version ${VERSION} (${BUILD})"

# Identifier-only designated requirement so Calendar TCC survives rebuilds.
# Ad-hoc default (cdhash) forces a new Full Access prompt every resign.
printf 'designated => identifier "%s"\n' "$BUNDLE_ID" > "$REQ_FILE"

echo "Signing ${BUNDLE_DIR} (ad-hoc, stable identifier requirement)..."
codesign --force --deep --sign - --identifier "$BUNDLE_ID" -r "$REQ_FILE" "$BUNDLE_DIR"

echo "Built: $BUNDLE_DIR"
codesign -d -r- "$BUNDLE_DIR" 2>&1 || true

if [[ "${1:-}" == "--install" ]]; then
  INSTALL_DIR="${2:-$HOME/Applications}"
  DEST="$INSTALL_DIR/${APP_NAME}.app"
  mkdir -p "$INSTALL_DIR"
  pkill -f "${APP_NAME}.app/Contents/MacOS/${APP_NAME}" 2>/dev/null || true
  sleep 1

  if [[ -d "$DEST" ]]; then
    mkdir -p "$DEST/Contents/MacOS" "$DEST/Contents/Resources"
    cp "$BUNDLE_DIR/Contents/MacOS/${APP_NAME}" "$DEST/Contents/MacOS/${APP_NAME}"
    cp "$BUNDLE_DIR/Contents/Info.plist" "$DEST/Contents/Info.plist"
    cp "$BUNDLE_DIR/Contents/PkgInfo" "$DEST/Contents/PkgInfo"
    rm -rf "$DEST/Contents/Resources/MenuBarIcons"
    if [[ -d "$BUNDLE_DIR/Contents/Resources/MenuBarIcons" ]]; then
      cp -R "$BUNDLE_DIR/Contents/Resources/MenuBarIcons" "$DEST/Contents/Resources/MenuBarIcons"
    fi
  else
    cp -R "$BUNDLE_DIR" "$DEST"
  fi
  codesign --force --deep --sign - --identifier "$BUNDLE_ID" -r "$REQ_FILE" "$DEST"
  xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
  echo "Installed to: $DEST"
  codesign -d -r- "$DEST" 2>&1 || true
  open -a "$DEST"
fi
