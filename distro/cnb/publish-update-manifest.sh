#!/bin/sh
# 生成 update.json 并发布到当前仓库的 update-manifest 分支。
#
# 依赖：curl、git；环境变量 CNB_TOKEN（读取 release 列表）、CNB_REPO_SLUG。
# 推送复用当前检出仓库的 origin 凭据，不需要把 token 拼进 URL。
# MANIFEST_STRICT=1 时失败即退出非 0；默认只告警（客户端会回退解析 Releases 页面）。
set -eu

STRICT="${MANIFEST_STRICT:-0}"
warn() {
  echo "[!] $*" >&2
  if [ "$STRICT" = "1" ]; then
    exit 1
  fi
  exit 0
}

[ -n "${CNB_TOKEN:-}" ] || warn "缺少 CNB_TOKEN，跳过更新清单发布"
[ -n "${CNB_REPO_SLUG:-}" ] || warn "缺少 CNB_REPO_SLUG，跳过更新清单发布"

API="${CNB_API_ENDPOINT:-https://api.cnb.cool}"
API="${API%/}"
REPO="$CNB_REPO_SLUG"
TAG="${RELEASE_TAG:-${CNB_BRANCH:-unknown}}"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "[+] 获取 release 列表：$API/$REPO/-/releases"
if ! curl -fsSL \
  -H "Authorization: Bearer $CNB_TOKEN" \
  -H "Accept: application/vnd.cnb.api+json" \
  "$API/$REPO/-/releases?page=1&page_size=20" \
  -o "$TMP/releases.json"; then
  warn "获取 release 列表失败"
fi

# 接口应返回数组
FIRST="$(tr -d ' \r\n\t' < "$TMP/releases.json" | cut -c1)"
if [ "$FIRST" != "[" ]; then
  warn "release 接口返回的不是数组：$(head -c 200 "$TMP/releases.json")"
fi

NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
{
  printf '{"schema":1,"repo":"%s","generated_at":"%s","releases":' "$REPO" "$NOW"
  cat "$TMP/releases.json"
  printf '}'
} > "$TMP/update.json"

# 在当前仓库里用 plumbing 构造一个只含 update.json 的根提交，
# 不切换分支、不动工作区，直接 force push 到 update-manifest。
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

BLOB="$(git hash-object -w "$TMP/update.json")"
TREE="$(printf '100644 blob %s\tupdate.json\n' "$BLOB" | git mktree)"
COMMIT="$(git -c user.name='FreeKill CI' -c user.email='ci@freekill.local' \
  commit-tree "$TREE" -m "chore: update manifest $TAG")"

echo "[+] 推送 update-manifest 分支"
if ! git push -f origin "$COMMIT:refs/heads/update-manifest"; then
  warn "推送 update-manifest 分支失败（请确认当前仓库有推送权限）"
fi

echo "[+] 更新清单已发布：https://cnb.cool/${REPO}/-/git/raw/update-manifest/update.json"
