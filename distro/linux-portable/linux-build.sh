#!/bin/sh
# 构建 FreeKill Linux 便携版（客户端 GUI + 内置单机服务端）
# 输出：$ROOT_DIR/FreeKill-linux-<arch>.tar.gz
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
DIST_NAME="FreeKill-linux-$FK_ARCH"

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

# -------------------------------
# 同步 freekill-core
# 克隆 freekill-core 仓库作为扩展包随发行版分发。
# 运行时 PackMan::shouldUseCore() 会打开其 .git 检查 HEAD 是否达到 min_commit，
# 因此必须保留完整 git 历史，不能用 --depth 1 或删除 .git。
#   FK_SYNC_CORE=0  跳过同步
#   FK_CORE_REPO    覆盖仓库地址
# -------------------------------
if [ "${FK_SYNC_CORE:-1}" != "0" ]; then
  fk_core_repo=${FK_CORE_REPO:-https://cnb.cool/chenshuzhiyi/freekill-core}
  if [ ! -d "$SOURCE_DIR/packages/freekill-core/.git" ]; then
    rm -rf "$SOURCE_DIR/packages/freekill-core"
    echo "[+] 克隆 freekill-core：$fk_core_repo"
    if git clone "$fk_core_repo" "$SOURCE_DIR/packages/freekill-core" > /dev/null 2>&1; then
      echo '[+] freekill-core 克隆成功'
    else
      rm -rf "$SOURCE_DIR/packages/freekill-core"
      echo '[!] freekill-core 克隆失败，运行时将回退到仓库根目录副本' >&2
    fi
  else
    echo '[+] freekill-core 已存在，跳过克隆'
  fi
fi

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

# cmake --install 按 FHS 铺开：bin、图标、desktop 文件与翻译等
DESTDIR="$DIST_DIR" cmake --install "$SOURCE_DIR/build" --config Release

# 校验安装结构：必须是 <DIST>/usr/share/FreeKill，不能是 usr/usr/...
if [ ! -d "$DIST_DIR/usr/share/FreeKill" ]; then
  echo '[x] 安装后未找到 usr/share/FreeKill，实际结构：' >&2
  find "$DIST_DIR" -maxdepth 3 -type d | head -20 >&2
  exit 1
fi

# install() 未包含 ltk / LunarLtk，但 QML 中多处 import，缺失会启动失败。
# Fk 虽由 install() 从仓库根目录装入，但 freekill-core 中的版本可能更新，
# 需与 ltk / LunarLtk 保持同一来源，避免版本错配。
# 优先取 freekill-core 中的版本，回退到仓库根副本。
FK_SHARE="$DIST_DIR/usr/share/FreeKill"
FK_CORE="$SOURCE_DIR/packages/freekill-core"
for fk_dir in Fk ltk lua LunarLtk; do
  fk_src=""
  if [ -d "$FK_CORE/$fk_dir" ]; then
    fk_src="$FK_CORE/$fk_dir"
    fk_origin="freekill-core"
  elif [ -d "$SOURCE_DIR/$fk_dir" ]; then
    fk_src="$SOURCE_DIR/$fk_dir"
    fk_origin="仓库根目录"
  fi

  if [ -z "$fk_src" ]; then
    echo "[x] 缺少必需资源目录：$fk_dir（freekill-core 与仓库根目录均未找到）" >&2
    exit 1
  fi

  # install() 已经装过（例如 Fk 内的子目录）时不覆盖，否则以选定来源为准
  rm -rf "$FK_SHARE/$fk_dir"
  cp -r "$fk_src" "$FK_SHARE/$fk_dir"
  echo "[+] 资源目录 $fk_dir 取自 $fk_origin"
done

# 将 freekill-core 作为扩展包整体打包（含 .git，供 shouldUseCore 校验版本）。
# 运行时优先加载 packages/freekill-core 中的 Fk/ltk/LunarLtk，
# 上面拷贝的根目录副本仅作为 shouldUseCore 返回 false 时的兜底。
if [ -d "$SOURCE_DIR/packages/freekill-core/.git" ]; then
  rm -rf "$FK_SHARE/packages/freekill-core"
  cp -r "$SOURCE_DIR/packages/freekill-core" "$FK_SHARE/packages/freekill-core"
  echo '[+] 已打包 freekill-core 扩展包'
else
  echo '[!] freekill-core 不存在或非 git 仓库，运行时将使用根目录副本' >&2
fi

# packages/init.sql 未被 install() 覆盖，需单独拷贝
for fk_sql in "$SOURCE_DIR"/packages/init.sql "$SOURCE_DIR"/client/init.sql; do
  [ -f "$fk_sql" ] || continue
  cp -f "$fk_sql" "$FK_SHARE/"
done

# freekill-asio 仅为备查源码，不属于发行内容
rm -rf "$FK_SHARE/packages/freekill-asio"

# 补充服务端配置模板并清理运行期数据库
rm -f "$FK_SHARE"/server/*.db "$FK_SHARE"/packages/*.db
cp "$SOURCE_DIR/freekill.server.config.json.example" "$FK_SHARE/"

# server-list.json：程序从工作目录读取，缺失时为空的 []。
# 优先 sparse clone，失败再走 raw 直链，仍失败则写空数组占位。
# 地址与 android/apk-build.sh、win-build.ps1 保持一致。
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

# SoLoud 无 install() 规则，需手动部署。Linux 共享库受 LIBRARY_OUTPUT_DIRECTORY
# 控制（RUNTIME_OUTPUT_DIRECTORY 只影响 Windows DLL），全目录查找以兼容旧布局。
mkdir -p "$DIST_DIR/usr/lib"
fk_extra_libs=0
fk_soloud_src=""
while IFS= read -r fk_lib; do
  [ -n "$fk_lib" ] || continue
  cp -L "$fk_lib" "$DIST_DIR/usr/lib/" || exit 1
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
# 收集第三方运行时库到 usr/lib
#
# 各发行版同名库的 soname 不同（构建机 libgit2.so.1.7 vs Debian 13 的 1.9），
# 不能依赖目标机自带。做法：ldd 列出实际依赖，按 soname 拷入包内。
# 基础库（glibc/libstdc++/libGL 等）必须跟随目标系统，排除。
#
# 交叉编译时产物无法在本机执行，ldd 会失败，此时需提供目标架构的库目录
# （FK_SYSROOT_LIB），直接按目录整批拷贝。
#
# ldd 需要先能找到包内已有的库（libsoloud.so）与 Qt 库，否则会判为未解析。
# -------------------------------
echo '[+] 收集运行时依赖库'
fk_bundled=0
fk_missing=""
export LD_LIBRARY_PATH="$DIST_DIR/usr/lib:${QT_ROOT_DIR:-/usr}/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# 交叉编译分支：从 sysroot 拷贝
if [ -n "${FK_SYSROOT_LIB:-}" ]; then
  if [ ! -d "$FK_SYSROOT_LIB" ]; then
    echo "[x] FK_SYSROOT_LIB 不是目录：$FK_SYSROOT_LIB" >&2
    exit 1
  fi
  echo "[+] 交叉编译模式，从 $FK_SYSROOT_LIB 收集"
  # 项目直接依赖 + Qt 运行期依赖（glib/dbus/harfbuzz 等），
  # 基础库（glibc/libstdc++/libGL）与图形栈仍跟随目标机。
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
    cp -L "$fk_lib" "$DIST_DIR/usr/lib/" || exit 1
    fk_bundled=$((fk_bundled + 1))
  done
  echo "[+] 已收集 $fk_bundled 个运行时库"
  # 跳过下方 ldd 逻辑
  fk_skip_ldd=1
else
  fk_skip_ldd=0
fi

if [ "$fk_skip_ldd" -eq 0 ]; then
while IFS= read -r fk_line; do
  fk_line=$(printf '%s' "$fk_line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  [ -n "$fk_line" ] || continue

  # ldd 输出有三种格式，需分别处理：
  #   1) libfoo.so.1 => /path/libfoo.so.1 (0x...)   正常条目
  #   2) /lib64/ld-linux-x86-64.so.2 (0x...)        动态加载器，跳过
  #   3) linux-vdso.so.1 (0x...)                    内核虚拟库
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

  # 未解析到的库记录下来，最后统一告警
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
    # 基础库：跟随目标系统
    libc.so*|libm.so*|libdl.so*|libpthread.so*|librt.so*|ld-linux*|linux-vdso*|\
    libgcc_s*|libstdc++*)
      continue
      ;;
    # 图形栈：必须由目标机驱动提供，覆盖会破坏 ABI
    libGL*|libEGL*|libGLX*|libGLdispatch*|libOpenGL*|libdrm*|libgbm*|\
    libvulkan*|libwayland-*|libX11.so*|libXext*|libxcb.so*|libxcb-*|libXau*|libXdmcp*)
      continue
      ;;
    # 已由 Qt / 项目自建库提供
    libsoloud.so*|libQt6*)
      continue
      ;;
  esac

  # 按 DT_NEEDED 的 soname 命名，确保动态链接器优先命中包内库
  fk_soname=${fk_soname##*/}
  [ -n "$fk_soname" ] || continue
  fk_dest="$DIST_DIR/usr/lib/$fk_soname"
  if [ -e "$fk_dest" ]; then
    continue
  fi
  cp -L "$fk_path" "$fk_dest" || exit 1
  fk_bundled=$((fk_bundled + 1))
done <<EOF
$(ldd "$DIST_DIR/usr/bin/FreeKill" 2>/dev/null)
EOF
echo "[+] 已收集 $fk_bundled 个第三方运行时库到 usr/lib"
if [ -n "$fk_missing" ]; then
  echo "[!] 构建机上就未解析到的库（需在包内补或目标机安装）：$fk_missing" >&2
fi
fi  # end of ldd-based collection

# 打包前完整性校验
for fk_required in \
    usr/bin/FreeKill \
    usr/share/FreeKill/fk_ver \
    usr/share/FreeKill/Fk/Base/AppUtil.qml \
    usr/share/FreeKill/ltk/init.lua \
    usr/share/FreeKill/LunarLtk/qmldir \
    usr/share/FreeKill/packages/standard \
    usr/share/FreeKill/audio \
    usr/share/FreeKill/image \
    usr/share/FreeKill/lua \
    usr/share/FreeKill/server-list.json \
    usr/lib/libsoloud.so; do
  [ -e "$DIST_DIR/$fk_required" ] || {
    echo "[x] 打包缺少必需内容：$fk_required" >&2
    exit 1
  }
done

# 关键第三方库必须随包分发（各发行版 soname 不同）
for fk_lib_pattern in 'libgit2.so*' 'liblua5.4.so*' 'libsqlite3.so*' 'libcrypto.so*' 'libssl.so*'; do
  fk_hit=$(find "$DIST_DIR/usr/lib" -maxdepth 1 -name "$fk_lib_pattern" -print -quit 2>/dev/null)
  if [ -z "$fk_hit" ]; then
    echo "[x] 打包缺少运行时库：usr/lib/$fk_lib_pattern" >&2
    echo '    这些库由 ldd 收集，缺失说明构建环境本身不完整' >&2
    exit 1
  fi
done
echo '[+] 资源完整性校验通过'

# 程序以相对路径读取资源，在包根建立符号链接（启动脚本也会 cd，双保险）
cd "$DIST_DIR"
for fk_res in lua ltk LunarLtk Fk server packages; do
  if [ -d "usr/share/FreeKill/$fk_res" ] && [ ! -e "$fk_res" ]; then
    ln -s "usr/share/FreeKill/$fk_res" "$fk_res"
  fi
done
cd "$ROOT_DIR"

# Qt 运行时 + QML 模块，统一部署到 usr/lib
if [ -n "${FK_TOOLCHAIN_FILE:-}" ]; then
  fk_deploy_qt_runtime_cross "$DIST_DIR/usr/lib" "$QT_ROOT_DIR"
else
  fk_deploy_qt_runtime "$DIST_DIR/usr/lib" "$(fk_qt_qml_install)" "$DIST_DIR/usr/bin/FreeKill"
fi

cat << 'EOF' > "$DIST_DIR/usr/bin/freekill"
#!/bin/sh
SELF_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SHARE_DIR="$SELF_DIR/../share/FreeKill"
LIB_DIR="$SELF_DIR/../lib"

export LD_LIBRARY_PATH="$LIB_DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="$LIB_DIR/plugins${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
export QML2_IMPORT_PATH="$LIB_DIR/qml:$SHARE_DIR${QML2_IMPORT_PATH:+:$QML2_IMPORT_PATH}"

# 程序以相对路径访问资源，先进入资源目录再启动
cd "$SHARE_DIR" || exit 1
exec "$SELF_DIR/FreeKill" "$@"
EOF
chmod +x "$DIST_DIR/usr/bin/freekill"

# 写入 RPATH：绕过启动脚本直接运行二进制也能找到包内库
if command -v patchelf > /dev/null 2>&1; then
  patchelf --set-rpath '$ORIGIN/../lib' "$DIST_DIR/usr/bin/FreeKill"
  if patchelf --print-rpath "$DIST_DIR/usr/bin/FreeKill" | grep -q 'ORIGIN'; then
    echo '[+] 已为 FreeKill 写入 RPATH $ORIGIN/../lib'
  else
    echo '[!] RPATH 写入后校验失败' >&2
  fi
else
  echo '[!] 未安装 patchelf，跳过 RPATH 设置（启动脚本已通过 LD_LIBRARY_PATH 兜底）' >&2
fi

# 交叉编译时须用目标架构 strip，宿主机 strip 会破坏 arm64 二进制
if [ -n "${FK_TOOLCHAIN_FILE:-}" ]; then
  FK_STRIP="${FK_STRIP:-aarch64-linux-gnu-strip}"
else
  FK_STRIP=strip
fi
"$FK_STRIP" "$DIST_DIR/usr/bin/FreeKill" 2>/dev/null || true
"$FK_STRIP" "$DIST_DIR/usr/lib/"*.so* 2>/dev/null || true

# 版本自检：程序不支持 --version（会直接启动 GUI），改校验 fk_ver
fk_check_binary_version "$FK_PROJECT_VERSION" "$DIST_DIR/usr/share/FreeKill/fk_ver"

# -------------------------------
# 打包
# -------------------------------
echo "[+] 打包为 linux-$FK_ARCH.tar.gz"
cd "$ROOT_DIR"
tar -czf "$DIST_NAME.tar.gz" "$DIST_NAME"
echo "[*] 构建完成！输出文件：$ROOT_DIR/$DIST_NAME.tar.gz"
