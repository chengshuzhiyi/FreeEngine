#!/bin/sh
# 用 apksigner 签名 FreeKill 的未签名 APK
# 输入：$ROOT_DIR/FreeKill-unsigned.apk
# 输出：$ROOT_DIR/FreeKill-signed.apk
#
# 所需环境变量（由 CNB 密钥仓库经 imports 注入，或在本地手动 export）：
#   FX_KEYSTORE_BASE64   keystore 文件的 base64（避免二进制文件无法写进密钥仓库）
#   FX_KEYSTORE_PASSWORD keystore 密码
#   FX_KEY_ALIAS         key 别名
#   FX_KEY_PASSWORD      key 密码（JKS 通常与 keystore 密码相同）
#
# 用法：sh distro/android/sign-apk.sh
set -eu

ROOT_DIR=${ROOT_DIR:-/root}
WORK="$ROOT_DIR/apk-sign"
UNSIGNED="$ROOT_DIR/FreeKill-unsigned.apk"
SIGNED="$ROOT_DIR/FreeKill-signed.apk"

: "${FX_KEYSTORE_BASE64:?缺少 FX_KEYSTORE_BASE64（keystore 的 base64）}"
: "${FX_KEYSTORE_PASSWORD:?缺少 FX_KEYSTORE_PASSWORD}"
: "${FX_KEY_ALIAS:?缺少 FX_KEY_ALIAS}"

if [ ! -f "$UNSIGNED" ]; then
  echo "[x] 找不到未签名 APK：$UNSIGNED" >&2
  exit 1
fi

# apksigner 位于 SDK 的 build-tools 下
APKSIGNER=$(find "${ANDROID_SDK_ROOT:?缺少 ANDROID_SDK_ROOT}/build-tools" -name apksigner -type f |
  sort | tail -1)
ZIPALIGN=$(find "${ANDROID_SDK_ROOT}/build-tools" -name zipalign -type f | sort | tail -1)
if [ -z "${APKSIGNER:-}" ] || [ -z "${ZIPALIGN:-}" ]; then
  echo '[x] 未找到 apksigner / zipalign，请检查 ANDROID_SDK_ROOT/build-tools' >&2
  exit 1
fi

rm -rf "$WORK"
mkdir -p "$WORK"
printf '%s' "$FX_KEYSTORE_BASE64" | base64 -d > "$WORK/release.keystore"
chmod 600 "$WORK/release.keystore"

# 先 zipalign 再签名（Android 要求签名前对齐）
"$ZIPALIGN" -p -f 4 "$UNSIGNED" "$WORK/aligned.apk"

# 密钥密码未单独提供时沿用 keystore 密码（JKS 默认行为）
"$APKSIGNER" sign \
  --ks "$WORK/release.keystore" \
  --ks-pass "pass:$FX_KEYSTORE_PASSWORD" \
  --ks-key-alias "$FX_KEY_ALIAS" \
  --key-pass "pass:${FX_KEY_PASSWORD:-$FX_KEYSTORE_PASSWORD}" \
  --out "$SIGNED" \
  "$WORK/aligned.apk"

"$APKSIGNER" verify --print-certs "$SIGNED" | head -5

# 立即清除明文密钥材料
rm -rf "$WORK"
echo "[*] 签名完成：$SIGNED"
