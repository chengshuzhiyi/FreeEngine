#!/bin/sh
# 准备 Android 构建所需的第三方依赖，全部取自 CNB 镜像
#   android_openssl  OpenSSL 3 的 Android 头文件与 so（含 _3 后缀）
#   libgit2          v1.9.0 源码，交叉编译为 arm64-v8a 的 libgit2.so
#
# 输出目录：$WORK
#   $WORK/ssl/include, $WORK/ssl/libcrypto_3.so, $WORK/ssl/libssl_3.so, $WORK/ssl/libgit2.so
#   $WORK/ssl/libgit2/include       （libgit2 头文件，src/CMakeLists.txt 会自动带上）
#
# 用法：WORK=/root/fk-android ANDROID_NDK_ROOT=... sh distro/android/prepare-deps.sh
#
# 说明：依赖源码来自 CNB 上的镜像仓库，避免跨境访问 GitHub 造成超时。
set -eu

WORK=${WORK:?请设置 WORK（依赖缓存目录）}
: "${ANDROID_NDK_ROOT:?请设置 ANDROID_NDK_ROOT}"

# CNB 镜像地址，可按需覆盖
OPENSSL_REPO=${OPENSSL_REPO:-https://cnb.cool/chenshuzhiyi/android_openssl.git}
LIBGIT2_REPO=${LIBGIT2_REPO:-https://cnb.cool/chenshuzhiyi/libgit2.git}
LIBGIT2_REF=${LIBGIT2_REF:-v1.9.0}
NPROC=$(nproc 2>/dev/null || echo 4)

mkdir -p "$WORK"
cd "$WORK"

# -------------------------------
# OpenSSL（KDAB 预编译产物）
# -------------------------------
if [ ! -f ssl/libcrypto_3.so ] || [ ! -f ssl/libssl_3.so ]; then
  echo '[+] 准备 OpenSSL for Android'
  rm -rf android_openssl
  git clone --depth 1 "$OPENSSL_REPO" android_openssl
  mkdir -p ssl
  cp -r android_openssl/ssl_3/include ssl/include
  cp android_openssl/ssl_3/arm64-v8a/libcrypto_3.so ssl/
  cp android_openssl/ssl_3/arm64-v8a/libssl_3.so ssl/
else
  echo '[*] OpenSSL 已就绪，跳过'
fi

# -------------------------------
# libgit2（源码交叉编译）
# -------------------------------
if [ ! -f ssl/libgit2.so ]; then
  echo '[+] 编译 libgit2 for Android'
  rm -rf libgit2
  git clone --depth 1 --branch "$LIBGIT2_REF" "$LIBGIT2_REPO" libgit2
  cmake -S libgit2 -B libgit2/build \
    -DBUILD_SHARED_LIBS=ON -DBUILD_TESTS=OFF -DBUILD_CLI=OFF \
    -DCMAKE_SYSTEM_NAME=Android -DCMAKE_SYSTEM_VERSION=29 \
    -DCMAKE_ANDROID_ARCH_ABI=arm64-v8a \
    -DCMAKE_ANDROID_NDK="$ANDROID_NDK_ROOT" \
    -DOPENSSL_INCLUDE_DIR="$WORK/ssl/include" \
    -DOPENSSL_CRYPTO_LIBRARY="$WORK/ssl/libcrypto_3.so" \
    -DOPENSSL_SSL_LIBRARY="$WORK/ssl/libssl_3.so"
  cmake --build libgit2/build --parallel "$NPROC"
  cp libgit2/build/libgit2.so ssl/
  mkdir -p ssl/libgit2
  # 注意目标要写到 ssl/libgit2/ 这一级，cp -r 会把源目录名追加到目标后
  cp -r libgit2/include ssl/libgit2/
  rm -rf libgit2
else
  echo '[*] libgit2 已就绪，跳过'
fi

echo "[*] 依赖准备完成：$WORK/ssl"
[ -f "$WORK/ssl/include/openssl/aes.h" ] || {
  echo '[x] 缺少 OpenSSL 头文件 openssl/aes.h' >&2
  exit 1
}
[ -f "$WORK/ssl/libgit2/include/git2.h" ] || {
  echo '[x] 缺少 libgit2 头文件 ssl/libgit2/include/git2.h' >&2
  exit 1
}
