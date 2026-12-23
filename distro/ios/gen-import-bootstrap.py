#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""扫描运行时 QML 的 import，生成 iOS 静态 Qt 的 QML 插件引导文件。

iOS 使用静态 Qt：运行时 ``import`` 的每个 QML 模块都必须在链接期被显式引入，
否则只在打开对应页面时才会报 "module ... is not installed"。
引导文件内容由本脚本从真实源码推导，避免手工维护漏模块。

用法：
    python3 distro/ios/gen-import-bootstrap.py [源码目录] [-o 输出文件] [--check]

``--check`` 只比较不写入，用于 CI 断链检查。
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

# 运行时会被加载的 QML 目录（服务端扩展包不在其中：它们由玩家安装，无法静态链接）
SCAN_DIRS = ("Fk", "LunarLtk", "ltk")

# 这些 URI 不属于 Qt 模块，或只服务于设计器，静态链接时不需要
SKIP_URIS = {
    "QtQuick.tooling",
    "QtQml.Models",  # 由 QtQml 提供，重复 import 无意义
}

# 源码里没有 import、但运行时由 C++ 指定的模块，必须强制链接。
# QtQuick.Controls.Material：src/freekill.cpp 对非 Android 平台调用
# QQuickStyle::setStyle("Material")，样式插件不链接会静默回退到 Basic。
FORCED_URIS = {
    "QtQuick.Controls.Material",
}

HEADER = """// SPDX-License-Identifier: GPL-3.0-or-later
// 自动生成，请勿手工修改。
// 生成：python3 distro/ios/gen-import-bootstrap.py
// 作用：iOS 静态 Qt 下向 QML 插件扫描器暴露运行时真正用到的模块。
"""


def is_local(uri: str) -> bool:
    """本地 QML 模块（Fk、LunarLtk、ltk 等）不参与静态链接。"""
    head = uri.split(".")[0]
    return head not in ("Qt", "QtQuick", "QtQml", "QtMultimedia", "QtWebView",
                        "QtWebSockets", "QtCore", "Qt5Compat", "QtCharts",
                        "QtQuick3D", "Qt.labs", "QtQml")


def collect(root: Path, exclude: set[str]) -> list[str]:
    uris = {uri for uri in FORCED_URIS if uri not in exclude}
    for name in SCAN_DIRS:
        base = root / name
        if not base.is_dir():
            continue
        for path in base.rglob("*.qml"):
            try:
                text = path.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            for line in text.splitlines():
                line = line.strip()
                if not line.startswith("import "):
                    continue
                parts = line.split()
                if len(parts) < 2:
                    continue
                uri = parts[1]
                if uri.startswith('"') or uri.endswith(".qml"):
                    continue  # 目录 / 显式文件 import，交给 QML 自己的路径解析
                if is_local(uri) or uri in SKIP_URIS or uri in exclude:
                    continue
                uris.add(uri)
    return sorted(uris)


def render(uris: list[str]) -> str:
    body = "\n".join(f"import {uri}" for uri in uris)
    return f"{HEADER}{body}\n\nQtObject {{}}\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("source", nargs="?", default=".", help="FreeEngine 源码根目录")
    parser.add_argument("-o", "--output", help="输出文件；缺省打印到标准输出")
    parser.add_argument("--check", action="store_true", help="只比较，不写入")
    parser.add_argument("--exclude", action="append", default=[],
                        help="不写入引导文件的模块 URI（可重复）；用于套件未安装的可选模块")
    args = parser.parse_args()

    root = Path(args.source).resolve()
    uris = collect(root, set(args.exclude))
    text = render(uris)

    if args.check:
        output = Path(args.output or root / "ios/ImportBootstrap.qml")
        if not output.is_file() or output.read_text(encoding="utf-8") != text:
            print(f"[x] {output} 与源码 import 不一致，请重新生成", file=sys.stderr)
            return 1
        print(f"[+] QML 插件引导文件已是最新：{output}")
        return 0

    if not args.output:
        sys.stdout.write(text)
        return 0

    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(text, encoding="utf-8")
    print(f"[+] 生成 {output}（{len(uris)} 个模块）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
