#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""等待 CNB 上指定标签的 Release 出现。

iOS 产物要挂到 CNB Release 时，Release 由 CNB 的发布流水线（tag_push / 手动重建）
创建，而那条流水线通常比 iOS 构建更慢。这里轮询直到 Release 出现，
避免"上传早于创建"导致 404。

用法：
    python3 distro/ios/wait-release.py v0.5.30 [--timeout 5400] [--interval 30]

环境变量：CNB_TOKEN、CNB_REPO_SLUG、CNB_API_ENDPOINT（默认 https://api.cnb.cool）
"""
import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = os.environ.get("CNB_API_ENDPOINT", "https://api.cnb.cool").rstrip("/")
REPO = os.environ.get("CNB_REPO_SLUG", "")
TOKEN = os.environ.get("CNB_TOKEN", "")


def probe(tag: str):
    """返回 release id；不存在返回 None；其它错误抛 RuntimeError。"""
    url = f"{API}/{REPO}/-/releases/tags/{urllib.parse.quote(tag)}"
    req = urllib.request.Request(url, headers={
        "Authorization": "Bearer " + TOKEN,
        "Accept": "application/vnd.cnb.api+json",
    })
    try:
        with urllib.request.urlopen(req, timeout=60) as response:
            payload = response.read()
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        detail = error.read()[:300].decode("utf-8", "replace")
        raise RuntimeError(f"HTTP {error.code} {detail}") from None
    data = json.loads(payload) if payload else {}
    return data.get("id")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("tag")
    parser.add_argument("--timeout", type=int, default=5400, help="最长等待秒数")
    parser.add_argument("--interval", type=int, default=30, help="轮询间隔秒数")
    args = parser.parse_args()

    if not TOKEN or not REPO:
        print("[!] 缺少 CNB_TOKEN / CNB_REPO_SLUG，跳过等待")
        return 0

    waited = 0
    while True:
        try:
            release_id = probe(args.tag)
        except RuntimeError as error:
            print(f"[x] 查询 Release 失败：{error}", file=sys.stderr)
            return 1
        if release_id:
            print(f"[+] Release {args.tag} 已就绪（id={release_id}），等待 {waited}s")
            return 0
        if waited >= args.timeout:
            print(f"[x] 等待 Release {args.tag} 超时（{args.timeout}s）。\n"
                  f"    请确认 CNB 上已为该标签创建 Release：推 tag 后由 tag_push 流水线创建，"
                  f"或用 CNB 的「重建发布」手动跑一次。", file=sys.stderr)
            return 1
        print(f"[*] Release {args.tag} 尚未创建，{args.interval}s 后重试（已等待 {waited}s）")
        time.sleep(args.interval)
        waited += args.interval


if __name__ == "__main__":
    raise SystemExit(main())
