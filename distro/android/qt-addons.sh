#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Qt Android arm64-v8a release dependencies. Check the SDK and the APK against
# the same plugin list. Only "ensure" is allowed to install missing modules.
set -eu
action=$1
target=$2
case "$action" in
  check|ensure) ;;
  apk) contents=$(unzip -Z1 "$target") ;;
  *) echo "Usage: $0 check|ensure <android_arm64_v8a>  or  $0 apk <file.apk>" >&2; exit 2 ;;
esac

# Paths without .so describe SDK metadata and the Java part bundled into DEX.
# Shared libraries are flattened to lib/<abi>/ by androiddeployqt.
module() {
  package=$1
  shift
  incomplete=false
  for path do
    if [ "$action" = apk ]; then
      case "$path" in
        *.so) path="lib/arm64-v8a/${path##*/}" ;;
        *) continue ;;
      esac
      printf '%s\n' "$contents" | grep -Fxq "$path" && continue
    elif [ -f "$target/$path" ]; then
      continue
    fi
    echo "[!] $package 缺少 $path" >&2
    incomplete=true
  done
  if [ "$incomplete" = true ]; then
    missing="$missing $package"
  fi
}

check_modules() {
  missing=
  module qtwebview \
    lib/cmake/Qt6WebView/Qt6WebViewConfig.cmake \
    lib/Qt6WebView_arm64-v8a-android-dependencies.xml jar/QtAndroidWebView.jar \
    lib/libQt6WebView_arm64-v8a.so lib/libQt6WebViewQuick_arm64-v8a.so \
    plugins/webview/libplugins_webview_qtwebview_android_arm64-v8a.so \
    qml/QtWebView/qmldir qml/QtWebView/libqml_QtWebView_qtwebviewquickplugin_arm64-v8a.so
  module qtwebsockets \
    lib/cmake/Qt6WebSockets/Qt6WebSocketsConfig.cmake lib/libQt6WebSockets_arm64-v8a.so \
    qml/QtWebSockets/qmldir qml/QtWebSockets/libqml_QtWebSockets_qmlwebsocketsplugin_arm64-v8a.so
  module qtquick3d \
    lib/Qt6Quick3DAssetImport_arm64-v8a-android-dependencies.xml \
    lib/libQt6Quick3DAssetImport_arm64-v8a.so lib/libQt6Quick3DAssetUtils_arm64-v8a.so \
    qml/QtQuick3D/qmldir qml/QtQuick3D/libqml_QtQuick3D_qquick3dplugin_arm64-v8a.so \
    qml/QtQuick3D/AssetUtils/libqml_QtQuick3D_AssetUtils_qtquick3dassetutilsplugin_arm64-v8a.so \
    qml/QtQuick3D/Particles3D/libqml_QtQuick3D_Particles3D_qtquick3dparticles3dplugin_arm64-v8a.so \
    plugins/assetimporters/libplugins_assetimporters_assimp_arm64-v8a.so
  module qtquick3dphysics \
    qml/QtQuick3D/Physics/qmldir \
    qml/QtQuick3D/Physics/libqml_QtQuick3D_Physics_qquick3dphysicsplugin_arm64-v8a.so
  module qtquicktimeline \
    qml/QtQuick/Timeline/qmldir \
    qml/QtQuick/Timeline/libqml_QtQuick_Timeline_qtquicktimelineplugin_arm64-v8a.so
  module qtimageformats plugins/imageformats/libplugins_imageformats_qwebp_arm64-v8a.so
  module qtdeclarative \
    qml/QtQuick/Particles/libqml_QtQuick_Particles_particlesplugin_arm64-v8a.so \
    qml/QtQuick/VectorImage/libqml_QtQuick_VectorImage_qquickvectorimageplugin_arm64-v8a.so
}

check_modules
if [ "$action" = ensure ] && [ -n "$missing" ]; then
  target=$(CDPATH= cd -- "$target" && pwd)
  prefix=$(dirname "$(dirname "$target")")
  version=$(basename "$(dirname "$target")")
  if [ "${target##*/}" != android_arm64_v8a ] ||
     [ ! -f "$target/lib/cmake/Qt6/Qt6Config.cmake" ] ||
     [ "${QT_VERSION:-$version}" != "$version" ]; then
    echo "[x] 请检查 QT_ROOT_DIR 和 QT_VERSION，无法为 $target 选择同版 Android Qt。" >&2
    exit 1
  fi
  case "$missing " in
    *" qtdeclarative "*) echo "[x] Qt 基础包 qtdeclarative 不完整，请重建 CI 镜像。" >&2; exit 1 ;;
  esac
  if ! command -v aqt >/dev/null 2>&1; then
    echo "[x] 未找到 aqt，无法补装$missing。请运行 CNB 的“构建 CI 镜像”后重试。" >&2
    exit 1
  fi
  echo "[+] 为 Android Qt $version 补装$missing"
  # All words in $missing are fixed module names from check_modules.
  # shellcheck disable=SC2086
  aqt install-qt linux android "$version" android_arm64_v8a \
    --noarchives -m $missing -O "$prefix" --timeout 300 || {
      echo "[x] Qt 扩展安装失败。请检查镜像网络，或重建 CI 镜像。" >&2
      exit 1
    }
  check_modules
fi
if [ -n "$missing" ]; then
  if [ "$action" = apk ]; then
    echo "[x] APK 打包不完整，请检查 androiddeployqt 的依赖和 QML 扫描结果。缺失模块为$missing" >&2
  else
    echo "[x] Android Qt 安装不完整，缺失模块为$missing" >&2
  fi
  exit 1
fi
echo "[+] Android Qt 扩展检查通过：$target"
