#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# 构建 iOS 真机版 FreeEngine 并打包未签名 IPA。
#
# 用法：distro/ios/build-ios.sh [源码目录] [输出目录]
# 必需环境：
#   QT_IOS_ROOT   Qt for iOS 套件（.../<ver>/ios）
#   QT_HOST_PATH  同版本宿主 Qt（.../<ver>/macos）
#   FK_IOS_DEPS   distro/ios/build-deps.sh 产出的前缀目录
# 可选环境：
#   QT_VERSION（默认 6.10.3）、IOS_MIN_VERSION（默认 16.0）、FK_JOBS（默认 3）
set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${1:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
OUT=${2:-$SRC/dist-ios}
BUILD_DIR=${FK_IOS_BUILD_DIR:-$SRC/build-ios}

: "${QT_IOS_ROOT:?缺少 QT_IOS_ROOT（Qt for iOS 套件目录）}"
: "${QT_HOST_PATH:?缺少 QT_HOST_PATH（同版本宿主 Qt 目录）}"
: "${FK_IOS_DEPS:?缺少 FK_IOS_DEPS（先运行 distro/ios/build-deps.sh）}"
QT_VERSION=${QT_VERSION:-6.10.3}
MIN=${IOS_MIN_VERSION:-16.0}
JOBS=${FK_JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 3)}

[[ -x "$QT_IOS_ROOT/bin/qt-cmake" ]] || { echo "[x] 找不到 $QT_IOS_ROOT/bin/qt-cmake" >&2; exit 1; }
[[ -x "$QT_HOST_PATH/bin/qsb" ]] || { echo "[x] 找不到 $QT_HOST_PATH/bin/qsb（Qt 版本不匹配？）" >&2; exit 1; }
[[ -f "$FK_IOS_DEPS/lib/liblua.a" ]] || { echo "[x] $FK_IOS_DEPS 缺少 liblua.a" >&2; exit 1; }

# 资源铺设、IPA 校验、附件上传都依赖 python3。
# macOS 的 python3 由 Xcode Command Line Tools 提供，装了 Xcode 即存在；这里提前拦，避免编到一半才失败。
command -v python3 >/dev/null 2>&1 || {
  echo '[x] 缺少 python3（Xcode Command Line Tools 自带：xcode-select --install）' >&2
  exit 1
}
# 构建期用 swig 生成 src/swig/freekill-wrap.cxx（生成物不入库）
command -v swig >/dev/null 2>&1 || {
  echo '[x] 缺少 swig（macOS 上可用 brew install swig 安装）' >&2
  exit 1
}
# 用 sips 从仓库 image/icon.png 生成 iOS AppIcon 资源目录
command -v sips >/dev/null 2>&1 || {
  echo '[x] 缺少 sips（macOS 系统自带，用于生成 AppIcon 图标）' >&2
  exit 1
}
[ -f "$SRC/image/icon.png" ] || {
  echo "[x] 找不到应用图标：$SRC/image/icon.png" >&2
  exit 1
}
python3 -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 8) else 1)' || {
  echo '[x] 需要 Python 3.8 及以上（当前：'"$(python3 -V 2>&1)"'）' >&2
  exit 1
}

# Qt iOS 套件必须齐备这些 CMake 包，缺一个都会在编译中段才炸，这里提前给结论
missing=""
for module in Qt6Core Qt6Gui Qt6Qml Qt6Quick Qt6QuickControls2 Qt6Multimedia Qt6Svg Qt6ShaderTools Qt6Core5Compat; do
  [ -d "$QT_IOS_ROOT/lib/cmake/$module" ] || missing="$missing $module"
done
if [ -n "$missing" ]; then
  echo "[x] Qt iOS 套件缺少模块：$missing" >&2
  echo "    用 aqt 安装时追加 --modules qtmultimedia qtshadertools qt5compat qtimageformats qtwebview" >&2
  exit 1
fi
HAS_WEBVIEW=1
if [ ! -d "$QT_IOS_ROOT/lib/cmake/Qt6WebView" ]; then
  HAS_WEBVIEW=0
  echo '[!] 未安装 Qt WebView：网页组件相关页面在 iOS 上会报模块缺失'
fi

# Spine 渲染节点依赖 GuiPrivate 的 <rhi/qrhi.h>，套件必须带私有头。
# 注意：macOS 自带 BSD find 不支持 -maxdepth，不能用 find 判断，改用 shell 通配。
gui_private=0
for probe in \
  "$QT_IOS_ROOT/lib/cmake/Qt6GuiPrivate" \
  "$QT_IOS_ROOT/include/QtGui/"*/QtGui/rhi/qrhi.h \
  "$QT_IOS_ROOT/include/QtGui/"*/QtGui/private \
  "$QT_IOS_ROOT/include/QtGui/rhi/qrhi.h"; do
  if [ -e "$probe" ]; then
    gui_private=1
    break
  fi
done
if [ "$gui_private" -eq 0 ]; then
  echo '[x] Qt iOS 套件缺少 Gui 私有头（Spine 渲染依赖），请换用完整套件' >&2
  exit 1
fi

# 静态 Qt 的 QML 插件由引导文件的 import 驱动链接，必须按当前源码重新生成
BOOTSTRAP="$BUILD_DIR/generated/ImportBootstrap.qml"
echo '[1/4] 生成 QML 插件引导与 AppIcon 资源目录'
BOOTSTRAP_ARGS=("$SRC" -o "$BOOTSTRAP")
if [ "$HAS_WEBVIEW" -eq 0 ]; then
  # 套件没有 WebView 时不能把 QtWebView 写进引导文件，否则插件扫描/链接阶段会找不到模块
  BOOTSTRAP_ARGS+=(--exclude QtWebView)
fi
python3 "$SCRIPT_DIR/gen-import-bootstrap.py" "${BOOTSTRAP_ARGS[@]}"

# iOS 13+ 需要 Asset Catalog 才能可靠显示桌面图标：从仓库 image/icon.png 生成 1024 图标，
# 交给 Xcode 的 actool 编译成 Assets.car（Xcode 14+ 只需一张 1024x1024）
ASSETS_CATALOG="$BUILD_DIR/generated/Assets.xcassets"
APPICON_SET="$ASSETS_CATALOG/AppIcon.appiconset"
mkdir -p "$APPICON_SET"
sips -z 1024 1024 "$SRC/image/icon.png" --out "$APPICON_SET/AppIcon1024x1024.png" >/dev/null
cat > "$APPICON_SET/Contents.json" <<'JSON'
{
  "images": [
    {
      "filename": "AppIcon1024x1024.png",
      "idiom": "universal",
      "platform": "ios",
      "size": "1024x1024"
    }
  ],
  "info": {
    "author": "xcode",
    "version": 1
  }
}
JSON

echo '[2/4] CMake 配置（Xcode / iphoneos / arm64）'
cmake -S "$SRC" -B "$BUILD_DIR" -G Xcode \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  "-DCMAKE_TOOLCHAIN_FILE=$QT_IOS_ROOT/lib/cmake/Qt6/qt.toolchain.cmake" \
  "-DQT_HOST_PATH=$QT_HOST_PATH" \
  "-DFK_IOS_DEPS=$FK_IOS_DEPS" \
  "-DFK_IOS_QML_BOOTSTRAP=$BOOTSTRAP" \
  "-DFK_IOS_ASSET_CATALOG=$ASSETS_CATALOG" \
  "-DREQUIRED_QT_VERSION=$QT_VERSION" \
  -DCMAKE_OSX_SYSROOT=iphoneos \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  "-DCMAKE_OSX_DEPLOYMENT_TARGET=$MIN" \
  "-DOPENSSL_ROOT_DIR=$FK_IOS_DEPS" \
  -DOPENSSL_USE_STATIC_LIBS=TRUE \
  "-DLUA_INCLUDE_DIR=$FK_IOS_DEPS/include" \
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO

echo '[3/4] 编译'
cmake --build "$BUILD_DIR" --config Release --parallel "$JOBS" -- \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO

APP="$BUILD_DIR/Release-iphoneos/FreeKill.app"
[[ -d "$APP" ]] || { echo "[x] 未找到真机产物：$APP" >&2; exit 1; }

echo '[4/4] 铺设资源并打包未签名 IPA'
# 上一次构建残留的 fk-data 会让铺设脚本拒绝覆盖，先清掉
rm -rf "$APP/fk-data"
python3 "$SCRIPT_DIR/prepare-assets.py" "$SRC" "$APP/fk-data" "$QT_HOST_PATH"
python3 "$SCRIPT_DIR/package-ipa.py" "$APP" "$OUT" "$SRC"
