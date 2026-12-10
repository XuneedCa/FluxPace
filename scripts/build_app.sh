#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="release"
EDITION="all"
OUTPUT_DIR="$ROOT_DIR/build"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug)
      CONFIG="debug"
      shift
      ;;
    --release)
      CONFIG="release"
      shift
      ;;
    --edition)
      EDITION="${2:-all}"
      shift 2
      ;;
    --output-dir)
      OUTPUT_DIR="${2:-$ROOT_DIR/build}"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      echo "Usage: $0 [--debug|--release] [--edition campus|public|all] [--output-dir <dir>]" >&2
      exit 1
      ;;
  esac
done

# Prefer MacOSX26.5.sdk when Xcode.app is absent so SwiftUI compiles cleanly under CommandLineTools.
if [[ -z "${SDKROOT:-}" ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi
export TMPDIR="${TMPDIR:-/tmp}"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/cmc}"

render_shared_icons() {
  local icns_out="$1"
  local menubar_out="$2"
  swift "$ROOT_DIR/scripts/generate_icon.swift" "$icns_out"
  swift "$ROOT_DIR/scripts/generate_icon.swift" --menubar-png "$menubar_out"
}

build_edition() {
  local target_edition="$1"
  local scratch_path=""
  local extra_flags=()
  local app_name=""
  local bundle_display_name=""
  local bundle_id=""
  local short_version=""

  if [[ "$target_edition" == "campus" ]]; then
    scratch_path="$ROOT_DIR/.build-campus"
    extra_flags=(-Xswiftc -DCAMPUS_EDITION)
    app_name="FluxPace-Campus"
    bundle_display_name="FluxPace 校内版"
    bundle_id="com.fluxpace.campus"
    short_version="1.3.2-campus"
  else
    scratch_path="$ROOT_DIR/.build"
    extra_flags=()
    app_name="FluxPace"
    bundle_display_name="FluxPace"
    bundle_id="com.fluxpace.app"
    short_version="1.3.2-public"
  fi

  echo "==> Building $app_name ($CONFIG, edition=$target_edition)..."
  swift build --disable-sandbox --scratch-path "$scratch_path" -c "$CONFIG" ${extra_flags[@]+"${extra_flags[@]}"} --product FluxPace

  local bin_dir
  bin_dir="$(swift build --disable-sandbox --scratch-path "$scratch_path" -c "$CONFIG" ${extra_flags[@]+"${extra_flags[@]}"} --show-bin-path)"
  local bin_path="$bin_dir/FluxPace"

  local stage_dir="/tmp/fluxpace-stage-$$-$target_edition"
  local app_dir="$stage_dir/$app_name.app"
  local contents_dir="$app_dir/Contents"
  local macos_dir="$contents_dir/MacOS"
  local resources_dir="$contents_dir/Resources"
  local icns_path="$resources_dir/AppIcon.icns"
  local menubar_path="$resources_dir/MenuBarIcon.png"

  rm -rf "$stage_dir"
  mkdir -p "$macos_dir" "$resources_dir"

  cp "$bin_path" "$macos_dir/FluxPace"
  chmod +x "$macos_dir/FluxPace"
  vtool -set-build-version macos 14.0 26.5 -replace -output "$macos_dir/FluxPace" "$macos_dir/FluxPace"

  echo "==> Rendering AppIcon.icns & MenuBarIcon.png for $app_name..."
  render_shared_icons "$icns_path" "$menubar_path"

  cat > "$contents_dir/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleExecutable</key>
  <string>FluxPace</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>$bundle_id</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$bundle_display_name</string>
  <key>CFBundleDisplayName</key>
  <string>$bundle_display_name</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$short_version</string>
  <key>CFBundleVersion</key>
  <string>6</string>
  <key>DTSDKName</key>
  <string>macosx26.5</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <false/>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>FluxPace 需要读写系统日历，以自动避开已有会议日程，并将智能排期的时间块写回 FluxPace 日历。</string>
  <key>NSCalendarsUsageDescription</key>
  <string>FluxPace 需要访问系统日历，以避开已有日程并同步任务时间块。</string>
</dict>
</plist>
EOF

  plutil -lint "$contents_dir/Info.plist"

  echo "==> Ad-hoc code signing $app_name.app (staging in $stage_dir)..."
  export COPYFILE_DISABLE=1
  xattr -cr "$app_dir"
  find "$app_dir" -exec xattr -c {} + 2>/dev/null || true
  codesign --force --deep --sign - "$app_dir"
  codesign --verify --deep --strict "$app_dir"

  mkdir -p "$OUTPUT_DIR"
  local final_app_dir="$OUTPUT_DIR/$app_name.app"
  rm -rf "$final_app_dir"
  ditto --norsrc "$app_dir" "$final_app_dir"
  rm -rf "$stage_dir"
  echo "==> Ready: $final_app_dir"
}

case "$EDITION" in
  campus)
    build_edition campus
    ;;
  public)
    build_edition public
    ;;
  all)
    build_edition public
    build_edition campus
    ;;
  *)
    echo "Invalid edition: $EDITION (expected campus, public, or all)" >&2
    exit 1
    ;;
esac
