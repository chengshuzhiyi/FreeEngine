#!/bin/sh
# 定位 Qt6（优先 QT_ROOT_DIR / Qt6_DIR / CMAKE_PREFIX_PATH / 常见的 aqt 安装路径）。
# 不接受低于 REQUIRED_QT_VERSION（默认 6.8）的版本：
# Ubuntu 24.04 仓库自带的 qt6 是 6.4.2，CMake 配置阶段必然失败，这里提前报错。
fk_locate_qt() {
  fk_min=${REQUIRED_QT_VERSION:-6.8}
  # aqt 的 kit 名：x86_64 为 gcc_64，aarch64 为 gcc_arm64
  fk_kit=gcc_64
  case "$(uname -m 2>/dev/null)" in
    aarch64|arm64) fk_kit=gcc_arm64 ;;
  esac
  for fk_candidate in "${QT_ROOT_DIR:-}" "${Qt6_DIR:+$Qt6_DIR/../../..}" \
      "${CMAKE_PREFIX_PATH:-}" "/opt/Qt/6.10.3/$fk_kit" "/opt/Qt/6.8.3/$fk_kit" /usr; do
    [ -n "$fk_candidate" ] || continue
    fk_candidate=$(CDPATH= cd -- "$fk_candidate" 2>/dev/null && pwd) || continue
    [ -d "$fk_candidate/lib/cmake/Qt6" ] || continue
    fk_prefix=$fk_candidate
    break
  done

  if [ -z "${fk_prefix:-}" ]; then
    echo '[x] 未找到 Qt6，请用 aqtinstall 安装并设置 QT_ROOT_DIR' >&2
    exit 1
  fi

  # 读取 Qt6CoreConfigVersion.cmake 中的版本号做下限校验
  fk_ver=$(sed -n 's/^set(PACKAGE_VERSION "\([0-9.]*\)")/\1/p' \
    "$fk_prefix/lib/cmake/Qt6/Qt6ConfigVersion.cmake" 2>/dev/null | head -1)
  if [ -n "$fk_ver" ]; then
    fk_lower=$(printf '%s\n%s\n' "$fk_min" "$fk_ver" | sort -V | head -1)
    if [ "$fk_lower" != "$fk_min" ] && [ "$fk_ver" != "$fk_min" ]; then
      echo "[x] Qt 版本过低：$fk_ver < $fk_min（$fk_prefix）" >&2
      echo '    请用 aqtinstall 安装 Qt 6.8+，例如：' >&2
      echo '    aqt install-qt linux desktop 6.10.3 linux_gcc_64 -m qtmultimedia qt5compat qtshadertools qtquick3d qtquick3dphysics qtquicktimeline qtimageformats qtwebsockets' >&2
      exit 1
    fi
    echo "[+] 使用 Qt6 $fk_ver：$fk_prefix"
  else
    echo "[+] 使用 Qt6：$fk_prefix"
  fi

  export QT_ROOT_DIR=$fk_prefix
  export CMAKE_PREFIX_PATH="$fk_prefix${CMAKE_PREFIX_PATH:+:$CMAKE_PREFIX_PATH}"
  export PATH="$fk_prefix/bin:$PATH"
  export LD_LIBRARY_PATH="$fk_prefix/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
}

# 系统多架构目录名：x86_64-linux-gnu / aarch64-linux-gnu
fk_multiarch() {
  if command -v gcc > /dev/null 2>&1; then
    gcc -dumpmachine 2>/dev/null && return
  fi
  case "$(uname -m 2>/dev/null)" in
    aarch64|arm64) echo aarch64-linux-gnu ;;
    *) echo x86_64-linux-gnu ;;
  esac
}

# 查询 Qt 的 QML 模块安装目录
fk_qt_qml_install() (
  qtpaths6 --query QT_INSTALL_QML 2>/dev/null ||
    qtpaths --query QT_INSTALL_QML 2>/dev/null ||
    echo "${QT_ROOT_DIR:-/usr}/lib/$(fk_multiarch)/qt6/qml"
)

# 复制 Qt 运行时：Qt 库 + 插件 + 全部 QML 模块（自包含发行包）
# $1 目标 lib 目录  $2 Qt 的 QT_INSTALL_QML  $3 可执行文件
fk_deploy_qt_runtime() (
  fk_dest=$1
  fk_qml_dir=$2
  fk_exe=$3
  fk_qt_lib=${QT_ROOT_DIR:-/usr}/lib
  [ -d "$fk_qt_lib" ] || fk_qt_lib=/usr/lib/$(fk_multiarch)

  mkdir -p "$fk_dest/plugins" "$fk_dest/qml"

  # 便携包追求“解压即用”，Qt 库整包带上，避免 QML/插件间接依赖缺库。
  cp -a "$fk_qt_lib"/libQt6*.so* "$fk_dest/" 2>/dev/null || true
  # aqt 的 icu 归档在 Qt 根目录 lib 下；缺 ICU 会在启动时直接崩溃。
  cp -a "$fk_qt_lib"/libicu*.so* "$fk_dest/" 2>/dev/null || true

  # 插件目录：系统 Qt、aqt、以及 aqt 的 lib 内布局都兼容
  for fk_plugin_dir in \
      "${QT_ROOT_DIR:-}/plugins" \
      "$fk_qt_lib/plugins" \
      "$fk_qt_lib/qt6/plugins"; do
    [ -d "$fk_plugin_dir" ] || continue
    for fk_plugin in platforms imageformats assetimporters iconengines platformthemes \
        platforminputcontexts wayland-shell-integration \
        wayland-decoration-client wayland-graphics-integration-client \
        tls networkinformation generic xcbglintegrations \
        egldeviceintegrations sqldrivers; do
      [ -d "$fk_plugin_dir/$fk_plugin" ] || continue
      mkdir -p "$fk_dest/plugins/$fk_plugin"
      cp -a "$fk_plugin_dir/$fk_plugin"/. "$fk_dest/plugins/$fk_plugin/"
    done
  done

  fk_deploy_qml_modules "$fk_qml_dir" "$fk_dest"
)

# 复制全部 QML 模块（宿主与交叉编译共用）
# $1 Qt 的 QT_INSTALL_QML  $2 目标 lib 目录
fk_deploy_qml_modules() (
  fk_qml_dir=$1
  fk_dest=$2
  [ -d "$fk_qml_dir" ] || {
    echo "[!] QML 模块目录不存在：$fk_qml_dir" >&2
    return 0
  }
  mkdir -p "$fk_dest/qml"
  cp -a "$fk_qml_dir"/. "$fk_dest/qml/"
)

# 交叉编译版 Qt 运行时部署：目标架构二进制无法在本机 ldd，
# 因此直接按目录拷贝全部 Qt 库、插件与 QML 模块。
# $1 目标 lib 目录  $2 arm64 Qt 根目录
fk_deploy_qt_runtime_cross() (
  fk_dest=$1
  fk_qt_root=$2
  fk_qt_lib="$fk_qt_root/lib"

  if [ ! -d "$fk_qt_lib" ]; then
    echo "[x] arm64 Qt 目录不存在：$fk_qt_lib" >&2
    exit 1
  fi

  mkdir -p "$fk_dest/plugins" "$fk_dest/qml"
  cp -a "$fk_qt_lib"/libQt6*.so* "$fk_dest/" 2>/dev/null || true
  cp -a "$fk_qt_lib"/libicu*.so* "$fk_dest/" 2>/dev/null || true

  for fk_plugin_dir in "$fk_qt_root/plugins" "$fk_qt_lib/plugins"; do
    [ -d "$fk_plugin_dir" ] || continue
    for fk_plugin in platforms imageformats assetimporters iconengines platformthemes \
        platforminputcontexts wayland-shell-integration \
        wayland-decoration-client wayland-graphics-integration-client \
        tls networkinformation generic xcbglintegrations \
        egldeviceintegrations sqldrivers; do
      [ -d "$fk_plugin_dir/$fk_plugin" ] || continue
      mkdir -p "$fk_dest/plugins/$fk_plugin"
      cp -a "$fk_plugin_dir/$fk_plugin"/. "$fk_dest/plugins/$fk_plugin/"
    done
  done

  # aqt 把 qml 放在 Qt 根目录；旧布局可能放在 lib/qml
  if [ -d "$fk_qt_root/qml" ]; then
    fk_deploy_qml_modules "$fk_qt_root/qml" "$fk_dest"
  else
    fk_deploy_qml_modules "$fk_qt_lib/qml" "$fk_dest"
  fi
)
