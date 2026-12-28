#!/usr/bin/env bash
# Run from build-app.sh before signing the outer bundle.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$1"
APP_INFO="$APP/Contents/Info.plist"
GROUP="$2"
IDENTITY="$3"
WORK="$(mktemp -d "$ROOT/build/widget-XXXXXXXX")"
DEST="$APP/Contents/PlugIns/MonitorWidget.appex/Contents"
mkdir -p "$DEST/MacOS"
if [[ ! "$GROUP" =~ ^[A-Z0-9]{10}\.[a-zA-Z0-9._-]+$ ]]; then
  echo "Expected a macOS app group with a 10-character team prefix" >&2
  exit 1
fi
cp "$ROOT/Widget/Info.plist" "$DEST/Info.plist"
for attr in CFBundleShortVersionString CFBundleVersion; do
  value="$(plutil -extract "$attr" raw "$APP_INFO")"
  plutil -insert "$attr" -string "$value" "$DEST/Info.plist"
done
for plist in "$APP_INFO" "$DEST/Info.plist"; do
  plutil -insert DDQWidgetGroup -string "$GROUP" "$plist"
done
slices=()
for arch in $(lipo -archs "$APP/Contents/MacOS/MacHealthGuardian"); do
  xcrun swiftc -parse-as-library -application-extension -O -target "$arch-apple-macos13.0" \
    "$ROOT/Widget/MonitorWidget.swift" -o "$WORK/$arch"
  slices+=("$WORK/$arch")
done
lipo -create "${slices[@]}" -output "$DEST/MacOS/MonitorWidget"
plutil -create xml1 "$ROOT/build/Monitor.entitlements"
plutil -insert com\\.apple\\.security\\.application-groups -xml "<array><string>$GROUP</string></array>" "$ROOT/build/Monitor.entitlements"
cp "$ROOT/build/Monitor.entitlements" "$WORK/widget.entitlements"
# Only the host application creates Finder windows.
/usr/libexec/PlistBuddy -c "Merge '$ROOT/App.entitlements'" "$ROOT/build/Monitor.entitlements"
plutil -insert com\\.apple\\.security\\.app-sandbox -bool YES "$WORK/widget.entitlements"
codesign --force --options runtime --sign "$IDENTITY" --entitlements "$WORK/widget.entitlements" "$DEST/.."
