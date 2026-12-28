#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PRODUCT_NAME="动动枪赛博体温计"
INFO_PLIST="$ROOT_DIR/Info.plist"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$INFO_PLIST")"
DIST_DIR="$ROOT_DIR/dist"
DMG="DDQs-Cyber-Thermometer-$VERSION.dmg"
ZIP="DDQs-Cyber-Thermometer-$VERSION.app.zip"

# Repack a signed build without recompiling or changing the app bundle.
if [ "$#" -eq 0 ]; then
  APP_PATH="$("$ROOT_DIR/Scripts/build-app.sh" | tail -n 1)"
elif [ "$#" -eq 2 ] && [ "$1" = "--app" ]; then
  APP_PATH="$(cd "$2" && pwd -P)"
else
  echo "Usage: $0 [--app /path/to/$PRODUCT_NAME.app]" >&2
  exit 64
fi
if [ "$(basename "$APP_PATH")" != "$PRODUCT_NAME.app" ] || [ ! -d "$APP_PATH" ]; then
  echo "Missing $PRODUCT_NAME.app" >&2
  exit 1
fi
for key in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion; do
  expected="$(plutil -extract "$key" raw "$INFO_PLIST")"
  actual="$(plutil -extract "$key" raw "$APP_PATH/Contents/Info.plist")"
  if [ "$expected" != "$actual" ]; then
    echo "Unexpected $key in $APP_PATH" >&2
    exit 1
  fi
done
codesign --verify --deep --strict "$APP_PATH"

mkdir -p "$ROOT_DIR/build" "$DIST_DIR"
WORK="$(mktemp -d "$ROOT_DIR/build/installer.XXXXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# Keep the build tools out of the application and the system Python.
# After the first build, the pinned pure-Python tools are reusable offline.
PINS="$ROOT_DIR/Scripts/dmg/requirements.txt"
TOOLS="$ROOT_DIR/build/dmg-tools-$(shasum -a 256 "$PINS" | cut -c1-16)"
if [ ! -f "$TOOLS/dmgbuild/__main__.py" ]; then
  python3 -m pip install --disable-pip-version-check --require-hashes --only-binary=:all: \
    --no-compile --target "$WORK/tools" -r "$PINS" >&2
  mv "$WORK/tools" "$TOOLS"
fi
swift "$ROOT_DIR/Scripts/render-dmg.swift" "$ROOT_DIR/Assets/Installer.svg" "$WORK"
(
  cd "$WORK"
  PYTHONPATH="$TOOLS" python3 -s -B -m dmgbuild -s "$ROOT_DIR/Scripts/dmg/settings.py" \
    -D "app=$APP_PATH" -D "art=$WORK/snow.png" "安装赛博体温计" "$WORK/$DMG"
  hdiutil verify "$DMG" >/dev/null
  ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP"
  shasum -a 256 "$DMG" > "$DMG.sha256"
  shasum -a 256 "$ZIP" > "$ZIP.sha256"
)

# Do not discard a working installer on a failed build.
for file in "$DMG" "$DMG.sha256" "$ZIP" "$ZIP.sha256"; do
  mv -f "$WORK/$file" "$DIST_DIR/$file"
  echo "$DIST_DIR/$file"
done
