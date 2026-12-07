#!/bin/sh
# 用 aqtinstall 安装 FreeKill 需要的 Qt 最小子集
#
# 用法：sh distro/install-qt.sh <desktop|android> <安装根目录>
#   sh distro/install-qt.sh desktop /opt/Qt
#   sh distro/install-qt.sh android /opt/Qt
#
# 可用环境变量：
#   QT_VERSION        默认 6.10.3
#   QT_HOST_ARCH      桌面架构，默认 linux_gcc_64
#   QT_ANDROID_ARCH   Android 架构，默认 android_arm64-v8a
#
# 只装 qtbase / qtdeclarative / qttools 及其必需附加模块（multimedia / 5compat /
# shadertools / svg / icu / translations），跳过 webengine 等数百 MB 的无用模块。
set -eu

TARGET=${1:?用法: install-qt.sh <desktop|android> <安装根目录>}
QT_DIR=${2:?缺少安装根目录}

QT_VERSION=${QT_VERSION:-6.10.3}
QT_ANDROID_ARCH=${QT_ANDROID_ARCH:-android_arm64-v8a}

# 桌面架构：aqt 的 kit 名为 linux_gcc_64 / linux_gcc_arm64
if [ -z "${QT_HOST_ARCH:-}" ]; then
  case "$(uname -m 2>/dev/null)" in
    aarch64|arm64) QT_HOST_ARCH=linux_gcc_arm64 ;;
    *)             QT_HOST_ARCH=linux_gcc_64 ;;
  esac
fi
# 安装目录名：gcc_64 / gcc_arm64
QT_HOST_DIR=${QT_HOST_ARCH#linux_}

# 与 CMakeLists.txt 的 REQUIRED_QT_VERSION 保持一致，避免装完才在配置阶段失败
MIN_VERSION=${REQUIRED_QT_VERSION:-6.8}
if [ "$(printf '%s\n%s\n' "$MIN_VERSION" "$QT_VERSION" | sort -V | head -1)" != "$MIN_VERSION" ]; then
  echo "[x] QT_VERSION=$QT_VERSION 低于最低要求 $MIN_VERSION" >&2
  exit 1
fi

case "$TARGET" in
  desktop)
    ARCH=$QT_HOST_ARCH
    TARGET_DIR="$QT_DIR/$QT_VERSION/$QT_HOST_DIR"
    # aqt 的 host 名：x86_64 用 linux，aarch64 用 linux_arm64
    case "$QT_HOST_ARCH" in
      linux_gcc_arm64) AQT_HOST=linux_arm64 ;;
      *)               AQT_HOST=linux ;;
    esac
    echo "[*] 宿主机架构：$(uname -m 2>/dev/null)，Qt kit：$QT_HOST_DIR"
    ;;
  android)
    ARCH=$QT_ANDROID_ARCH
    AQT_HOST=linux
    TARGET_DIR="$QT_DIR/$QT_VERSION/android_arm64_v8a"
    ;;
  *)
    echo "未知目标：$TARGET（只支持 desktop / android）" >&2
    exit 1
    ;;
esac

# 已装过就跳过，配合 docker.volumes 缓存可让后续构建秒过
if [ -f "$TARGET_DIR/lib/cmake/Qt6/Qt6Config.cmake" ]; then
  echo "[*] Qt $QT_VERSION $TARGET 已存在，跳过安装：$TARGET_DIR"
  exit 0
fi

if ! command -v aqt > /dev/null 2>&1; then
  python3 -m pip install --break-system-packages -q aqtinstall
fi

echo "[+] 安装 Qt $QT_VERSION $TARGET（$ARCH）到 $QT_DIR"

# --archives 会完全覆盖默认清单，以下每一项都是必需的：
#   qtbase         Core/Gui/Widgets/Network/Concurrent + GuiPrivate 私有头
#   qtdeclarative  Qml/Quick/QuickControls2
#   qtshadertools  编译期着色器烘焙（qt_add_shaders）
#   qtmultimedia   Multimedia（音效、音频）
#   qt5compat      Qt5Compat.GraphicalEffects（QML 用到）
#   qtsvg          图标渲染，缺了界面会缺图标
#   icu            Qt6 运行时强依赖，缺了会启动崩溃
#   qttools        lrelease / LinguistTools（翻译文件）
#   qttranslations Qt 自身控件的中文翻译
# Android 目标额外需要 android_arm64_v8a 的预编译产物
if [ "$TARGET" = "android" ]; then
  AQT_ARCHIVES="qtbase qtdeclarative qtshadertools qtmultimedia qt5compat qtsvg icu qttools qttranslations"
else
  AQT_ARCHIVES="qtbase qtdeclarative qtshadertools qtmultimedia qt5compat qtsvg icu qttools qttranslations"
fi

# shellcheck disable=SC2086
aqt install-qt "$AQT_HOST" "$TARGET" "$QT_VERSION" "$ARCH" \
  -m qtmultimedia qt5compat qtshadertools \
  --archives $AQT_ARCHIVES \
  --timeout 3600 \
  -O "$QT_DIR"

if [ ! -f "$TARGET_DIR/lib/cmake/Qt6/Qt6Config.cmake" ]; then
  echo "[x] Qt 安装后仍找不到 $TARGET_DIR/lib/cmake/Qt6/Qt6Config.cmake" >&2
  exit 1
fi
echo "[*] Qt 就绪：$TARGET_DIR"
