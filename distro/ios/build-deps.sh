#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# 编译 iOS 真机（iphoneos/arm64）静态依赖：Lua 5.4 / OpenSSL 3 / libgit2。
#
# 用法：distro/ios/build-deps.sh <依赖根目录>
# 产物：<根目录>/prefix/{include,lib}
#   lib/liblua.a  lib/libcrypto.a  lib/libssl.a  lib/libgit2.a
#
# 只在 macOS 上运行；已存在且指纹一致时直接跳过（CI 可直接持久化该目录）。
set -euo pipefail

[ "$(uname -s)" = "Darwin" ] || {
  echo '[x] iOS 依赖只能在 macOS 上编译' >&2
  exit 1
}

# 下载校验与 Lua 补丁改写用 python3（Xcode Command Line Tools 自带）
command -v python3 >/dev/null 2>&1 || {
  echo '[x] 缺少 python3（xcode-select --install 可一并安装）' >&2
  exit 1
}

ROOT=${1:?用法: build-deps.sh <依赖根目录>}
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$ROOT"
ROOT=$(cd "$ROOT" && pwd)
PREFIX="$ROOT/prefix"
MIN=${IOS_MIN_VERSION:-16.0}
NPROC=$(sysctl -n hw.ncpu 2>/dev/null || echo 3)

# 指纹：依赖清单 + 本脚本 + SDK/Xcode 版本，任一变化就重新编译
FINGERPRINT=$(
  {
    cat "$SCRIPT_DIR/sources.json" "$SCRIPT_DIR/fetch-deps.py" "$0"
    printf 'IOS_MIN_VERSION=%s\n' "$MIN"
    xcrun --sdk iphoneos --show-sdk-version 2>/dev/null || echo unknown-sdk
    xcodebuild -version 2>/dev/null || true
  } | shasum -a 256 | cut -d' ' -f1
)
if [ -f "$PREFIX/.stamp" ] && [ "$(cat "$PREFIX/.stamp")" = "$FINGERPRINT" ]; then
  echo "[+] 依赖已是最新，跳过：$PREFIX"
  exit 0
fi

rm -rf "$PREFIX" "$ROOT/libgit2-build" "$ROOT/objects"
mkdir -p "$PREFIX/include" "$PREFIX/lib" "$ROOT/source" "$ROOT/objects"

echo '[1/3] 下载并校验依赖源码'
python3 "$SCRIPT_DIR/fetch-deps.py" "$ROOT/source"

SDK=$(xcrun --sdk iphoneos --show-sdk-path)
CC=$(xcrun --sdk iphoneos --find clang)
AR=$(xcrun --sdk iphoneos --find ar)
RANLIB=$(xcrun --sdk iphoneos --find ranlib)
FLAGS=(-arch arm64 -isysroot "$SDK" "-miphoneos-version-min=$MIN" -O2 -fPIC)

echo '[2/3] 编译 Lua 5.4'
# iOS 上没有 system()/popen()：LUA_USE_IOS 会关掉 system，popen 需要走 unsupported 分支
python3 - "$ROOT/source/lua-5.4.8/src/liolib.c" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
old = '#if defined(LUA_USE_POSIX)\t/* { */\n\n#define l_popen'
new = '#if defined(LUA_USE_POSIX) && !defined(LUA_USE_IOS) /* { */\n\n#define l_popen'
if old not in s:
    raise SystemExit('Lua popen 补丁点已变化，请重新适配')
p.write_text(s.replace(old, new, 1))
PY
for source in "$ROOT/source/lua-5.4.8/src/"*.c; do
  case $(basename "$source") in lua.c|luac.c) continue ;; esac
  "$CC" "${FLAGS[@]}" -DLUA_USE_IOS -c "$source" \
    -o "$ROOT/objects/$(basename "${source%.c}").o"
done
"$AR" rcs "$PREFIX/lib/liblua.a" "$ROOT/objects/"*.o
"$RANLIB" "$PREFIX/lib/liblua.a"
cp "$ROOT/source/lua-5.4.8/src/"*.h "$PREFIX/include/"
cp "$ROOT/source/lua-5.4.8/src/lua.hpp" "$PREFIX/include/"

echo '[2/3] 编译 OpenSSL 3（静态、无 asm）'
(
  cd "$ROOT/source/openssl-openssl-3.5.4"
  export AR RANLIB
  export CC="xcrun --sdk iphoneos clang"
  export SDKROOT="$SDK"
  export CFLAGS="-isysroot $SDK"
  ./Configure ios64-xcrun no-shared no-tests no-module no-asm \
    "--prefix=$PREFIX" "--openssldir=$PREFIX/ssl" "-miphoneos-version-min=$MIN"
  make -j"$NPROC" build_libs
  make install_dev
)

echo '[2/3] 编译 libgit2（SecureTransport，不依赖 OpenSSL 做 TLS）'
cmake -S "$ROOT/source/libgit2-1.9.0" -B "$ROOT/libgit2-build" \
  -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos \
  -DCMAKE_OSX_ARCHITECTURES=arm64 "-DCMAKE_OSX_DEPLOYMENT_TARGET=$MIN" \
  -DCMAKE_BUILD_TYPE=Release "-DCMAKE_INSTALL_PREFIX=$PREFIX" \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTS=OFF -DBUILD_CLI=OFF \
  -DBUILD_EXAMPLES=OFF -DUSE_SSH=OFF -DUSE_HTTPS=SecureTransport \
  -DUSE_BUNDLED_ZLIB=ON -DREGEX_BACKEND=builtin -DUSE_NTLMCLIENT=OFF \
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO
cmake --build "$ROOT/libgit2-build" --parallel "$NPROC"
cmake --install "$ROOT/libgit2-build"

echo '[3/3] 校验产物'
for lib in liblua.a libcrypto.a libssl.a libgit2.a; do
  [ -f "$PREFIX/lib/$lib" ] || { echo "[x] 缺少 $lib" >&2; exit 1; }
  if ! lipo -info "$PREFIX/lib/$lib" | grep -q arm64; then
    echo "[x] $lib 不是 arm64 切片" >&2
    exit 1
  fi
done
printf '%s\n' "$FINGERPRINT" > "$PREFIX/.stamp"
echo "[+] iOS 静态依赖已就绪：$PREFIX"
