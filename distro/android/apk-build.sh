#!/bin/sh
# 构建 FreeKill Android APK（arm64-v8a，未签名）
# 输出：/root/FreeKill-unsigned.apk
#
# 依赖环境（由 CI 的 workflow 预先准备）：
#   ANDROID_SDK_ROOT / ANDROID_NDK_ROOT / QT_ROOT_DIR(Qt for Android) / QT_HOST_PATH
#   FK_ANDROID_SSL_DIR   含 libcrypto_3.so、libssl_3.so、libgit2.so、
#                        include/openssl/*.h 与 libgit2/include/*.h
#
# 用法：sh distro/android/apk-build.sh
#   FK_ANDROID_APP_ID  覆盖 applicationId（默认 org.notify.FreeKill2）
set -eu

ROOT_DIR="/root"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE_DIR=$(CDPATH= cd -- "${FK_SOURCE_DIR:-$SCRIPT_DIR/../..}" && pwd)
NPROC=$(nproc 2>/dev/null || echo 4)
APP_ID=${FK_ANDROID_APP_ID:-org.notify.FreeKill2}

. "$SOURCE_DIR/distro/build-version.sh"
FK_PROJECT_VERSION=$(fk_project_version "$SOURCE_DIR")
fk_check_release_tag "$FK_PROJECT_VERSION" "${RELEASE_TAG:-}"
echo "[+] 使用当前源码快照：$SOURCE_DIR (v$FK_PROJECT_VERSION)"

: "${ANDROID_SDK_ROOT:?请设置 ANDROID_SDK_ROOT}"
: "${ANDROID_NDK_ROOT:?请设置 ANDROID_NDK_ROOT}"
: "${QT_ROOT_DIR:?请设置 QT_ROOT_DIR（Qt for Android 的 android_arm64_v8a 目录）}"

if [ ! -f "$SOURCE_DIR/include/lua/lua.h" ]; then
  echo '[x] 缺少 include/lua/lua.h：请先更新子模块（git submodule update --init --recursive）' >&2
  exit 1
fi

# 交叉编译时 find_package(OpenSSL) 找不到目标，头文件必须由 FK_ANDROID_SSL_DIR 提供
if [ ! -f "${FK_ANDROID_SSL_DIR:-}/include/openssl/aes.h" ]; then
  echo "[x] ${FK_ANDROID_SSL_DIR:-<未设置 FK_ANDROID_SSL_DIR>}/include/openssl/aes.h 不存在" >&2
  exit 1
fi

# -------------------------------
# 生成 fk_ver
# -------------------------------
printf '%s\n' "$FK_PROJECT_VERSION" > "$SOURCE_DIR/fk_ver"
sh "$SOURCE_DIR/genfkver.sh" || true

# -------------------------------
# 翻译文件（Android 下用宿主机 lrelease）
# -------------------------------
LRELEASE=$(command -v lrelease6 2>/dev/null || command -v lrelease)
for ts in zh_CN en_US vi_VN; do
  "$LRELEASE" "$SOURCE_DIR/lang/$ts.ts" -qm "$SOURCE_DIR/$ts.qm"
done

# -------------------------------
# 拷贝资源到 android/assets（含证书、服务器列表、版本文件）
# -------------------------------
cd "$SOURCE_DIR/android"
# copy_assets.sh 用的 Arch 证书路径在 Debian/Ubuntu 上不存在，先跳过该行
rm -f copy_assets.sh.tmp
sed -e 's/^function //' \
    -e 's#^cp -r /etc/ca-certificates/extracted/cadir.*#mkdir -p assets/res/certs#' \
    -e 's#^chmod 644 assets/res/certs/\*#:#' \
    copy_assets.sh > copy_assets.sh.tmp
sh copy_assets.sh.tmp || {
  echo '[!] copy_assets.sh 执行返回非零，继续后续步骤' >&2
}
rm -f copy_assets.sh.tmp

# CA 证书：libgit2 在 Android 上用 GIT_OPT_SET_SSL_CERT_LOCATIONS 的目录模式，
# 要求证书文件名为 OpenSSL X509 哈希格式（如 b204d74a.0）。
# 先拷贝系统证书，再用 openssl rehash 生成哈希命名，最后解引用符号链接（assets 不支持 symlink）。
mkdir -p assets/res/certs
rm -rf assets/res/certs/*
fk_cert_tmp=$(mktemp -d)
cp -L /etc/ssl/certs/*.pem "$fk_cert_tmp"/ 2>/dev/null || true
cp -L /etc/ssl/certs/*.crt "$fk_cert_tmp"/ 2>/dev/null || true
# 生成哈希命名的符号链接
if command -v openssl >/dev/null 2>&1; then
  openssl rehash "$fk_cert_tmp" 2>/dev/null || true
elif command -v c_rehash >/dev/null 2>&1; then
  c_rehash "$fk_cert_tmp" 2>/dev/null || true
fi
# 把哈希符号链接替换为实际文件，删除非哈希命名的原始文件
for f in "$fk_cert_tmp"/*; do
  [ -e "$f" ] || continue
  base=$(basename "$f")
  case "$base" in
    *.[0-9])  # 哈希命名的文件或链接
      if [ -L "$f" ]; then
        cp -L "$f" "assets/res/certs/$base"
      else
        cp -f "$f" "assets/res/certs/$base"
      fi
      ;;
  esac
done
rm -rf "$fk_cert_tmp"
fk_cert_count=$(ls -1 assets/res/certs 2>/dev/null | wc -l)
if [ "$fk_cert_count" -gt 0 ]; then
  echo "[+] 已生成 $fk_cert_count 个哈希命名的 CA 证书"
else
  echo "[!] 未生成任何 CA 证书，HTTPS 克隆可能失败" >&2
fi

# 服务器列表：优先 sparse clone，失败退回 raw 直链，仍失败写空列表
SERVER_LIST_REPO=${SERVER_LIST_REPO:-https://cnb.cool/chenshuzhiyi/freekill-server-list.git}
SERVER_LIST_PATH="assets/res/server-list.json"
if git clone --depth 1 --filter=blob:none --sparse "$SERVER_LIST_REPO" /tmp/server-list > /dev/null 2>&1; then
  git -C /tmp/server-list sparse-checkout set server-list.json || true
fi
if [ -f /tmp/server-list/server-list.json ]; then
  cp /tmp/server-list/server-list.json "$SERVER_LIST_PATH"
  echo '[+] 服务器列表取自 CNB 仓库'
else
  SERVER_LIST_URL=${SERVER_LIST_URL:-https://cnb.cool/chenshuzhiyi/freekill-server-list/-/git/raw/master/server-list.json}
  if ! curl --fail --location --show-error --retry 3 --connect-timeout 20 \
      "$SERVER_LIST_URL" -o "$SERVER_LIST_PATH"; then
    echo "[!] 获取服务器列表失败（$SERVER_LIST_REPO），写入空列表占位" >&2
    printf '[]\n' > "$SERVER_LIST_PATH"
  fi
fi
cp "$SOURCE_DIR/fk_ver" assets/res/fk_ver
cd "$SOURCE_DIR"

# -------------------------------
# 配置与编译
# -------------------------------
echo '[+] 配置 CMake（Android）'
rm -rf "$SOURCE_DIR/build"
# Android 下无 LinguistTools 组件，临时替换为 Linguist
sed -i.bak 's/LinguistTools/Linguist/g' "$SOURCE_DIR/CMakeLists.txt"

# 包名：androiddeployqt 会把 android/ 覆盖到默认模板上，
# 临时改写 AndroidManifest.xml 的 package，编译完立即还原。
MANIFEST_SRC="$SOURCE_DIR/android/AndroidManifest.xml"
MANIFEST_BAK=""
if [ "$APP_ID" != "org.notify.FreeKill" ] && [ -f "$MANIFEST_SRC" ]; then
  MANIFEST_BAK="$MANIFEST_SRC.bak"
  cp "$MANIFEST_SRC" "$MANIFEST_BAK"
  sed -i "s/package=\"[^\"]*\"/package=\"$APP_ID\"/" "$MANIFEST_SRC"
  echo "[+] applicationId: $(grep -o 'package="[^"]*"' "$MANIFEST_SRC" | head -1)"
fi

"$QT_ROOT_DIR/bin/qt-cmake" -S "$SOURCE_DIR" -B "$SOURCE_DIR/build" \
  -DCMAKE_BUILD_TYPE=MinSizeRel
mv "$SOURCE_DIR/CMakeLists.txt.bak" "$SOURCE_DIR/CMakeLists.txt"

echo '[+] 编译 APK'
cmake --build "$SOURCE_DIR/build" --parallel "$NPROC"

# 还原源码模板
if [ -n "$MANIFEST_BAK" ] && [ -f "$MANIFEST_BAK" ]; then
  mv "$MANIFEST_BAK" "$MANIFEST_SRC"
fi

APK_PATH=$(find "$SOURCE_DIR/build/android-build/build/outputs" -name '*.apk' | head -1)
if [ -z "${APK_PATH:-}" ] || [ ! -f "$APK_PATH" ]; then
  echo '[x] 未找到构建出的 APK' >&2
  exit 1
fi
# androiddeployqt 会扫描项目中的 test/qt-addons/main.qml，包括仅拓展包使用的 import。
# 检查最终 APK，防止只装了 SDK 而漏打 QML 插件或运行时加载的导入器。
if [ -f "$QT_ROOT_DIR/qml/QtQuick3D/Physics/qmldir" ]; then
  apk_files=$(unzip -Z1 "$APK_PATH")
  for plugin in qml_QtQuick3D_qquick3dplugin qml_QtQuick3D_AssetUtils_qtquick3dassetutilsplugin \
      qml_QtQuick3D_Physics_qquick3dphysicsplugin qml_QtQuick3D_Particles3D_qtquick3dparticles3dplugin \
      qml_QtQuick_Timeline_qtquicktimelineplugin qml_QtQuick_Particles_particlesplugin \
      qml_QtQuick_VectorImage_qquickvectorimageplugin plugins_assetimporters_assimp plugins_imageformats_qwebp; do
    case "$apk_files" in
      *"/lib${plugin}_arm64-v8a.so"*) ;;
      *) echo "[x] APK 缺少 Qt 插件 $plugin" >&2; exit 1 ;;
    esac
  done
else
  echo '[!] 当前 Android SDK 未安装整套 Qt 扩展，请更新构建镜像' >&2
fi
bash "$SOURCE_DIR/distro/android/check-web.sh" "$APK_PATH"
cp "$APK_PATH" "$ROOT_DIR/FreeKill-unsigned.apk"
rm -f "$SOURCE_DIR/CMakeLists.txt.bak"
echo "[*] 构建完成！输出文件：$ROOT_DIR/FreeKill-unsigned.apk"
