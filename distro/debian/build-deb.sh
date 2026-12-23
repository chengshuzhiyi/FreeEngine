#!/bin/sh
# 在 Debian 13 (trixie) 里原生编译 FreeKill 并打成一个 .deb。
#
# 特点：
#   - 使用系统 Qt 6.8.2，不把 Qt 塞进 deb（比便携包小很多）
#   - Debian 13 的 qt6-base-private-dev 缺 Qt6GuiPrivateConfig.cmake，脚本会补 shim
#   - Debian 13 的 qt6-declarative 编译了但不安装 FluentWinUI3，脚本会从同版本
#     官方 Qt 6.8.2 里取出该 QML 模块并合并进同一个 deb（不再需要第二个包）
#   - 主程序仍装到 /usr/bin/FreeKill（程序内部硬编码该路径）
#
# 环境：
#   RELEASE_TAG   可选，形如 v0.5.28；提供时校验版本
#   FK_ARCH       可选，默认 dpkg --print-architecture
#   OUT_DIR       输出目录，默认 /root
#   WORK_DIR      构建目录，默认 /root/freekill-deb
#   FLUENT_QT_ROOT 可选，已有 Qt 6.8.2 根目录（含 qml/QtQuick/Controls/FluentWinUI3）
#   SKIP_DEPS     非空则跳过 apt 安装
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE_DIR=$(CDPATH= cd -- "${FK_SOURCE_DIR:-$SCRIPT_DIR/../..}" && pwd)
. "$SOURCE_DIR/distro/build-version.sh"

FK_VER=$(fk_project_version "$SOURCE_DIR")
fk_check_release_tag "$FK_VER" "${RELEASE_TAG:-}"
FK_ARCH=${FK_ARCH:-$(dpkg --print-architecture)}
JOBS=$(nproc 2>/dev/null || echo 4)
OUT=${OUT_DIR:-/root}
WORK=${WORK_DIR:-/root/freekill-deb}
PKG="$WORK/pkg"
SRC="$WORK/src"
QT_VER=$(qmake6 -query QT_VERSION 2>/dev/null || echo 6.8.2)
MULTIARCH=""

echo "[+] FreeKill v$FK_VER, arch=$FK_ARCH, Qt=$QT_VER"

if [ -z "${SKIP_DEPS:-}" ]; then
  echo "[+] 安装 Debian 构建依赖"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y --no-install-recommends \
    build-essential cmake ninja-build swig pkg-config ca-certificates git \
    qt6-base-dev qt6-base-private-dev qt6-declarative-dev qt6-multimedia-dev \
    qt6-5compat-dev qt6-shadertools-dev qt6-tools-dev qt6-l10n-tools qt6-svg-dev \
    libgit2-dev liblua5.4-dev libsqlite3-dev libssl-dev libreadline-dev \
    libgl1-mesa-dev libxkbcommon-dev patchelf python3 python3-venv python3-pip
fi
MULTIARCH=$(dpkg-architecture -qDEB_HOST_MULTIARCH)
QT_VER=$(qmake6 -query QT_VERSION 2>/dev/null || echo "$QT_VER")

# ---- Debian 缺 Qt6GuiPrivateConfig.cmake ----
install -Dm644 "$SCRIPT_DIR/Qt6GuiPrivateConfig.cmake" \
  "/usr/lib/$MULTIARCH/cmake/Qt6GuiPrivate/Qt6GuiPrivateConfig.cmake"
install -Dm644 "$SCRIPT_DIR/Qt6GuiPrivateConfigVersion.cmake" \
  "/usr/lib/$MULTIARCH/cmake/Qt6GuiPrivate/Qt6GuiPrivateConfigVersion.cmake"
# 模板里写的是 Debian 13 的 6.8.2；按实际 Qt 版本替换
sed -i "s/6\.8\.2/$QT_VER/g" \
  "/usr/lib/$MULTIARCH/cmake/Qt6GuiPrivate/Qt6GuiPrivateConfig.cmake" \
  "/usr/lib/$MULTIARCH/cmake/Qt6GuiPrivate/Qt6GuiPrivateConfigVersion.cmake"

# ---- 取同版本 Qt 的 FluentWinUI3 模块 ----
if [ -z "${FLUENT_QT_ROOT:-}" ]; then
  case "$FK_ARCH" in
    amd64) AQT_HOST=linux;       AQT_KIT=linux_gcc_64;    AQT_DIR=gcc_64 ;;
    arm64) AQT_HOST=linux_arm64; AQT_KIT=linux_gcc_arm64; AQT_DIR=gcc_arm64 ;;
    *) echo "[x] 不支持的架构：$FK_ARCH" >&2; exit 1 ;;
  esac
  FLUENT_QT_ROOT="/root/fk-qt-$FK_ARCH"
  FLUENT_QML="$FLUENT_QT_ROOT/$QT_VER/$AQT_DIR/qml/QtQuick/Controls/FluentWinUI3"
  if [ ! -f "$FLUENT_QML/qmldir" ]; then
    echo "[+] 下载 Qt $QT_VER qtdeclarative（仅取 FluentWinUI3）"
    if [ ! -x /root/fk-aqt-venv/bin/aqt ]; then
      python3 -m venv /root/fk-aqt-venv
      /root/fk-aqt-venv/bin/pip -q install aqtinstall
    fi
    /root/fk-aqt-venv/bin/aqt install-qt "$AQT_HOST" desktop "$QT_VER" "$AQT_KIT" \
      --archives qtdeclarative -O "$FLUENT_QT_ROOT"
  fi
  FLUENT_LIB="$FLUENT_QT_ROOT/$QT_VER/$AQT_DIR/lib"
else
  FLUENT_QML=$(find "$FLUENT_QT_ROOT" -path '*/qml/QtQuick/Controls/FluentWinUI3' -type d | head -1)
  FLUENT_LIB=$(find "$FLUENT_QT_ROOT" -path '*/lib/libQt6QuickControls2FluentWinUI3StyleImpl.so.*' -type f | head -1)
  FLUENT_LIB=$(dirname "${FLUENT_LIB:-/nonexistent}")
fi
[ -f "$FLUENT_QML/qmldir" ] || {
  echo "[x] 找不到 FluentWinUI3 模块：$FLUENT_QML" >&2
  exit 1
}

# ---- 构建 ----
echo "[+] 准备源码"
rm -rf "$WORK"
mkdir -p "$WORK" "$PKG" "$SRC"
tar -C "$SOURCE_DIR" \
  --exclude=.git --exclude=build --exclude=.cnb --exclude='*.pkg.tar.*' \
  -cf - . | tar -C "$SRC" -xf -
rm -rf "$SRC/include/libgit2"
printf '%s\n' "$FK_VER" > "$SRC/fk_ver"

echo "[+] cmake 配置 / 编译"
cmake -S "$SRC" -B "$SRC/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=MinSizeRel \
  -DCMAKE_INSTALL_PREFIX=/ \
  -DLUA_INCLUDE_DIR=/usr/include/lua5.4
cmake --build "$SRC/build" --parallel "$JOBS"

echo "[+] 安装到 $PKG"
DESTDIR="$PKG" cmake --install "$SRC/build" --config Release

SHARE="$PKG/usr/share/FreeKill"
cp -a "$SRC/ltk" "$SRC/LunarLtk" "$SHARE/"
cp -a "$SRC/waiting_tips.txt" "$SHARE/waiting_tips.txt"
[ -f "$SRC/freekill.server.config.json.example" ] && \
  cp -a "$SRC/freekill.server.config.json.example" "$SHARE/"
if [ -d "$SRC/build/qml/Spine" ]; then
  mkdir -p "$SHARE/qml"
  cp -a "$SRC/build/qml/Spine" "$SHARE/qml/"
fi
mkdir -p "$PKG/usr/lib/freekill"
install -Dm755 "$SRC/build/libsoloud.so" "$PKG/usr/lib/freekill/libsoloud.so"
patchelf --set-rpath '$ORIGIN/../lib/freekill' "$PKG/usr/bin/FreeKill"

# ---- 合并 FluentWinUI3（用户要求不再拆成第二个 deb）----
echo "[+] 合并 FluentWinUI3 QML 模块"
QMLDIR="$PKG/usr/lib/$MULTIARCH/qt6/qml/QtQuick/Controls"
mkdir -p "$QMLDIR"
cp -a "$FLUENT_QML" "$QMLDIR/"
IMPL="$QMLDIR/FluentWinUI3/impl"
cp -a "$FLUENT_LIB/libQt6QuickControls2FluentWinUI3StyleImpl.so.$QT_VER" "$IMPL/" 2>/dev/null || \
  cp -a "$FLUENT_LIB"/libQt6QuickControls2FluentWinUI3StyleImpl.so.* "$IMPL/"
STYLE_IMPL=$(find "$IMPL" -name 'libQt6QuickControls2FluentWinUI3StyleImpl.so.*' -type f | head -1)
ln -sfn "$(basename "$STYLE_IMPL")" "$IMPL/libQt6QuickControls2FluentWinUI3StyleImpl.so.6"
patchelf --set-rpath '$ORIGIN' \
  "$IMPL/libqtquickcontrols2fluentwinui3styleimplplugin.so"
# 引擎自带的 QML 已不再 import FluentWinUI3（该模块只有 Windows 套件提供，
# 缺模块时整页会加载失败，会破坏 Android/iOS），但桌面端扩展包（如 glory_days）
# 仍可能用到它，所以继续合并进 deb。这里校验"模块确实进了包"，而不是源码里的 import。
[ -f "$QMLDIR/FluentWinUI3/qmldir" ] || {
  echo '[x] 合并后的 deb 缺少 FluentWinUI3 模块，拒绝打包' >&2
  exit 1
}

# ---- desktop / 图标 / 文档 ----
DESKTOP="$PKG/usr/share/applications/freekill.desktop"
[ -f "$DESKTOP" ] && sed -i '1{/^#!/d}' "$DESKTOP"
mkdir -p "$PKG/usr/games"
ln -sfn ../bin/FreeKill "$PKG/usr/games/freekill"

DOC="$PKG/usr/share/doc/freekill"
mkdir -p "$DOC"
cat > "$DOC/copyright" <<'EOF'
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: FreeKill
Source: https://cnb.cool/chunfeng.wanyi/FreeEngine

Files: *
Copyright: 2022-2026 FreeKill contributors
License: GPL-3+
EOF
cat > /tmp/fk-changelog <<EOF
freekill ($FK_VER-1) trixie; urgency=medium

  * Build from FreeEngine v$FK_VER for Debian 13 (trixie) $FK_ARCH.

 -- FreeEngine CI <ci@cnb.cool>  Mon, 07 Dec 2026 00:00:00 +0000
EOF
gzip -9 -n -c /tmp/fk-changelog > "$DOC/changelog.Debian.gz"

MAN="$PKG/usr/share/man/man1"
mkdir -p "$MAN"
cat > /tmp/freekill.1 <<'EOF'
.TH FREEKILL 1 "2026-12-07" "freekill" "User Commands"
.SH NAME
freekill \- Bang!-like open-source card game
.SH SYNOPSIS
.B FreeKill
.SH DESCRIPTION
FreeKill is a Bang!-like open-source card game. On first start it copies its
assets to ~/.local/share/FreeKill and runs from there.
.SH SEE ALSO
https://cnb.cool/chunfeng.wanyi/FreeEngine
EOF
gzip -9 -n -c /tmp/freekill.1 > "$MAN/freekill.1.gz"
ln -sfn freekill.1.gz "$MAN/FreeKill.1.gz"

# ---- Depends ----
QML_DEPS="qml6-module-qtquick, qml6-module-qtquick-controls, qml6-module-qtquick-layouts, qml6-module-qtquick-dialogs, qml6-module-qtquick-window, qml6-module-qtquick-shapes, qml6-module-qtmultimedia, qml6-module-qt5compat-graphicaleffects, qml6-module-qt-labs-qmlmodels, qml6-module-qt-labs-folderlistmodel"
mkdir -p "$WORK/debian"
cat > "$WORK/debian/control" <<'EOF'
Source: freekill
Section: games
Priority: optional
Maintainer: FreeEngine CI <ci@cnb.cool>
Build-Depends: debhelper-compat (= 13)
Standards-Version: 4.7.0

Package: freekill
Architecture: any
Depends: ${shlibs:Depends}, ${misc:Depends}
Description: placeholder
 placeholder
EOF
cd "$WORK"
SHLIBS=$(dpkg-shlibdeps -O -l"$PKG/usr/lib/freekill" --ignore-missing-info \
  "$PKG/usr/bin/FreeKill" "$PKG/usr/lib/freekill/libsoloud.so" 2>/dev/null \
  | sed -n 's/^shlibs:Depends=//p')
DEPS="${SHLIBS}, qt6-qpa-plugins, qt6-declarative-private-abi (= $QT_VER), $QML_DEPS"

INSTALLED_SIZE=$(du -sk "$PKG/usr" | cut -f1)
mkdir -p "$PKG/DEBIAN"
cat > "$PKG/DEBIAN/control" <<EOF
Package: freekill
Version: $FK_VER-1
Architecture: $FK_ARCH
Maintainer: FreeEngine CI <ci@cnb.cool>
Section: games
Priority: optional
Installed-Size: $INSTALLED_SIZE
Depends: $DEPS
Recommends: qt6-wayland, qt6-svg-plugins, qt6-gtk-platformtheme
Description: Bang!-like open-source card game
 FreeKill (FreeEngine) is a Bang!-like open-source card game. It bundles the
 client, single-player server and Lua/QML game packages. This package also
 contains the FluentWinUI3 Qt Quick Controls style that Debian 13 ships in
 source but not in its binary packages.
EOF

find "$PKG" -type d -exec chmod 755 {} +
find "$PKG" -type f -exec chmod 644 {} +
chmod 755 "$PKG/usr/bin/FreeKill"
find "$PKG" -name '*.so*' -type f -exec chmod 644 {} +
# QML 插件只需可读；dlopen 不需要执行位

DEB="$OUT/freekill_${FK_VER}-1_${FK_ARCH}.deb"
mkdir -p "$OUT"
dpkg-deb --build --root-owner-group "$PKG" "$DEB"
echo "[+] 已生成：$DEB"
dpkg-deb -I "$DEB" | sed -n '1,25p'
