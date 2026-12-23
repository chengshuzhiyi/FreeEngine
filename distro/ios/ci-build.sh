#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# CNB 自托管 macOS 节点入口：校验版本 → 准备依赖 → 构建 → 打包 → 上传。
#
# 环境变量：
#   RELEASE_TAG      发布标签（vX.Y.Z），与 CMakeLists.txt 版本必须一致；为空则只构建
#   CREATE_RELEASE   false 时产物上传为本次提交的构建附件
#   QT_VERSION       默认 6.10.3（与 Linux/Android 线保持一致）
#   QT_IOS_ROOT / QT_HOST_PATH / FK_IOS_DEPS_ROOT  可覆盖本机安装位置
#   CNB_TOKEN / CNB_REPO_SLUG / CNB_COMMIT         CNB 注入，用于附件上传
set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
cd "$SRC"

. "$SRC/distro/build-version.sh"

VERSION=$(fk_project_version "$SRC")
fk_check_release_tag "$VERSION" "${RELEASE_TAG:-}"
TAG="${RELEASE_TAG:-}"
echo "[+] 源码版本 v${VERSION}，发布标签 ${TAG:-<无>}"

# include/ 是子模块，缺头文件时无法编译 Lua/SQLite 相关代码
if [ ! -f "$SRC/include/lua/lua.h" ]; then
  echo '[+] 初始化子模块'
  git submodule update --init --recursive
fi

QT_VERSION=${QT_VERSION:-6.10.3}
QT_BASE=${QT_BASE:-$HOME/Qt}
export QT_IOS_ROOT=${QT_IOS_ROOT:-$QT_BASE/$QT_VERSION/ios}
if [ -z "${QT_HOST_PATH:-}" ]; then
  if [ -d "$QT_BASE/$QT_VERSION/macos" ]; then
    QT_HOST_PATH="$QT_BASE/$QT_VERSION/macos"
  else
    QT_HOST_PATH="$QT_BASE/$QT_VERSION/clang_64"
  fi
fi
export QT_HOST_PATH
echo "[+] Qt: ios=$QT_IOS_ROOT host=$QT_HOST_PATH"

DEPS_ROOT=${FK_IOS_DEPS_ROOT:-$HOME/freekill-ios-deps}
# 外部（CI 缓存或在别处预编译）已指定 FK_IOS_DEPS 时尊重它，否则用默认位置
if [ -n "${FK_IOS_DEPS:-}" ]; then
  DEPS_ROOT=$(dirname "$FK_IOS_DEPS")
else
  export FK_IOS_DEPS="$DEPS_ROOT/prefix"
fi
if [ ! -f "$FK_IOS_DEPS/lib/liblua.a" ]; then
  bash "$SCRIPT_DIR/build-deps.sh" "$DEPS_ROOT"
fi

DIST="$SRC/dist-ios"
# 上一次构建残留的 IPA 会让"取第一个 ipa"选错文件，先清掉
rm -f "$DIST"/*.ipa "$DIST"/build-report.json 2>/dev/null || true
bash "$SCRIPT_DIR/build-ios.sh" "$SRC" "$DIST"

# 产物文件名由 package-ipa.py 从 Info.plist 推导，期望值可直接算出来，
# 不用 ls 排序猜测，避免发布到旧版本包上
IPA="$DIST/FreeKill-v$VERSION-iPhone-Universal-unsigned.ipa"
if [ ! -f "$IPA" ]; then
  IPA=$(ls -1 "$DIST"/*.ipa 2>/dev/null | head -1 || true)
fi
[ -n "${IPA:-}" ] || { echo '[x] 构建未产出 IPA' >&2; exit 1; }
# 产物版本必须与源码版本一致（与桌面端 fk_check_binary_version 等价）
case "$(basename "$IPA")" in
  *"FreeKill-v$VERSION-"*) ;;
  *)
    echo "[x] IPA 版本与源码版本 v$VERSION 不一致：$IPA" >&2
    exit 1
    ;;
esac

PUBLISH_TAG="${TAG:-v$VERSION}"
OUT_IPA="$DIST/FreeEngine-${PUBLISH_TAG}-ios-arm64.ipa"
cp "$IPA" "$OUT_IPA"
echo "[+] 产物：$OUT_IPA"

# 附加构建报告，便于排查"哪台机器、哪个提交、哪些二进制"
ATTACH=("$OUT_IPA")
if [ -f "$DIST/build-report.json" ]; then
  ATTACH+=("$DIST/build-report.json")
fi

if [ "${CREATE_RELEASE:-true}" = "false" ]; then
  if [ -n "${CNB_COMMIT:-}" ]; then
    python3 "$SCRIPT_DIR/publish-asset.py" "${ATTACH[@]}" --commit "$CNB_COMMIT"
  else
    echo '[!] 缺少 CNB_COMMIT，跳过构建附件上传'
  fi
elif [ -n "$TAG" ]; then
  python3 "$SCRIPT_DIR/publish-asset.py" "${ATTACH[@]}" --tag "$TAG"
else
  echo "[*] 未指定 RELEASE_TAG，产物仅保留在 $DIST"
fi
