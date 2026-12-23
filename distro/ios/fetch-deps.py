#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""下载 iOS 依赖源码包并校验 SHA-256，然后安全解压。

依赖清单固定在同目录 sources.json，升级依赖时必须同时更新 URL 与哈希。
"""
import hashlib
import io
import json
from pathlib import Path
import sys
import tarfile
import urllib.request

root = Path(sys.argv[1]).resolve()
root.mkdir(parents=True, exist_ok=True)
sources = json.loads(Path(__file__).with_name("sources.json").read_text())
for name, spec in sources.items():
    print("Downloading", name, flush=True)
    with urllib.request.urlopen(spec["url"], timeout=120) as response:
        data = response.read()
    if hashlib.sha256(data).hexdigest() != spec["sha256"]:
        raise SystemExit("SHA256 mismatch: " + name)
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        try:
            archive.extractall(root, filter="data")
        except TypeError:
            # Python < 3.12（及未回溯 filter 的小版本）不支持 filter 参数；
            # 源码包已通过 SHA-256 校验，直接解压。
            archive.extractall(root)
