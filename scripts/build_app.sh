#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="release"
EDITION="all"
ARCH="arm64"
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
    --arch)
      ARCH="${2:-arm64}"
      shift 2
      ;;
    --output-dir)
      OUTPUT_DIR="${2:-$ROOT_DIR/build}"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      echo "Usage: $0 [--debug|--release] [--edition campus|public|all] [--arch arm64|x86_64|universal] [--output-dir <dir>]" >&2
      exit 1
      ;;
  esac
done

case "$ARCH" in
  arm64|x86_64|universal) ;;
  *)
    echo "Invalid arch: $ARCH (expected arm64, x86_64, or universal)" >&2
    exit 1
    ;;
esac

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

compile_slice() {
  local target_edition="$1"
  local target_arch="$2"
  local out_bin="$3"
  local scratch_path=""
  local extra_flags=()
  local triple=""

  if [[ "$target_arch" == "x86_64" ]]; then
    triple="x86_64-apple-macosx14.0"
  else
    triple="arm64-apple-macosx14.0"
  fi

  if [[ "$target_edition" == "campus" ]]; then
    if [[ "$target_arch" == "x86_64" ]]; then
      scratch_path="$ROOT_DIR/.build-campus-x86_64"
    else
      scratch_path="$ROOT_DIR/.build-campus"
    fi
    extra_flags=(-Xswiftc -DCAMPUS_EDITION)
  else
    if [[ "$target_arch" == "x86_64" ]]; then
      scratch_path="$ROOT_DIR/.build-x86_64"
    else
      scratch_path="$ROOT_DIR/.build"
    fi
    extra_flags=()
  fi

  echo "  -> Compiling slice ($target_edition, $triple, $CONFIG)..."
  swift build --disable-sandbox --scratch-path "$scratch_path" --triple "$triple" -c "$CONFIG" ${extra_flags[@]+"${extra_flags[@]}"} --product FluxPace

  local bin_dir
  bin_dir="$(swift build --disable-sandbox --scratch-path "$scratch_path" --triple "$triple" -c "$CONFIG" ${extra_flags[@]+"${extra_flags[@]}"} --show-bin-path)"
  local bin_path="$bin_dir/FluxPace"

  cp "$bin_path" "$out_bin"
  chmod +x "$out_bin"
  vtool -set-build-version macos 14.0 26.5 -replace -output "$out_bin" "$out_bin"
}

build_edition() {
  local target_edition="$1"
  local app_name=""
  local bundle_display_name=""
  local bundle_id=""
  local short_version=""

  if [[ "$target_edition" == "campus" ]]; then
    app_name="FluxPace-Campus"
    bundle_display_name="FluxPace 校内版"
    bundle_id="com.fluxpace.campus"
    short_version="1.6.1-campus"
  else
    app_name="FluxPace"
    bundle_display_name="FluxPace"
    bundle_id="com.fluxpace.app"
    short_version="1.6.1-public"
  fi

  echo "==> Building $app_name ($CONFIG, edition=$target_edition, arch=$ARCH)..."

  local stage_dir="/tmp/fluxpace-stage-$$-$target_edition"
  local slices_dir="$stage_dir/slices"
  local app_dir="$stage_dir/$app_name.app"
  local contents_dir="$app_dir/Contents"
  local macos_dir="$contents_dir/MacOS"
  local resources_dir="$contents_dir/Resources"
  local icns_path="$resources_dir/AppIcon.icns"
  local menubar_path="$resources_dir/MenuBarIcon.png"

  rm -rf "$stage_dir"
  mkdir -p "$slices_dir" "$macos_dir" "$resources_dir"

  if [[ "$ARCH" == "universal" ]]; then
    local slice_arm64="$slices_dir/FluxPace-arm64"
    local slice_x86="$slices_dir/FluxPace-x86_64"
    compile_slice "$target_edition" "arm64" "$slice_arm64"
    compile_slice "$target_edition" "x86_64" "$slice_x86"
    lipo -create "$slice_arm64" "$slice_x86" -output "$macos_dir/FluxPace"
    chmod +x "$macos_dir/FluxPace"
    lipo -info "$macos_dir/FluxPace"
  else
    compile_slice "$target_edition" "$ARCH" "$macos_dir/FluxPace"
  fi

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
  <string>10</string>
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
  <key>NSRemindersFullAccessUsageDescription</key>
  <string>FluxPace 需要读写系统提醒事项，以实现待办任务与完成状态的双向同步。</string>
  <key>NSRemindersUsageDescription</key>
  <string>FluxPace 需要访问系统提醒事项以双向同步待办任务。</string>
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

  local lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [[ -x "$lsregister" ]]; then
    "$lsregister" -u "$app_dir" >/dev/null 2>&1 || true
    if [[ "$OUTPUT_DIR" == "$ROOT_DIR/build" ]]; then
      "$lsregister" -u "$final_app_dir" >/dev/null 2>&1 || true
    fi
  fi
  if [[ "$OUTPUT_DIR" == "$ROOT_DIR/build" ]]; then
    touch "$OUTPUT_DIR/.metadata_never_index"
  fi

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
