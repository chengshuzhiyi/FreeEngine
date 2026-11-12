#!/bin/sh
# 整理构建产物为发布文件，并从 CHANGELOG.md 生成 .release_desc.md（发布说明）
#
# 用法：sh distro/linux-portable/package-release.sh
#   RELEASE_TAG    当前发布标签（如 v0.5.25）；缺失时取 git describe
#   SKIP_ANDROID   非空则跳过 APK 处理（只构建了桌面端时使用）
set -eu

ROOT_DIR="/root"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE_DIR=$(CDPATH= cd -- "${FK_SOURCE_DIR:-$SCRIPT_DIR/../..}" && pwd)

# 与 linux-build.sh 保持一致的架构名
FK_ARCH=${FK_ARCH:-$(uname -m 2>/dev/null || echo x86_64)}
case "$FK_ARCH" in
  amd64) FK_ARCH=x86_64 ;;
  arm64) FK_ARCH=aarch64 ;;
esac

CURRENT_TAG="${RELEASE_TAG:-$(git -C "$SOURCE_DIR" describe --tags --abbrev=0 2>/dev/null || true)}"
if [ -z "$CURRENT_TAG" ]; then
  echo '[x] 无法确定发布标签：请设置 RELEASE_TAG' >&2
  exit 1
fi
echo "[+] 发布标签：$CURRENT_TAG"

# -------------------------------
# 产物改名
# -------------------------------
cd "$ROOT_DIR"

DESKTOP_TARBALL="$ROOT_DIR/FreeKill-linux-$FK_ARCH.tar.gz"
if [ ! -f "$DESKTOP_TARBALL" ]; then
  echo "[x] 缺少构建产物：$DESKTOP_TARBALL" >&2
  exit 1
fi
cp "$DESKTOP_TARBALL" "./FreeKill-${CURRENT_TAG}-linux-$FK_ARCH.tar.gz"

if [ -z "${SKIP_ANDROID:-}" ]; then
  APK_SOURCE=$(ls "$ROOT_DIR"/*signed*.apk "$ROOT_DIR"/*.apk 2>/dev/null | head -1 || true)
  if [ -n "${APK_SOURCE:-}" ] && [ -f "$APK_SOURCE" ]; then
    cp "$APK_SOURCE" "./FreeKill-${CURRENT_TAG}.apk"
  else
    echo '[!] 未找到 APK，跳过 Android 产物' >&2
  fi
fi

ls -la ./"FreeKill-${CURRENT_TAG}"* || true

# -------------------------------
# 从 CHANGELOG.md 提取本次发布说明
# -------------------------------
git -C "$SOURCE_DIR" fetch --tags --force > /dev/null 2>&1 || true
PREV_TAG=$(git -C "$SOURCE_DIR" tag --sort=-creatordate |
  awk -v cur="$CURRENT_TAG" '$0==cur{found=1;next} found{print;exit}')
echo "[+] 当前标签：$CURRENT_TAG，上一标签：${PREV_TAG:-<first>}"

# 兼容 CHANGELOG 标题不写 v 前缀的写法（本仓库即 0.5.25 风格）
TAG_ALIASES="$CURRENT_TAG ${CURRENT_TAG#v} v${CURRENT_TAG#v}"
PREV_ALIASES="$PREV_TAG ${PREV_TAG#v} v${PREV_TAG#v}"

heading_line() {
  for candidate in $1; do
    [ -n "$candidate" ] || continue
    line=$(grep -Fxn "$candidate" "$SOURCE_DIR/CHANGELOG.md" 2>/dev/null | head -1 | cut -d: -f1)
    if [ -n "$line" ]; then
      printf '%s\n' "$line"
      return 0
    fi
  done
  return 1
}

DESC_FILE="$ROOT_DIR/.release_desc.md"
if [ -f "$SOURCE_DIR/CHANGELOG.md" ] && START=$(heading_line "$TAG_ALIASES"); then
  if END=$(heading_line "$PREV_ALIASES") && [ "$END" -gt "$START" ]; then
    sed -n "${START},$((END-1))p" "$SOURCE_DIR/CHANGELOG.md" > "$DESC_FILE"
  else
    sed -n "${START},\$p" "$SOURCE_DIR/CHANGELOG.md" > "$DESC_FILE"
  fi
else
  cp "$SOURCE_DIR/CHANGELOG.md" "$DESC_FILE"
fi
echo "[+] 发布说明：$(wc -l < "$DESC_FILE") 行"
