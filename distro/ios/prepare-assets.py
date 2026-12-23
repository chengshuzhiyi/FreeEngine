#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""把运行期资源铺设进已编译好的 iOS app，并写入版本标记。

只拷贝源码树里的运行期资源，绝不拷贝构建产物（.o/.a/Xcode 中间文件）。
"""
import hashlib
import json
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

src, dest, host = (Path(p).resolve() for p in sys.argv[1:4])
if dest.exists():
    raise SystemExit(f"目标已存在，拒绝覆盖：{dest}")
dest.mkdir(parents=True)

# 运行期按工作目录加载的 QML / Lua / 素材
for name in ("audio", "fonts", "image", "lua", "ltk", "LunarLtk", "Fk"):
    shutil.copytree(src / name, dest / name)

# 内置扩展包（freekill-core 若存在，deploycore.sh 已把它铺成标准目录结构）
packages = dest / "packages"
packages.mkdir()
for name in ("standard", "standard_cards", "maneuvering", "test"):
    source = src / "packages" / name
    if source.is_dir():
        shutil.copytree(source, packages / name)
(packages / "test" / "test.lua").unlink(missing_ok=True)

# 数据库初始化脚本：首次启动时由 Sqlite3 建库
for name in ("packages", "server", "client"):
    (dest / name).mkdir(exist_ok=True)
    for sql in (src / name).glob("*.sql"):
        shutil.copy2(sql, dest / name / sql.name)

for name in ("LICENSE", "waiting_tips.txt"):
    if (src / name).is_file():
        shutil.copy2(src / name, dest / name)

# 翻译：用宿主 Qt 的 lrelease 现场生成（iOS 套件不带 LinguistTools）
lrelease = host / "bin/lrelease"
if not lrelease.is_file():
    raise SystemExit(f"找不到宿主 lrelease：{lrelease}（QT_HOST_PATH 指向的 Qt 是否完整？）")
for lang in ("zh_CN", "en_US", "vi_VN"):
    subprocess.run([str(lrelease), str(src / "lang" / (lang + ".ts")),
                    "-qm", str(dest / (lang + ".qm"))], check=True)

# 资源修订号：源码提交 + iOS 适配层（ios/ 与 distro/ios/）的内容哈希。
# 适配层一改就必须重铺资源，因此不能只用 git 提交号。
digest = hashlib.sha256()
for directory in ("ios", "distro/ios"):
    for path in sorted((src / directory).rglob("*")):
        if "__pycache__" in path.parts or path.suffix == ".pyc":
            continue
        if path.is_file():
            digest.update(path.relative_to(src).as_posix().encode())
            digest.update(path.read_bytes())
revision = subprocess.check_output(
    ["git", "-C", str(src), "rev-parse", "HEAD"], text=True).strip()
revision += "-" + digest.hexdigest()
(dest / "ios-source-revision").write_text(revision + "\n")

# 版本号唯一来源：CMakeLists.txt 的 project(FreeKill VERSION x.y.z)
match = re.search(r"project\(FreeKill VERSION ([\d.]+)\)", (src / "CMakeLists.txt").read_text())
if not match:
    raise SystemExit("无法从 CMakeLists.txt 识别版本号")
version = match.group(1)
(dest / "fk_ver").write_text(version + "\n")

# 服务器列表：拉取失败时回退到仓库内已有文件，再退化为空列表，避免离线构建直接失败
target = dest / "server-list.json"
local = src / "server-list.json"
url = "https://raw.githubusercontent.com/Qsgs-Fans/freekill-server-list/master/server-list.json"
try:
    with urllib.request.urlopen(url, timeout=60) as response:
        data = response.read()
    json.loads(data)
    target.write_bytes(data)
    print("[+] 服务器列表：远端")
except Exception as error:  # noqa: BLE001 - 网络失败不应阻断本地构建
    if local.is_file():
        json.loads(local.read_text())
        shutil.copy2(local, target)
        print(f"[!] 服务器列表：改用仓库内文件（远端失败：{error}）")
    else:
        target.write_text("[]\n")
        print(f"[!] 服务器列表：写入空列表（远端失败：{error}）")

print("Staged resources for", revision, "version", version)
