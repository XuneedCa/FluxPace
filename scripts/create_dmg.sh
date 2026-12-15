#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

APP_PATH=""
DMG_OUT=""
VOLUME_NAME=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)
      APP_PATH="${2:-}"
      shift 2
      ;;
    --output)
      DMG_OUT="${2:-}"
      shift 2
      ;;
    --volume-name)
      VOLUME_NAME="${2:-}"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      echo "Usage: $0 --app <path/to/App.app> --output <path/to/out.dmg> [--volume-name <name>]" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$APP_PATH" || -z "$DMG_OUT" ]]; then
  echo "Usage: $0 --app <path/to/App.app> --output <path/to/out.dmg> [--volume-name <name>]" >&2
  exit 1
fi

if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: App bundle not found at $APP_PATH" >&2
  exit 1
fi

APP_BASENAME="$(basename "$APP_PATH")"
APP_STEM="${APP_BASENAME%.app}"
VOLUME_NAME="${VOLUME_NAME:-$APP_STEM}"

STAGE_DIR="/tmp/fluxpace-dmg-$$"
RW_DMG="/tmp/fluxpace-dmg-rw-$$.dmg"
MOUNT_POINT="/Volumes/$VOLUME_NAME"

cleanup() {
  if mount | grep -q "on $MOUNT_POINT "; then
    hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true
  fi
  local lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [[ -x "$lsregister" && -d "$STAGE_DIR/$APP_BASENAME" ]]; then
    "$lsregister" -u "$STAGE_DIR/$APP_BASENAME" >/dev/null 2>&1 || true
  fi
  rm -rf "$STAGE_DIR" "$RW_DMG"
}
trap cleanup EXIT

rm -rf "$STAGE_DIR" "$RW_DMG"
mkdir -p "$STAGE_DIR/.background"
mkdir -p "$(dirname "$DMG_OUT")"

# 复制应用与创建 Applications 替身
ditto --norsrc "$APP_PATH" "$STAGE_DIR/$APP_BASENAME"
ln -s /Applications "$STAGE_DIR/Applications"

# 生成 Liquid Glass 引导背景图
swift "$ROOT_DIR/scripts/generate_dmg_bg.swift" "$STAGE_DIR/.background/dmg-bg.png" "$VOLUME_NAME"

# 如果存在 AppIcon.icns，将其设为磁盘镜像卷标图标
if [[ -f "$APP_PATH/Contents/Resources/AppIcon.icns" ]]; then
  cp "$APP_PATH/Contents/Resources/AppIcon.icns" "$STAGE_DIR/.VolumeIcon.icns"
  SetFile -a C "$STAGE_DIR" 2>/dev/null || true
fi

# 创建可读写 DMG
APP_SIZE_KB="$(du -sk "$STAGE_DIR" | awk '{print $1}')"
DMG_SIZE_MB=$(( (APP_SIZE_KB / 1024) + 40 ))

hdiutil create \
  -srcfolder "$STAGE_DIR" \
  -volname "$VOLUME_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size "${DMG_SIZE_MB}m" \
  "$RW_DMG" >/dev/null

# 挂载并使用 AppleScript 写入 Finder 视图布局
if mount | grep -q "on $MOUNT_POINT "; then
  hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true
fi

hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" >/dev/null

# 等待挂载就绪
for _ in $(seq 1 10); do
  if [[ -d "$MOUNT_POINT" ]]; then
    break
  fi
  sleep 0.5
done

# 配置 Finder 窗口：680x440、隐藏工具栏/边栏/状态栏/路径栏、图标 128px、左右对称槽位
osascript <<EOF
tell application "Finder"
  tell disk "$VOLUME_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    try
      set pathbar visible of container window to false
    end try
    set the bounds of container window to {200, 120, 880, 560}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 128
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:dmg-bg.png"
    set position of item "$APP_BASENAME" of container window to {180, 220}
    set position of item "Applications" of container window to {500, 220}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF

sync
hdiutil detach "$MOUNT_POINT" >/dev/null

# 转换为只读压缩 UDZO 格式
rm -f "$DMG_OUT"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_OUT" >/dev/null
echo "==> DMG ready: $DMG_OUT"
