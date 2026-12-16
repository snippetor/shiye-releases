#!/usr/bin/env bash
set -euo pipefail

REPO="snippetor/shiye-releases"
APP_NAME="拾页.app"
DEST="/Applications/${APP_NAME}"

ARCH_RAW="$(uname -m)"
if [[ "$ARCH_RAW" == "arm64" ]]; then
  ARCH="arm64"
  ARCH_LABEL="Apple Silicon (arm64)"
else
  ARCH="x64"
  ARCH_LABEL="Intel (x64)"
fi

echo "==> 检测到 macOS ${ARCH_LABEL}，正在获取最新版本信息..."
API_JSON="$(curl -fsSL -H "Accept: application/vnd.github+json" "https://api.github.com/repos/${REPO}/releases/latest")"
DMG_URL="$(printf '%s' "$API_JSON" | grep -oE "\"browser_download_url\"[[:space:]]*:[[:space:]]*\"[^\"]*mac-${ARCH}\.dmg\"" | head -n 1 | sed -E 's/.*"([^"]+)"$/\1/')"
TAG="$(printf '%s' "$API_JSON" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -n 1 | sed -E 's/.*"([^"]+)"$/\1/')"

if [[ -z "$DMG_URL" ]]; then
  echo "错误：未找到 macOS ${ARCH} 的最新安装包，请前往 https://github.com/${REPO}/releases 手动下载。" >&2
  exit 1
fi

TMP_DIR="$(mktemp -d /tmp/shiye-install.XXXXXX)"
MOUNT_DIR="${TMP_DIR}/mnt"
DMG_FILE="${TMP_DIR}/shiye.dmg"
mkdir -p "$MOUNT_DIR"

cleanup() {
  if mount | grep -q "on ${MOUNT_DIR} "; then
    hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "==> 正在下载 拾页 Desktop ${TAG} (${ARCH})..."
curl -fL --progress-bar "$DMG_URL" -o "$DMG_FILE"

echo "==> 正在挂载镜像并安装到 ${DEST}..."
hdiutil attach "$DMG_FILE" -nobrowse -quiet -mountpoint "$MOUNT_DIR"

SRC_APP="$(find "$MOUNT_DIR" -maxdepth 2 -name "*.app" | head -n 1)"
if [[ -z "$SRC_APP" ]]; then
  echo "错误：镜像中未找到 .app 应用包。" >&2
  exit 1
fi

# Close running instance if any
osascript -e 'tell application "拾页" to quit' >/dev/null 2>&1 || true
sleep 0.5

if [[ -w "/Applications" ]]; then
  rm -rf "$DEST"
  ditto "$SRC_APP" "$DEST"
  xattr -cr "$DEST" 2>/dev/null || true
  codesign --force --deep --sign - "$DEST" >/dev/null 2>&1 || true
else
  sudo rm -rf "$DEST"
  sudo ditto "$SRC_APP" "$DEST"
  sudo xattr -cr "$DEST" 2>/dev/null || true
  sudo codesign --force --deep --sign - "$DEST" >/dev/null 2>&1 || true
fi

echo "==> 安装完成！正在启动 拾页 Desktop ${TAG}..."
open "$DEST"
echo "✅ 拾页已安装到 ${DEST}，后续更新将在应用内自动热更生效。"
