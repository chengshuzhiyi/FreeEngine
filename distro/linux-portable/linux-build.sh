#!/bin/sh
# 构建 FreeKill Linux 便携版（客户端 GUI + 内置单机服务端）
# 输出：$ROOT_DIR/FreeEngine-linux-<arch>.tar.gz
#
# 布局（扁平，不使用 usr/）：
#   FreeEngine-linux-<arch>/
#     FreeKill              # 主程序
#     qt.conf               # 直接 ./FreeKill 也能找到插件/QML
#     Fk/ ltk/ lua/ LunarLtk/ packages/ server/ client/ audio/ image/ fonts/ ...
#     lib/                  # Qt、ICU、libgit2、liblua、OpenSSL、libsoloud ...
#     certs/                # 包内 CA 证书，FreeKill 启动时自动加载
#
# 用法：sh distro/linux-portable/linux-build.sh
#   FK_SOURCE_DIR  源码目录（默认本脚本向上两级）
#   RELEASE_TAG    发布标签，形如 v0.5.25；与 CMakeLists.txt 版本不一致时构建失败
#   ROOT_DIR       产物输出目录（默认 /root）
#   SKIP_DEPS      非空则跳过 apt 安装（依赖已就绪时使用）
#   FK_ARCH        目标架构（默认取 uname -m），用于产物命名
set -eu

ROOT_DIR=${ROOT_DIR:-/root}
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE_DIR=$(CDPATH= cd -- "${FK_SOURCE_DIR:-$SCRIPT_DIR/../..}" && pwd)
NPROC=$(nproc 2>/dev/null || echo 4)

# 架构名统一成 x86_64 / aarch64，供目录与压缩包命名
FK_ARCH=${FK_ARCH:-$(uname -m 2>/dev/null || echo x86_64)}
case "$FK_ARCH" in
  amd64) FK_ARCH=x86_64 ;;
  arm64) FK_ARCH=aarch64 ;;
esac
DIST_NAME="FreeEngine-linux-$FK_ARCH"

# 交叉编译需要工具链文件（可选），默认用宿主机原生编译
if [ -n "${FK_TOOLCHAIN_FILE:-}" ] && [ ! -f "$FK_TOOLCHAIN_FILE" ]; then
  echo "[x] 工具链文件不存在：$FK_TOOLCHAIN_FILE" >&2
  exit 1
fi
echo "[+] 目标架构：$FK_ARCH"

. "$SOURCE_DIR/distro/build-version.sh"
FK_PROJECT_VERSION=$(fk_project_version "$SOURCE_DIR")
fk_check_release_tag "$FK_PROJECT_VERSION" "${RELEASE_TAG:-}"
echo "[+] 使用当前源码快照：$SOURCE_DIR (v$FK_PROJECT_VERSION)"

# -------------------------------
# 安装系统依赖（Debian 系；Qt 由调用方通过 QT_ROOT_DIR 提供）
# -------------------------------
if [ -z "${SKIP_DEPS:-}" ]; then
  sh "$SOURCE_DIR/distro/linux-portable/install-deps.sh"
fi

. "$SCRIPT_DIR/find-qt.sh"
fk_locate_qt

# -------------------------------
# 环境预检：include/ 是 fk_headers 子模块，缺失则无法编译
# -------------------------------
if [ ! -f "$SOURCE_DIR/include/lua/lua.h" ]; then
  echo '[x] 缺少 include/lua/lua.h：请先更新子模块（git submodule update --init --recursive）' >&2
  exit 1
fi

# 顶层 CMakeLists 引用 ${LUA_INCLUDE_DIR}，这里显式传入系统头文件目录
LUA_INC_ARG="-DLUA_INCLUDE_DIR=/usr/include/lua5.4"

# fk_ver 由构建期 POST_BUILD 钩子写入，提前占位以防 genfkver.sh 失败
printf '%s\n' "$FK_PROJECT_VERSION" > "$SOURCE_DIR/fk_ver"

# -------------------------------
# 编译
# -------------------------------
echo '[+] 编译 FreeKill'
rm -rf "$SOURCE_DIR/build"
# shellcheck disable=SC2086
# prefix 设为 /：install() 规则自带 usr/ 前缀，传 /usr 会拼出 usr/usr/...
cmake -S "$SOURCE_DIR" -B "$SOURCE_DIR/build" \
  -DCMAKE_BUILD_TYPE=MinSizeRel \
  -DCMAKE_INSTALL_PREFIX=/ \
  ${FK_TOOLCHAIN_FILE:+-DCMAKE_TOOLCHAIN_FILE="$FK_TOOLCHAIN_FILE"} \
  ${FK_TOOLCHAIN_FILE:+${QT_HOST_PATH:+-DQT_HOST_PATH="$QT_HOST_PATH"}} \
  $LUA_INC_ARG
cmake --build "$SOURCE_DIR/build" --parallel "$NPROC"

# -------------------------------
# 组装便携目录
# -------------------------------
echo '[+] 组装便携目录'
DIST_DIR="$ROOT_DIR/$DIST_NAME"
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

# 先按 FHS 安装到临时结构，后面再扁平化
DESTDIR="$DIST_DIR" cmake --install "$SOURCE_DIR/build" --config Release

if [ ! -d "$DIST_DIR/usr/share/FreeKill" ] || [ ! -f "$DIST_DIR/usr/bin/FreeKill" ]; then
  echo '[x] cmake --install 后未找到 usr/bin/FreeKill 或 usr/share/FreeKill，实际结构：' >&2
  find "$DIST_DIR" -maxdepth 3 -type d | head -20 >&2
  exit 1
fi

# install() 未包含 ltk / LunarLtk，但 QML 中多处 import，缺失会启动失败。
# Fk / ltk / lua / LunarLtk 均从仓库根目录拷贝。
FK_SHARE="$DIST_DIR/usr/share/FreeKill"
for fk_dir in Fk ltk lua LunarLtk; do
  if [ ! -d "$SOURCE_DIR/$fk_dir" ]; then
    echo "[x] 缺少必需资源目录：$fk_dir（仓库根目录未找到）" >&2
    exit 1
  fi

  rm -rf "$FK_SHARE/$fk_dir"
  cp -r "$SOURCE_DIR/$fk_dir" "$FK_SHARE/$fk_dir"
  echo "[+] 资源目录 $fk_dir 取自仓库根目录"
done

# packages/init.sql 未被 install() 覆盖，需单独拷贝
for fk_sql in "$SOURCE_DIR"/packages/init.sql "$SOURCE_DIR"/client/init.sql; do
  [ -f "$fk_sql" ] || continue
  cp -f "$fk_sql" "$FK_SHARE/"
done

# freekill-asio / freekill-core 仅为备查源码或可选扩展，不属于发行内容
rm -rf "$FK_SHARE/packages/freekill-asio" "$FK_SHARE/packages/freekill-core"

# 补充服务端配置模板并清理运行期数据库
rm -f "$FK_SHARE"/server/*.db "$FK_SHARE"/packages/*.db
cp "$SOURCE_DIR/freekill.server.config.json.example" "$FK_SHARE/"

# waiting_tips.txt：等待界面轮播提示，程序从工作目录读取
cp -f "$SOURCE_DIR/waiting_tips.txt" "$FK_SHARE/waiting_tips.txt"

# server-list.json：程序从工作目录读取，缺失时为空的 []。
if [ -f "$SOURCE_DIR/server-list.json" ]; then
  cp -f "$SOURCE_DIR/server-list.json" "$FK_SHARE/server-list.json"
  echo '[+] server-list.json 取自仓库根目录'
else
  SERVER_LIST_REPO=${SERVER_LIST_REPO:-https://cnb.cool/chenshuzhiyi/freekill-server-list.git}
  SERVER_LIST_URL=${SERVER_LIST_URL:-https://cnb.cool/chenshuzhiyi/freekill-server-list/-/git/raw/master/server-list.json}
  rm -rf /tmp/fk-server-list
  if git clone --depth 1 --filter=blob:none --sparse "$SERVER_LIST_REPO" /tmp/fk-server-list > /dev/null 2>&1; then
    git -C /tmp/fk-server-list sparse-checkout set server-list.json > /dev/null 2>&1 || true
  fi
  if [ -f /tmp/fk-server-list/server-list.json ]; then
    cp -f /tmp/fk-server-list/server-list.json "$FK_SHARE/server-list.json"
    echo "[+] server-list.json 取自 CNB 仓库：$SERVER_LIST_REPO"
  elif curl -fsSL --retry 3 --connect-timeout 20 --max-time 30 \
      "$SERVER_LIST_URL" -o "$FK_SHARE/server-list.json" 2>/dev/null \
      && [ -s "$FK_SHARE/server-list.json" ]; then
    echo "[+] server-list.json 已下载：$SERVER_LIST_URL"
  else
    echo '[]' > "$FK_SHARE/server-list.json"
    echo "[!] 获取服务器列表失败（$SERVER_LIST_REPO），写入空列表占位" >&2
  fi
  rm -rf /tmp/fk-server-list
fi

# CA 证书：供 libgit2/OpenSSL 校验拓展包仓库
mkdir -p "$DIST_DIR/certs"
cp -rL /etc/ssl/certs/* "$DIST_DIR/certs/" 2>/dev/null || true

# -------------------------------
# 扁平化：资源放包根，动态库放 lib/
# -------------------------------
echo '[+] 扁平化：FreeKill / 资源放包根，库放 lib/'
mv "$DIST_DIR/usr/bin/FreeKill" "$DIST_DIR/FreeKill"
cp -a "$FK_SHARE"/. "$DIST_DIR/"
[ -f "$DIST_DIR/usr/share/applications/freekill.desktop" ] && \
  cp -f "$DIST_DIR/usr/share/applications/freekill.desktop" "$DIST_DIR/"
[ -f "$DIST_DIR/usr/share/icons/FreeKill.png" ] && \
  cp -f "$DIST_DIR/usr/share/icons/FreeKill.png" "$DIST_DIR/"
rm -rf "$DIST_DIR/usr"

# Spine QML 仅用于 IDE 解析；运行时由 qrc/C++ 注册，存在就带上
if [ -d "$SOURCE_DIR/build/qml/Spine" ]; then
  mkdir -p "$DIST_DIR/qml"
  cp -a "$SOURCE_DIR/build/qml/Spine" "$DIST_DIR/qml/"
fi

# SoLoud 无 install() 规则，需手动部署到 lib/
mkdir -p "$DIST_DIR/lib"
fk_extra_libs=0
fk_soloud_src=""
while IFS= read -r fk_lib; do
  [ -n "$fk_lib" ] || continue
  cp -L "$fk_lib" "$DIST_DIR/lib/" || exit 1
  fk_extra_libs=$((fk_extra_libs + 1))
  [ -n "$fk_soloud_src" ] || fk_soloud_src=$fk_lib
done <<EOF
$(find "$SOURCE_DIR/build" -name 'libsoloud.so*' -type f 2>/dev/null)
EOF
if [ "$fk_extra_libs" -eq 0 ]; then
  echo '[x] 未找到 libsoloud.so，FreeKill 运行时将无法启动' >&2
  echo '    构建目录中的动态库清单：' >&2
  find "$SOURCE_DIR/build" -name '*.so*' 2>/dev/null | head -20 >&2 || true
  exit 1
fi
echo "[+] 已部署 $fk_extra_libs 个项目自建库（来源：${fk_soloud_src#"$SOURCE_DIR"/}）"

# -------------------------------
# 收集第三方运行时库到 lib/
# -------------------------------
echo '[+] 收集运行时依赖库'
fk_bundled=0
fk_missing=""
export LD_LIBRARY_PATH="$DIST_DIR/lib:${QT_ROOT_DIR:-/usr}/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# 交叉编译分支：从 sysroot 拷贝
if [ -n "${FK_SYSROOT_LIB:-}" ]; then
  if [ ! -d "$FK_SYSROOT_LIB" ]; then
    echo "[x] FK_SYSROOT_LIB 不是目录：$FK_SYSROOT_LIB" >&2
    exit 1
  fi
  echo "[+] 交叉编译模式，从 $FK_SYSROOT_LIB 收集"
  for fk_lib in "$FK_SYSROOT_LIB"/libgit2.so* "$FK_SYSROOT_LIB"/liblua5.4.so* \
      "$FK_SYSROOT_LIB"/libsqlite3.so* "$FK_SYSROOT_LIB"/libcrypto.so* \
      "$FK_SYSROOT_LIB"/libssl.so* "$FK_SYSROOT_LIB"/libglib-2.0.so* \
      "$FK_SYSROOT_LIB"/libgthread-2.0.so* "$FK_SYSROOT_LIB"/libgobject-2.0.so* \
      "$FK_SYSROOT_LIB"/libgio-2.0.so* "$FK_SYSROOT_LIB"/libgmodule-2.0.so* \
      "$FK_SYSROOT_LIB"/libdbus-1.so* "$FK_SYSROOT_LIB"/libexpat.so* \
      "$FK_SYSROOT_LIB"/libzstd.so* "$FK_SYSROOT_LIB"/libpcre2-16.so* \
      "$FK_SYSROOT_LIB"/libgraphite2.so* "$FK_SYSROOT_LIB"/libharfbuzz.so* \
      "$FK_SYSROOT_LIB"/libpng16.so* "$FK_SYSROOT_LIB"/libjpeg.so* \
      "$FK_SYSROOT_LIB"/libdouble-conversion.so* "$FK_SYSROOT_LIB"/libmd4c.so* \
      "$FK_SYSROOT_LIB"/libb2.so* "$FK_SYSROOT_LIB"/libz.so* \
      "$FK_SYSROOT_LIB"/libxkbcommon.so* "$FK_SYSROOT_LIB"/libfontconfig.so* \
      "$FK_SYSROOT_LIB"/libfreetype.so*; do
    [ -e "$fk_lib" ] || continue
    cp -L "$fk_lib" "$DIST_DIR/lib/" || exit 1
    fk_bundled=$((fk_bundled + 1))
  done
  echo "[+] 已收集 $fk_bundled 个运行时库"
  fk_skip_ldd=1
else
  fk_skip_ldd=0
fi

if [ "$fk_skip_ldd" -eq 0 ]; then
while IFS= read -r fk_line; do
  fk_line=$(printf '%s' "$fk_line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  [ -n "$fk_line" ] || continue

  fk_soname=""
  fk_path=""
  case "$fk_line" in
    *"=>"*)
      fk_soname=$(printf '%s\n' "$fk_line" | awk '{print $1}')
      fk_path=$(printf '%s\n' "$fk_line" | sed -n 's/.*=> \(\/[^ ]*\).*/\1/p')
      ;;
    /*)
      continue
      ;;
    *)
      fk_soname=$(printf '%s\n' "$fk_line" | awk '{print $1}')
      ;;
  esac
  [ -n "$fk_soname" ] || continue

  if [ -z "$fk_path" ] || [ ! -f "$fk_path" ]; then
    case "$fk_soname" in
      libc.so*|libm.so*|libdl.so*|libpthread.so*|librt.so*|ld-linux*|linux-vdso*|libgcc_s*|libstdc++*)
        ;;
      *)
        fk_missing="$fk_missing $fk_soname"
        ;;
    esac
    continue
  fi

  case "$fk_soname" in
    libc.so*|libm.so*|libdl.so*|libpthread.so*|librt.so*|ld-linux*|linux-vdso*|\
    libgcc_s*|libstdc++*)
      continue
      ;;
    libGL*|libEGL*|libGLX*|libGLdispatch*|libOpenGL*|libdrm*|libgbm*|\
    libvulkan*|libwayland-*|libX11.so*|libXext*|libxcb.so*|libxcb-*|libXau*|libXdmcp*)
      continue
      ;;
    libsoloud.so*|libQt6*)
      continue
      ;;
  esac

  fk_soname=${fk_soname##*/}
  [ -n "$fk_soname" ] || continue
  fk_dest="$DIST_DIR/lib/$fk_soname"
  if [ -e "$fk_dest" ]; then
    continue
  fi
  cp -L "$fk_path" "$fk_dest" || exit 1
  fk_bundled=$((fk_bundled + 1))
done <<EOF
$(ldd "$DIST_DIR/FreeKill" 2>/dev/null)
EOF
echo "[+] 已收集 $fk_bundled 个第三方运行时库到 lib/"
if [ -n "$fk_missing" ]; then
  echo "[!] 构建机上就未解析到的库（需在包内补或目标机安装）：$fk_missing" >&2
fi
fi  # end of ldd-based collection

# 打包前完整性校验
for fk_required in \
    FreeKill \
    fk_ver \
    Fk/Base/AppUtil.qml \
    ltk/init.lua \
    LunarLtk/qmldir \
    packages/standard \
    audio \
    image \
    lua \
    server-list.json \
    waiting_tips.txt \
    certs/ca-certificates.crt \
    lib/libsoloud.so; do
  [ -e "$DIST_DIR/$fk_required" ] || {
    echo "[x] 打包缺少必需内容：$fk_required" >&2
    exit 1
  }
done

# 关键第三方库必须随包分发（各发行版 soname 不同）
for fk_lib_pattern in 'libgit2.so*' 'liblua5.4.so*' 'libsqlite3.so*' 'libcrypto.so*'; do
  fk_hit=$(find "$DIST_DIR/lib" -maxdepth 1 -name "$fk_lib_pattern" -print -quit 2>/dev/null)
  if [ -z "$fk_hit" ]; then
    echo "[x] 打包缺少运行时库：lib/$fk_lib_pattern" >&2
    echo '    这些库由 ldd 收集，缺失说明构建环境本身不完整' >&2
    exit 1
  fi
done
echo '[+] 资源完整性校验通过'

# Qt 运行时 + QML 模块，统一部署到 lib/
if [ -n "${FK_TOOLCHAIN_FILE:-}" ]; then
  fk_deploy_qt_runtime_cross "$DIST_DIR/lib" "$QT_ROOT_DIR"
else
  fk_deploy_qt_runtime "$DIST_DIR/lib" "$(fk_qt_qml_install)" "$DIST_DIR/FreeKill"
fi

# 便携包关键自包含检查
[ -d "$DIST_DIR/lib/plugins/platforms" ] && \
  [ -n "$(find "$DIST_DIR/lib/plugins/platforms" -type f -print -quit 2>/dev/null)" ] || {
    echo '[x] Qt 平台插件缺失（lib/plugins/platforms）' >&2
    exit 1
  }
[ -d "$DIST_DIR/lib/qml/QtQuick" ] || {
  echo '[x] Qt QML 模块缺失（lib/qml/QtQuick）' >&2
  exit 1
}
set -- "$DIST_DIR"/lib/libicu*.so*
[ -e "$1" ] || {
  echo '[x] ICU 运行时库缺失（lib/libicu*.so*）' >&2
  exit 1
}
echo '[+] 自包含检查通过：Qt 插件 / QML 模块 / ICU 均已在包内'

# 给 lib/ 下所有库和插件写入相对 RPATH，保证直接 ./FreeKill 也能找到依赖，
# 不依赖启动脚本的 LD_LIBRARY_PATH（RUNPATH 不会传递给 dlopen 的插件依赖）。
if command -v patchelf > /dev/null 2>&1; then
  echo '[+] 修正 lib/ 下库与插件的 RPATH'
  find "$DIST_DIR/lib" -type f \( -name '*.so' -o -name '*.so.*' \) | while IFS= read -r fk_so; do
    fk_so_dir=$(dirname "$fk_so")
    fk_rel=$(realpath --relative-to="$fk_so_dir" "$DIST_DIR/lib" 2>/dev/null || echo .)
    if [ "$fk_rel" = "." ]; then
      fk_rp='$ORIGIN'
    else
      fk_rp='$ORIGIN/'"$fk_rel"
    fi
    patchelf --set-rpath "$fk_rp" "$fk_so" 2>/dev/null || true
  done
fi

# 直接 ./FreeKill 也能找到插件/QML
cat > "$DIST_DIR/qt.conf" <<'EOF'
[Paths]
Prefix = .
Plugins = lib/plugins
Qml2Imports = lib/qml
EOF

# RPATH：直接运行 FreeKill 时也能找到 lib/
if command -v patchelf > /dev/null 2>&1; then
  patchelf --set-rpath '$ORIGIN/lib' "$DIST_DIR/FreeKill"
  if patchelf --print-rpath "$DIST_DIR/FreeKill" | grep -q 'ORIGIN'; then
    echo '[+] 已为 FreeKill 写入 RPATH $ORIGIN/lib'
  else
    echo '[!] RPATH 写入后校验失败' >&2
  fi
else
  echo '[!] 未安装 patchelf，跳过 RPATH 设置（启动脚本已通过 LD_LIBRARY_PATH 兜底）' >&2
fi

# 交叉编译时须用目标架构 strip
if [ -n "${FK_TOOLCHAIN_FILE:-}" ]; then
  FK_STRIP="${FK_STRIP:-aarch64-linux-gnu-strip}"
else
  FK_STRIP=strip
fi
"$FK_STRIP" "$DIST_DIR/FreeKill" 2>/dev/null || true
"$FK_STRIP" "$DIST_DIR/lib/"*.so* 2>/dev/null || true

# 版本自检
fk_check_binary_version "$FK_PROJECT_VERSION" "$DIST_DIR/fk_ver"

# -------------------------------
# 打包
# -------------------------------
echo "[+] 打包为 linux-$FK_ARCH.tar.gz"
cd "$ROOT_DIR"
tar -czf "$DIST_NAME.tar.gz" "$DIST_NAME"
echo "[*] 构建完成！输出文件：$ROOT_DIR/$DIST_NAME.tar.gz"
