#!/bin/sh
# 从 CHANGELOG.md 裁剪当前版本的发布说明，输出到 $DESC_FILE（默认 .release_desc.md）。
#
# 用法：
#   RELEASE_TAG=v0.5.29 sh distro/cnb/release-desc.sh
#   未设置 RELEASE_TAG 时依次退回 CNB_BRANCH、git describe。
#
# 供 tag_push / 手动重建 / Arch/deb/便携等流水线共用，保证 Release 描述一致。
set -eu

DESC_FILE="${DESC_FILE:-.release_desc.md}"
ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
cd "$ROOT_DIR"

CURRENT_TAG="${RELEASE_TAG:-${CNB_BRANCH:-}}"
if [ -z "$CURRENT_TAG" ]; then
  CURRENT_TAG="$(git describe --tags --abbrev=0 2>/dev/null || true)"
fi

if [ -z "$CURRENT_TAG" ]; then
  echo '[!] 无法确定发布标签，跳过 changelog 裁剪' >&2
  : > "$DESC_FILE"
  exit 0
fi

git fetch --tags --force > /dev/null 2>&1 || true
PREV_TAG="$(git tag --sort=-creatordate |
  awk -v cur="$CURRENT_TAG" '$0==cur{found=1;next} found{print;exit}')"
TAG_ALT="${CURRENT_TAG#v}"

fk_find_ver_line() {
  # 转义点号；POSIX sh 不支持 ${var//a/b}
  fk_v="$(printf '%s' "$1" | sed 's/\./\\./g')"
  grep -nE "^#{1,6}[[:space:]]+v?${fk_v}([[:space:]]|\$)" CHANGELOG.md 2>/dev/null \
    | head -1 | cut -d: -f1
}

START=""
END=""
if [ -f CHANGELOG.md ]; then
  START="$(fk_find_ver_line "$TAG_ALT" || true)"
fi

if [ -n "$START" ]; then
  if [ -n "$PREV_TAG" ]; then
    END="$(fk_find_ver_line "${PREV_TAG#v}" || true)"
  fi
  if [ -n "$END" ] && [ "$END" -gt "$START" ]; then
    sed -n "${START},$((END-1))p" CHANGELOG.md > "$DESC_FILE"
  else
    sed -n "${START},\$p" CHANGELOG.md \
      | awk 'NR==1{print;next} /^#{1,6}[[:space:]]/{exit} {print}' \
      > "$DESC_FILE"
  fi
else
  echo "[!] CHANGELOG.md 中没有 ${TAG_ALT} 的版本标题" >&2
  printf '%s\n' "$CURRENT_TAG" > "$DESC_FILE"
fi

echo "[+] 发布说明：$(wc -l < "$DESC_FILE") 行（$CURRENT_TAG）"
