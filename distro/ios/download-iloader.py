#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""下载 iloader 的 Windows 可执行文件，供组装 iOS 自签助手压缩包使用。

默认固定版本与 SHA-256，避免上游更新导致产物不可复现或混入被篡改的二进制。
"""
import argparse
import hashlib
import sys
import urllib.request
from pathlib import Path

ILOADER_VERSION = "v2.4.5"
ILOADER_SHA256 = "5aa357186a9dee86d3e52e876f38e1d33fd1f17add33aa4780129abdc221e833"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("output", help="保存 iloader.exe 的路径")
    parser.add_argument("--version", default=ILOADER_VERSION)
    parser.add_argument("--sha256", default=ILOADER_SHA256)
    args = parser.parse_args()

    url = f"https://github.com/nab138/iloader/releases/download/{args.version}/iloader-windows-x64.exe"
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)

    print(f"[+] 下载 iloader {args.version}: {url}")
    request = urllib.request.Request(url, headers={"User-Agent": "FreeEngine-iOS-bundler"})
    with urllib.request.urlopen(request, timeout=180) as response:
        data = response.read()

    digest = hashlib.sha256(data).hexdigest()
    if args.sha256 and digest != args.sha256.lower():
        print(f"[x] iloader SHA-256 不匹配：期望 {args.sha256}，实际 {digest}", file=sys.stderr)
        return 1
    output.write_bytes(data)
    print(f"[+] 已保存 {output}（{len(data)} 字节，sha256={digest}）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
