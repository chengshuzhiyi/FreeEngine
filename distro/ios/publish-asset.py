#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""把产物上传到 CNB：Release 附件或本次提交的构建附件。

自托管 macOS 节点没有 Docker，无法使用 cnbcool/attachments 插件，因此直接调 Open API：
    GET  /{repo}/-/releases/tags/{tag}                     取 release_id
    POST /{repo}/-/releases/{id}/asset-upload-url          取预签名上传地址
    PUT  <upload_url>                                      上传（不带 Authorization）
    POST <verify_url>                                      确认
"""
import argparse
import json
import os
import sys
import urllib.parse
import urllib.request
from pathlib import Path

API = os.environ.get("CNB_API_ENDPOINT", "https://api.cnb.cool").rstrip("/")
REPO = os.environ.get("CNB_REPO_SLUG", "")
TOKEN = os.environ.get("CNB_TOKEN", "")
HEADERS = {
    "Authorization": "Bearer " + TOKEN,
    "Accept": "application/vnd.cnb.api+json",
}


def request(url, data=None, method=None, auth=True):
    body = None
    headers = dict(HEADERS) if auth else {}
    if data is not None and not isinstance(data, bytes):
        body = json.dumps(data).encode()
        headers["Content-Type"] = "application/json"
    elif isinstance(data, bytes):
        body = data
        headers["Content-Type"] = "application/octet-stream"
    req = urllib.request.Request(url, data=body, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=300) as response:
        payload = response.read()
    return json.loads(payload) if payload else {}


def upload(file: Path, slot: dict):
    if not slot.get("upload_url"):
        raise RuntimeError("未返回 upload_url")
    request(slot["upload_url"], data=file.read_bytes(), method="PUT", auth=False)
    verify = slot.get("verify_url")
    if verify:
        request(verify, data={"ttl": 0}, method="POST")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("files", nargs="+")
    parser.add_argument("--tag", help="上传到该 Release")
    parser.add_argument("--commit", help="上传为该提交的构建附件")
    args = parser.parse_args()

    if not TOKEN or not REPO:
        print("[!] 缺少 CNB_TOKEN / CNB_REPO_SLUG，跳过上传")
        return 0

    if args.tag:
        info = request(f"{API}/{REPO}/-/releases/tags/{urllib.parse.quote(args.tag)}")
        release_id = info.get("id")
        if not release_id:
            print(f"[x] 未取到 Release {args.tag} 的 id", file=sys.stderr)
            return 1
        for name in args.files:
            path = Path(name)
            print(f"[+] 上传 {path.name} 到 Release {args.tag}")
            slot = request(
                f"{API}/{REPO}/-/releases/{release_id}/asset-upload-url",
                {"asset_name": path.name, "size": path.stat().st_size,
                 "overwrite": True, "ttl": 0},
                method="POST",
            )
            upload(path, slot)
        return 0

    if args.commit:
        for name in args.files:
            path = Path(name)
            print(f"[+] 上传 {path.name} 为构建附件（commit {args.commit}）")
            slot = request(
                f"{API}/{REPO}/-/git/commit-assets/{args.commit}/asset-upload-url",
                {"asset_name": path.name, "size": path.stat().st_size, "ttl": 0},
                method="POST",
            )
            upload(path, slot)
        return 0

    print("[!] 未指定 --tag 或 --commit，跳过上传")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
