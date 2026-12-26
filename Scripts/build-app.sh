#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
INTERNAL_NAME="MacHealthGuardian"
PRODUCT_NAME="动动枪赛博体温计"
APP_DIR="$ROOT_DIR/build/$PRODUCT_NAME.app"
INFO_PLIST="$ROOT_DIR/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
ICONSET_DIR="$ROOT_DIR/build/AppIcon.iconset"
ICON_FILE="$ROOT_DIR/build/AppIcon.icns"
ICON_SOURCE="$ROOT_DIR/Assets/AppIcon.png"

cd "$ROOT_DIR"

# Keep macOS 13 as the deployment floor, but link against the installed SDK.
# Some SwiftPM drivers otherwise report the deployment floor as the linked SDK.
minimum="$(plutil -extract LSMinimumSystemVersion raw "$INFO_PLIST")"
sdk_version="$(xcrun --sdk macosx --show-sdk-version)"
link_flags=(-Xlinker -platform_version -Xlinker macos -Xlinker "$minimum" -Xlinker "$sdk_version")

BUILD_MODE="${BUILD_UNIVERSAL:-auto}"
architectures=()
if [ "$BUILD_MODE" != "0" ]; then
  architectures=(--arch arm64 --arch x86_64)
fi
if ! swift build -c release "${link_flags[@]}" "${architectures[@]}"; then
  if [ "$BUILD_MODE" != "auto" ]; then exit 1; fi
  echo "Universal build unavailable; falling back to current architecture."
  architectures=()
  swift build -c release "${link_flags[@]}"
fi
BIN_DIR="$(swift build -c release "${link_flags[@]}" "${architectures[@]}" --show-bin-path)"
EXECUTABLE="$BIN_DIR/$INTERNAL_NAME"

if [ ! -x "$EXECUTABLE" ]; then
  echo "Missing executable: $EXECUTABLE" >&2
  exit 1
fi

rm -rf "$APP_DIR" "$ICONSET_DIR" "$ICON_FILE"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

swift "$ROOT_DIR/Scripts/generate-icon.swift" "$ICON_SOURCE" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$ICON_FILE"

cp "$INFO_PLIST" "$APP_DIR/Contents/Info.plist"
cp "$EXECUTABLE" "$APP_DIR/Contents/MacOS/$INTERNAL_NAME"
cp "$ICON_FILE" "$APP_DIR/Contents/Resources/AppIcon.icns"
chmod +x "$APP_DIR/Contents/MacOS/$INTERNAL_NAME"

cp "$ROOT_DIR"/Assets/status-*.svg "$APP_DIR/Contents/Resources/"
# The 30 pt menu logo never needs a full-size 1024 px texture.
sips -Z 96 "$ICON_SOURCE" --out "$APP_DIR/Contents/Resources/Chick.png" >/dev/null
IDENTITY="${SIGN_IDENTITY:--}"
if [ -n "${DDQ_WIDGET_GROUP:-}" ]; then
  if [ "$IDENTITY" = "-" ]; then
    echo "SIGN_IDENTITY required for shared WidgetKit snapshots" >&2
    exit 1
  fi
  bash "$ROOT_DIR/Scripts/embed-widget.sh" "$APP_DIR" "$DDQ_WIDGET_GROUP" "$IDENTITY"
  codesign --force --options runtime --entitlements "$ROOT_DIR/build/Monitor.entitlements" --sign "$IDENTITY" "$APP_DIR"
else
  codesign --force --sign "$IDENTITY" "$APP_DIR"
fi
codesign --verify --deep --strict "$APP_DIR"

echo "Built $PRODUCT_NAME $VERSION (SDK $sdk_version, minimum macOS $minimum)"
if command -v lipo >/dev/null 2>&1; then
  lipo -archs "$APP_DIR/Contents/MacOS/$INTERNAL_NAME" 2>/dev/null | sed 's/^/Architectures: /' || true
fi
echo "$APP_DIR"
