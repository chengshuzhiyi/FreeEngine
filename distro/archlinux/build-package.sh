#!/bin/sh
# 在 Arch Linux / Arch Linux ARM 上原生构建 FreeKill 的 .pkg.tar.zst。
#
# 用法（在 Arch 容器内以 root 执行）：
#   sh distro/archlinux/build-package.sh
#
# 环境：
#   RELEASE_TAG  可选，形如 v0.5.28
#   OUT_DIR      输出目录，默认 /home/builder/out
#   BUILD_DIR    构建目录，默认 /home/builder/fk-arch
#   SOURCE_DIR   源码目录，默认脚本向上两级
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE_DIR=$(CDPATH= cd -- "${SOURCE_DIR:-$SCRIPT_DIR/../..}" && pwd)
. "$SOURCE_DIR/distro/build-version.sh"

FK_VER=$(fk_project_version "$SOURCE_DIR")
fk_check_release_tag "$FK_VER" "${RELEASE_TAG:-}"
FK_ARCH=$(uname -m)
case "$FK_ARCH" in
  amd64) FK_ARCH=x86_64 ;;
  arm64) FK_ARCH=aarch64 ;;
esac

OUT=${OUT_DIR:-/home/builder/out}
BUILD=${BUILD_DIR:-/home/builder/fk-arch}
PKGDIR="$BUILD/FreeKill-$FK_VER"

echo "[+] FreeKill v$FK_VER, arch=$FK_ARCH"

command -v makepkg >/dev/null 2>&1 || {
  echo '[x] 缺少 makepkg（请先安装 base-devel）' >&2
  exit 1
}

rm -rf "$BUILD"
mkdir -p "$BUILD" "$OUT" "$PKGDIR"

# 从当前工作区生成源码 tarball（包含子模块内容），避免依赖远端 tag
tar -C "$SOURCE_DIR" \
  --exclude=.git --exclude=build --exclude=.cnb --exclude='*.pkg.tar.*' \
  -cf - . | tar -C "$PKGDIR" -xf -
( cd "$BUILD" && tar -czf "FreeKill-$FK_VER.tar.gz" "FreeKill-$FK_VER" )

SHA256=$(sha256sum "$BUILD/FreeKill-$FK_VER.tar.gz" | awk '{print $1}')
sed -e "s/@PKGVER@/$FK_VER/g" -e "s/@SHA256@/$SHA256/g" \
  "$SCRIPT_DIR/PKGBUILD.template" > "$BUILD/PKGBUILD"

# makepkg 不允许 root 运行。CI 容器里用独立用户，本地非 root 时直接执行。
BUILD_USER=${BUILD_USER:-builder}
if [ "$(id -u)" -eq 0 ]; then
  if ! id "$BUILD_USER" >/dev/null 2>&1; then
    useradd -m "$BUILD_USER"
  fi
  chown -R "$BUILD_USER:$BUILD_USER" "$BUILD" "$OUT"
  echo "[+] makepkg（用户：$BUILD_USER）"
  su - "$BUILD_USER" -c "cd '$BUILD' && PKGDEST='$OUT' makepkg -f --noconfirm --nodeps"
else
  echo "[+] makepkg（当前用户）"
  ( cd "$BUILD" && PKGDEST="$OUT" makepkg -f --noconfirm --nodeps )
fi

PKG_FILE=$(find "$OUT" -maxdepth 1 -name "freekill-${FK_VER}-1-${FK_ARCH}.pkg.tar.*" -type f | head -1)
[ -n "$PKG_FILE" ] || {
  echo "[x] 未找到打包产物：$OUT/freekill-${FK_VER}-1-${FK_ARCH}.pkg.tar.*" >&2
  exit 1
}
echo "[+] 已生成：$PKG_FILE"
