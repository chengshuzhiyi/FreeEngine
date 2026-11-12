#!/bin/sh
# 安装 FreeKill 的 Linux 编译依赖（Debian / Ubuntu）
#
# 用法：sh distro/linux-portable/install-deps.sh
#
# 说明：
#   - 全程非交互
#   - 分包安装：任何一个包失败时不会拖垮整批，便于定位
#   - Qt 不在本脚本安装：Ubuntu 24.04 仓库只有 6.4.2，无法满足 REQUIRED_QT_VERSION(6.8)，
#     Qt 由 distro/install-qt.sh 通过 aqtinstall 提供
#
# 注意：这里刻意只开 -u 不开 -e。
# apt 在容器里可能因 /etc/localtime 只读导致 tzdata 配置失败并返回 100，
# 而 tzdata 与编译无关。用 -e 会让整段中断在真正装完依赖之前。
# 最终通过「工具与头文件存在性校验」确保环境可用，而不是依赖 apt 退出码。
set -u

export DEBIAN_FRONTEND=noninteractive
export TZ=${TZ:-UTC}
export NEEDRESTART_MODE=a
export APT_LISTCHANGES_FRONTEND=none

# ---------------------------------------------------------------------------
# 修复容器内 tzdata 无法配置的问题
#
# 现象：
#   mv: cannot move '/etc/localtime.dpkg-new' to '/etc/localtime': Device or resource busy
#   dpkg: error processing package tzdata (--configure)
#
# 原因：/etc/localtime 在容器里是被 bind-mount 的文件（或挂载点），
#       tzdata 的 postinst 用 mv 替换 inode 会被内核以 EBUSY 拒绝。
#       随后 libpython3-stdlib / python3 / python3-pip 全部连带未配置。
#
# 处理：就地改写 tzdata 的 postinst，在最前面插入 exit 0，让 dpkg 认为配置成功。
#       时区数据与本项目的编译完全无关，跳过它没有任何副作用；
#       原脚本备份在 /var/lib/dpkg/info/tzdata.postinst.fk-orig。
# ---------------------------------------------------------------------------
fix_tzdata() (
  fk_postinst=/var/lib/dpkg/info/tzdata.postinst
  if [ ! -f "$fk_postinst" ]; then
    echo '[*] tzdata 尚未安装，跳过补丁'
    return 0
  fi
  if grep -q 'FreeKill CI patch' "$fk_postinst" 2>/dev/null; then
    echo '[*] tzdata postinst 已打过补丁'
    return 0
  fi

  cp "$fk_postinst" "$fk_postinst.fk-orig"

  # 容器内 /etc/localtime 是 bind-mount，tzdata 的 postinst 用 mv 替换 inode
  # 会被内核以 EBUSY 拒绝，进而让 dpkg 判定配置失败并连带拖垮 python3 等包。
  # 由于时区数据对 CI 编译毫无影响，这里直接在脚本开头插入 exit 0，
  # 让 dpkg 认为 tzdata 配置成功；真实脚本保留在 .fk-orig 以便追溯。
  {
    printf '#!/bin/sh\n'
    printf '# FreeKill CI patch: skip tzdata postinst (bind-mounted /etc/localtime)\n'
    printf 'exit 0\n'
    # 原脚本去掉 shebang 后原样保留，便于排查
    tail -n +2 "$fk_postinst.fk-orig"
  } > "$fk_postinst.fk-new"
  mv -f "$fk_postinst.fk-new" "$fk_postinst"
  chmod +x "$fk_postinst"
  echo '[*] 已为 tzdata postinst 打补丁（跳过配置，/etc/localtime 是挂载点）'
)

# 让 /etc/timezone 与目标时区一致（tzdata 的数据目录由包本身提供，无需额外处理）
if [ -f /usr/share/zoneinfo/"$TZ" ] && [ -d /etc ]; then
  echo "$TZ" > /etc/timezone 2>/dev/null || true
  # /etc/localtime 若是普通可写文件则直接覆盖内容（挂载点上 cp 也会失败，忽略即可）
  cp -f /usr/share/zoneinfo/"$TZ" /etc/localtime 2>/dev/null || true
fi

# 修掉上次失败遗留的破损 dpkg 状态（幂等）
dpkg --configure -a > /dev/null 2>&1 || true

apt-get update -qq

install_group() {
  echo "[+] apt-get install $*"
  # 不让 dpkg 的个别包失败中断整批：apt-get 返回 100 时视为「部分成功」
  apt-get install -y --no-install-recommends "$@" || {
    echo "[!] apt-get install $* 返回非零，检查未配置的包："
    dpkg --audit || true
  }
}

# 1) 先装 tzdata（可能处于未配置状态），再无条件打补丁并重新配置
install_group tzdata
fix_tzdata
dpkg --configure tzdata || echo '[!] tzdata 仍无法配置；不影响编译，继续'

# 2) 基础工具（python3 供 aqtinstall 使用，xz-utils 供解压 Qt 的 .7z/.xz 包）
install_group ca-certificates curl file git python3 python3-pip python3-venv xz-utils

# 3) 编译工具链
install_group build-essential cmake swig pkg-config binutils patchelf

# 4) 库依赖
install_group liblua5.4-dev libsqlite3-dev libreadline-dev libssl-dev libgit2-dev

# 5) 图形相关
#   Qt6GuiPrivate 的 CMake 配置会 find_package(XKB 0.9.0)，
#   缺 libxkbcommon-dev 时 Qt6GuiPrivate_FOUND 为 FALSE，直接导致配置失败。
#   X11/XCB 系列是 Qt Gui/Platform 组件的 find_package 依赖。
#   Vulkan 头文件是可选的（Qt 运行时才加载后端），缺失只产生 warning。
install_group \
  libgl1-mesa-dev \
  libxkbcommon-dev libxkbcommon-x11-dev \
  libx11-xcb-dev libxcb1-dev libxcb-icccm4-dev libxcb-image0-dev \
  libxcb-keysyms1-dev libxcb-randr0-dev libxcb-render-util0-dev \
  libxcb-shape0-dev libxcb-sync-dev libxcb-xfixes0-dev libxcb-xinerama0-dev \
  libxcb-xkb-dev libxcb-shm0-dev libxcb-util-dev libxcb-cursor-dev \
  libfontconfig1-dev libfreetype-dev

# 6) Qt 自带工具（qmlimportscanner/lrelease/moc 等）的运行时依赖
#    这些是预编译二进制，缺运行时库会在 CMake 配置阶段报
#    "error while loading shared libraries"，例如 libglib-2.0.so.0
install_group \
  libglib2.0-0t64 \
  libdbus-1-3 libexpat1 libzstd1 libpcre2-16-0 \
  libgraphite2-3 libharfbuzz0b libpng16-16t64 libjpeg-turbo8 \
  libdouble-conversion3 libmd4c0 libb2-1

# 收尾：把因 tzdata 失败而遗留的未配置包补上
if dpkg --audit 2>/dev/null | grep -q .; then
  echo '[!] 存在未配置的包，尝试修复：'
  dpkg --audit || true
  dpkg --configure -a || true
  apt-get -f install -y --no-install-recommends || true
fi

# 最终校验：关键工具必须可用，否则直接失败给出明确信息
# g++ 单独校验：某些精简镜像的 build-essential 未真正拉全 g++
# python3 是 aqtinstall 的前提（Qt 安装脚本依赖它）
for tool in git cmake make gcc g++ swig python3 pip3; do
  command -v "$tool" > /dev/null 2>&1 || {
    echo "[x] 依赖安装后仍缺少工具：$tool" >&2
    exit 1
  }
done

# 编译期需要的库头文件存在性检查（对应 CMakeLists 里的 find_package）
for header in /usr/include/lua5.4/lua.h /usr/include/sqlite3.h /usr/include/git2.h; do
  [ -f "$header" ] || {
    echo "[x] 缺少头文件：$header" >&2
    exit 1
  }
done

echo '[+] 依赖安装完成'
