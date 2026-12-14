#!/usr/bin/env bash
set -euo pipefail

VER="${1:-1.4.0}"
ARCH="${2:-universal}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

export TMPDIR="${TMPDIR:-/tmp}"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/cmc}"
export SDKROOT="${SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}"
export GIT_TERMINAL_PROMPT=0

GH_TOKEN="${GITHUB_TOKEN:-}"
if [[ -z "$GH_TOKEN" ]]; then
  GH_TOKEN="$(security find-generic-password -s github.com -a XuNeedCa -w 2>/dev/null || true)"
fi
if [[ -z "$GH_TOKEN" ]]; then
  GH_TOKEN="$(security find-internet-password -s github.com -w 2>/dev/null || true)"
fi
if [[ -z "$GH_TOKEN" ]]; then
  echo "Error: GitHub token not found in GITHUB_TOKEN or macOS Keychain (github.com / XuNeedCa)." >&2
  exit 1
fi

echo "==> 1/5 Running FluxPaceCoreTests..."
swift test --disable-sandbox \
  -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing \
  --filter FluxPaceCoreTests

STAGE_OUT="/tmp/fluxpace-release-$$"
trap 'rm -rf "$STAGE_OUT"' EXIT
rm -rf "$STAGE_OUT" && mkdir -p "$STAGE_OUT"

echo "==> 2/5 Building both editions (v${VER}, arch=${ARCH}) in non-iCloud stage..."
bash "$ROOT_DIR/scripts/build_app.sh" --edition all --arch "$ARCH" --output-dir "$STAGE_OUT"

echo "==> 3/5 Verifying Mach-O architecture, SDK 26.5 linkage, and codesign..."
for app_name in "FluxPace" "FluxPace-Campus"; do
  app_path="$STAGE_OUT/${app_name}.app"
  plutil -lint "$app_path/Contents/Info.plist" >/dev/null
  codesign --verify --deep --strict "$app_path"
  arch_info="$(lipo -info "$app_path/Contents/MacOS/FluxPace")"
  echo "  $app_name arch -> $arch_info"
  if [[ "$ARCH" == "universal" ]] && { [[ "$arch_info" != *"x86_64"* ]] || [[ "$arch_info" != *"arm64"* ]]; }; then
    echo "Error: $app_name missing universal x86_64 + arm64 slices" >&2
    exit 1
  fi
  sdk_line="$(vtool -show-build "$app_path/Contents/MacOS/FluxPace" | grep -E "sdk " || true)"
  echo "  $app_name -> $sdk_line"
  if [[ "$sdk_line" != *"26.5"* ]]; then
    echo "Error: $app_name missing sdk 26.5 in LC_BUILD_VERSION" >&2
    exit 1
  fi
done

PUBLIC_ZIP="$STAGE_OUT/FluxPace-v${VER}-public-macOS-${ARCH}.zip"
CAMPUS_ZIP="$STAGE_OUT/FluxPace-v${VER}-campus-macOS-${ARCH}.zip"
PUBLIC_DMG="$STAGE_OUT/FluxPace-v${VER}-public-macOS-${ARCH}.dmg"
CAMPUS_DMG="$STAGE_OUT/FluxPace-v${VER}-campus-macOS-${ARCH}.dmg"
rm -f "$PUBLIC_ZIP" "$CAMPUS_ZIP" "$PUBLIC_DMG" "$CAMPUS_DMG"

echo "==> 4/5 Packaging zip & dmg archives & mirroring to build/..."
ditto -c -k --sequesterRsrc --keepParent "$STAGE_OUT/FluxPace.app" "$PUBLIC_ZIP"
ditto -c -k --sequesterRsrc --keepParent "$STAGE_OUT/FluxPace-Campus.app" "$CAMPUS_ZIP"
bash "$ROOT_DIR/scripts/create_dmg.sh" --app "$STAGE_OUT/FluxPace.app" --output "$PUBLIC_DMG" --volume-name "FluxPace"
bash "$ROOT_DIR/scripts/create_dmg.sh" --app "$STAGE_OUT/FluxPace-Campus.app" --output "$CAMPUS_DMG" --volume-name "FluxPace Campus"

mkdir -p "$ROOT_DIR/build"
for app_name in "FluxPace" "FluxPace-Campus"; do
  rm -rf "$ROOT_DIR/build/${app_name}.app"
  ditto --norsrc "$STAGE_OUT/${app_name}.app" "$ROOT_DIR/build/${app_name}.app"
done
cp -f "$PUBLIC_ZIP" "$CAMPUS_ZIP" "$PUBLIC_DMG" "$CAMPUS_DMG" "$ROOT_DIR/build/"

echo "==> 5/5 Committing, tagging, and pushing to GitHub (XuneedCa/FluxPace)..."
if [[ -n "$(git status --porcelain)" ]]; then
  git add -A
  git commit -m "release: v${VER} Universal Binary, DMG installer, early-finish reschedule, Reminders/Markdown sync & UX copy"
fi

RELEASE_TAG="v${VER}"
git tag -f -a "$RELEASE_TAG" -m "FluxPace $RELEASE_TAG"

AUTH_B64="$(printf 'x-access-token:%s' "$GH_TOKEN" | base64 | tr -d '\r\n')"
git -c "http.extraHeader=Authorization: Basic ${AUTH_B64}" push origin main
git -c "http.extraHeader=Authorization: Basic ${AUTH_B64}" push --force origin "refs/tags/${RELEASE_TAG}"

echo "==> Publishing GitHub Release ($RELEASE_TAG)..."
export GH_TOKEN VER RELEASE_TAG PUBLIC_ZIP CAMPUS_ZIP PUBLIC_DMG CAMPUS_DMG
python3 - <<'PY'
import json
import os
import re
import urllib.error
import urllib.parse
import urllib.request

token = os.environ["GH_TOKEN"]
ver = os.environ["VER"]
tag = os.environ["RELEASE_TAG"]
repo = "XuneedCa/FluxPace"

with open("CHANGELOG.md", "r", encoding="utf-8") as f:
    changelog = f.read()

pattern = rf"## \[v{re.escape(ver)}[^\]]*\][^\n]*\n(.*?)(?=\n## \[|\Z)"
m = re.search(pattern, changelog, flags=re.S)
notes = m.group(1).strip() if m else f"FluxPace v{ver} release."

title = f"FluxPace v{ver}"
asset_paths = [
    os.environ["PUBLIC_DMG"],
    os.environ["CAMPUS_DMG"],
    os.environ["PUBLIC_ZIP"],
    os.environ["CAMPUS_ZIP"],
]

headers = {
    "Authorization": f"Bearer {token}",
    "Accept": "application/vnd.github+json",
    "User-Agent": "FluxPace-Release-Script",
}

def request_json(url, method="GET", data=None, content_type="application/json"):
    hdrs = dict(headers)
    body = None
    if data is not None:
        if isinstance(data, (dict, list)):
            body = json.dumps(data).encode("utf-8")
        else:
            body = data
        hdrs["Content-Type"] = content_type
    req = urllib.request.Request(url, data=body, headers=hdrs, method=method)
    with urllib.request.urlopen(req) as resp:
        raw = resp.read()
        return json.loads(raw.decode("utf-8")) if raw else {}

release_url = f"https://api.github.com/repos/{repo}/releases/tags/{urllib.parse.quote(tag)}"
try:
    rel = request_json(release_url)
    rel = request_json(
        f"https://api.github.com/repos/{repo}/releases/{rel['id']}",
        method="PATCH",
        data={"name": title, "body": notes, "draft": False, "prerelease": False},
    )
except urllib.error.HTTPError as e:
    if e.code != 404:
        raise
    rel = request_json(
        f"https://api.github.com/repos/{repo}/releases",
        method="POST",
        data={
            "tag_name": tag,
            "target_commitish": "main",
            "name": title,
            "body": notes,
            "draft": False,
            "prerelease": False,
        },
    )

for asset_path in asset_paths:
    asset_name = os.path.basename(asset_path)
    for existing in rel.get("assets", []):
        if existing.get("name") == asset_name:
            request_json(
                f"https://api.github.com/repos/{repo}/releases/assets/{existing['id']}",
                method="DELETE",
            )

    upload_base = rel["upload_url"].split("{")[0]
    upload_url = f"{upload_base}?name={urllib.parse.quote(asset_name)}"
    ctype = "application/x-apple-diskimage" if asset_name.endswith(".dmg") else "application/zip"
    with open(asset_path, "rb") as af:
        asset = request_json(upload_url, method="POST", data=af.read(), content_type=ctype)
    print(f"Uploaded {asset_name} -> {asset.get('browser_download_url')}")
PY

echo "==> Done! Published $RELEASE_TAG with public & campus DMG & zip assets."
