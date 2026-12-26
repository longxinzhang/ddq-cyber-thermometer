#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PRODUCT_NAME="动动枪赛博体温计"
INFO_PLIST="$ROOT_DIR/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$ROOT_DIR/build/dmg-root"
DMG_PATH="$DIST_DIR/DDQs-Cyber-Thermometer-$VERSION.dmg"
ZIP_PATH="$DIST_DIR/DDQs-Cyber-Thermometer-$VERSION.app.zip"

mkdir -p "$DIST_DIR"

APP_PATH="$("$ROOT_DIR/Scripts/build-app.sh" | tail -n 1)"
if [ ! -d "$APP_PATH" ]; then
  echo "Build did not produce an app bundle: $APP_PATH" >&2
  exit 1
fi

rm -rf "$STAGE_DIR" "$DMG_PATH" "$DMG_PATH.sha256" "$ZIP_PATH" "$ZIP_PATH.sha256"
mkdir -p "$STAGE_DIR"

cp -R "$APP_PATH" "$STAGE_DIR/$PRODUCT_NAME.app"
ln -s /Applications "$STAGE_DIR/Applications"

cat > "$STAGE_DIR/安装说明.txt" <<EOF
DDQ's Cyber Thermometer
动动枪赛博体温计

安装：
1. 如果旧版正在运行，请先在顶栏菜单中选择退出。将“$PRODUCT_NAME.app”拖到 Applications 文件夹。
2. 打开后它会出现在 macOS 顶栏，不会显示 Dock 图标。
3. 单击菜单栏中的雪鸡，点“总览”打开简约窗口。右键打开显示设置，选择“玻璃”“磨砂”或“实色”，可调整通透度。
4. 鼠标移到顶栏小组件上可查看完整数值。
5. 进入监控窗口查看资源排行、日报和桌面组件，数据管理可关闭历史、导出或清空记录。
6. v0.4.0 起，App 内检查更新会优先使用 .app.zip 自动替换安装。

如果 macOS 提示无法验证开发者：
这是本地构建的个人使用包，未做 Developer ID 公证。请核对来源和校验文件。
EOF

hdiutil create \
  -volname "$PRODUCT_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH" >/dev/null

(cd "$DIST_DIR" && shasum -a 256 "$(basename "$DMG_PATH")") > "$DMG_PATH.sha256"

(
  cd "$(dirname "$APP_PATH")"
  /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$(basename "$APP_PATH")" "$ZIP_PATH"
)
(cd "$DIST_DIR" && shasum -a 256 "$(basename "$ZIP_PATH")") > "$ZIP_PATH.sha256"

echo "$DMG_PATH"
echo "$DMG_PATH.sha256"
echo "$ZIP_PATH"
echo "$ZIP_PATH.sha256"
