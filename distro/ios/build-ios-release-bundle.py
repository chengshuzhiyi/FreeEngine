#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""组装「iOS 版及自签助手」发布压缩包。

产物结构（顶层保留一个文件夹，解压即用）：
    FreeEngine-<tag>-ios版及自签助手/
      双击一键启动.bat
      双击清理本机登录痕迹.bat
      使用说明.txt
      bin/launch.ps1
      bin/iloader.exe
      bin/LICENSE
      安装包/FreeEngine-<tag>-ios-arm64.ipa
"""
import argparse
import hashlib
import sys
import zipfile
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ipa", required=True, help="FreeEngine-<tag>-ios-arm64.ipa")
    parser.add_argument("--iloader", required=True, help="iloader.exe 路径")
    parser.add_argument("--version", required=True, help="版本标签，如 v0.5.30")
    parser.add_argument("--output", required=True, help="输出的 ZIP 路径")
    parser.add_argument("--template",
                        default=str(Path(__file__).with_name("selfsign") / "windows"),
                        help="自签模板目录（默认 distro/ios/selfsign/windows）")
    parser.add_argument("--license", default=None,
                        help="要打进 bin/LICENSE 的许可证文件（默认仓库根 LICENSE）")
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parents[2]
    template = Path(args.template).resolve()
    ipa = Path(args.ipa).resolve()
    iloader = Path(args.iloader).resolve()
    license_file = Path(args.license).resolve() if args.license else repo_root / "LICENSE"

    for path, label in ((ipa, "IPA"), (iloader, "iloader.exe"), (license_file, "LICENSE")):
        if not path.is_file():
            print(f"[x] 找不到 {label}：{path}", file=sys.stderr)
            return 1
    for name in ("双击一键启动.bat", "双击清理本机登录痕迹.bat", "bin/launch.ps1", "使用说明-template.txt"):
        if not (template / name).is_file():
            print(f"[x] 自签模板缺少文件：{template / name}", file=sys.stderr)
            return 1

    output = Path(args.output).resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists():
        output.unlink()

    ipa_bytes = ipa.read_bytes()
    ipa_sha = hashlib.sha256(ipa_bytes).hexdigest()
    root_name = f"FreeEngine-{args.version}-ios版及自签助手"
    prefix = f"{root_name}/"

    readme_text = (template / "使用说明-template.txt").read_text(encoding="utf-8-sig")
    launch_text = (template / "bin/launch.ps1").read_text(encoding="utf-8-sig")

    def text_with_bom(text: str) -> bytes:
        # PowerShell 5.1 需要 UTF-8 BOM + CRLF 才能正确解析中文
        return text.replace("\r\n", "\n").replace("\n", "\r\n").encode("utf-8-sig")

    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        def add_bytes(name: str, data: bytes, compress: bool = True):
            info = zipfile.ZipInfo(prefix + name)
            info.create_system = 3
            info.external_attr = 0o644 << 16
            info.compress_type = zipfile.ZIP_DEFLATED if compress else zipfile.ZIP_STORED
            archive.writestr(info, data)

        # 批处理入口保持纯 ASCII（Windows cmd 对非 ASCII 编码敏感）
        for name in ("双击一键启动.bat", "双击清理本机登录痕迹.bat"):
            raw = (template / name).read_bytes()
            if any(byte >= 128 for byte in raw):
                print(f"[x] 批处理文件包含非 ASCII 字节：{name}", file=sys.stderr)
                return 1
            add_bytes(name, raw.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))

        add_bytes("使用说明.txt", text_with_bom(readme_text))
        add_bytes("bin/launch.ps1", text_with_bom(launch_text))
        add_bytes("bin/iloader.exe", iloader.read_bytes())
        add_bytes("bin/LICENSE", license_file.read_bytes())
        # IPA 本身已是压缩包，STORED 避免无意义的二次压缩耗时
        add_bytes(f"安装包/{ipa.name}", ipa_bytes, compress=False)

    with zipfile.ZipFile(output) as archive:
        names = archive.namelist()
        required = [
            prefix + "双击一键启动.bat",
            prefix + "双击清理本机登录痕迹.bat",
            prefix + "使用说明.txt",
            prefix + "bin/launch.ps1",
            prefix + "bin/iloader.exe",
            prefix + "bin/LICENSE",
            prefix + f"安装包/{ipa.name}",
        ]
        missing = [name for name in required if name not in names]
        if missing:
            print("[x] ZIP 缺少条目：" + ", ".join(missing), file=sys.stderr)
            return 1
        if hashlib.sha256(archive.read(prefix + f"安装包/{ipa.name}")).hexdigest() != ipa_sha:
            print("[x] ZIP 内 IPA 校验失败", file=sys.stderr)
            return 1

    print(f"[+] 已生成发布压缩包：{output}（{output.stat().st_size} 字节）")
    print(f"    IPA sha256: {ipa_sha}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
