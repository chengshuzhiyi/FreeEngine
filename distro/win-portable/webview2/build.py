"""Build the native webview plugin missing from the x64 MinGW kit."""
import argparse
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import urllib.request
import zipfile

NUGET = "1.0.2903.40"
BASE = Path(__file__).resolve().parent


def qt_source(cache, version):
    """Download the qtwebview source of the kit's own version, md5-checked."""
    name = f"qtwebview-everywhere-src-{version}.zip"
    folder = f"https://download.qt.io/archive/qt/{version.rsplit('.', 1)[0]}/{version}/submodules"
    path = cache / name
    if not path.exists():
        with urllib.request.urlopen(f"{folder}/{name}", timeout=120) as response:
            path.write_bytes(response.read())
    with urllib.request.urlopen(f"{folder}/md5sums.txt", timeout=120) as response:
        sums = response.read().decode()
    expected = next((line.split()[0] for line in sums.splitlines()
                     if line.strip().endswith(name)), None)
    if not expected:
        raise ValueError("No md5 for " + name)
    if hashlib.md5(path.read_bytes()).hexdigest() != expected:
        raise ValueError("Unexpected archive: " + name)
    return zipfile.ZipFile(path)



def archive(cache, name, url, sha):
    path = cache / name
    if not path.exists():
        with urllib.request.urlopen(url, timeout=120) as response:
            data = response.read()
        if hashlib.sha256(data).hexdigest() != sha:
            raise ValueError("Unexpected download: " + url)
        path.write_bytes(data)
    if hashlib.sha256(path.read_bytes()).hexdigest() != sha:
        raise ValueError("Unexpected archive: " + str(path))
    return zipfile.ZipFile(path)


def build(qt, cache, cxx, version):
    cache.mkdir(parents=True, exist_ok=True)
    with qt_source(cache, version) as src:
        for name in ("qwebview2webview.cpp", "qwebview2webview_p.h", "qwebview2webviewplugin.cpp", "windows.json"):
            text = src.read(f"qtwebview-everywhere-src-{version}/src/plugins/windows/{name}").decode().replace("\r\n", "\n")
            text = text.replace("#include <wrl.h>", '#include "mingw-callback.h"')
            text = text.replace("QString(L#statusValue)", "QString::fromLatin1(#statusValue)")
            # An absent/old Edge runtime, or leaving the page during startup,
            # must not result in a callback dereferencing a null pointer.
            text = text.replace("env->CreateCoreWebView2Controller",
                                "if (FAILED(result) || !env || !thisPtr) return E_FAIL;\n"
                                "                env->CreateCoreWebView2Controller")
            text = text.replace("hr = webview2->get_CookieManager",
                                "if (!webview2) return E_NOINTERFACE;\n"
                                "                hr = webview2->get_CookieManager")
            text = text.replace("hr = webview22->AddWebResourceRequestedFilter",
                                "if (!webview22) return E_NOINTERFACE;\n"
                                "                hr = webview22->AddWebResourceRequestedFilter")
            text = text.replace("    m_webviewController = nullptr;\n    m_webview = nullptr;",
                                "    if (m_webviewController) m_webviewController->Close();\n"
                                "    m_webviewController = nullptr;\n    m_webview = nullptr;")
            text = text.replace("[this](ICoreWebView2 *webview,", "[thisPtr](ICoreWebView2 *webview,")
            text = text.replace("return this->on", "if (!thisPtr) return S_FALSE;\n"
                                                "                                    return thisPtr->on")
            (cache / name).write_text(text)
    with archive(cache, "wv2.zip",
                 f"https://www.nuget.org/api/v2/package/Microsoft.Web.WebView2/{NUGET}",
                 "ef128016dd1e51c59178c827ed5b8aa3322c57afa8675d930f8109505542ad74") as sdk:
        header = sdk.read("build/native/include/WebView2.h")
        (cache / "WebView2.h").write_bytes(header)
        (cache / "WebView2Loader.dll").write_bytes(sdk.read("runtimes/win-x64/native/WebView2Loader.dll"))
        (cache / "WebView2-LICENSE.txt").write_bytes(sdk.read("LICENSE.txt"))
        (cache / "WebView2-NOTICE.txt").write_bytes(sdk.read("NOTICE.txt"))
    # GCC needs explicit UUIDs for QueryInterface, unlike MSVC's MIDL_INTERFACE.
    with (cache / "webview-iids.h").open("w") as out:
        for uuid, name in re.findall(r'MIDL_INTERFACE\("([-\da-fA-F]+)"\)\s*(\w+)\s*:', header.decode()):
            a, b, c, d, e = uuid.split("-")
            parts = [a, b, c] + re.findall("..", d + e)
            print(f"__CRT_UUID_DECL({name}, " + ", ".join("0x" + s for s in parts) + ")", file=out)
    includes = [f"-I{BASE}", "-I.", f"-I{qt}/include"]
    for mod in ("Core", "Gui", "WebView", "Widgets"):
        path = qt / "include" / ("Qt" + mod)
        includes.extend([f"-I{path}", f"-I{path}/{version}", f"-I{path}/{version}/Qt{mod}"])
    subprocess.run([qt / "bin/moc.exe", *includes, "qwebview2webviewplugin.cpp",
                    "-o", "qwebview2webviewplugin.moc"], cwd=cache, check=True)
    subprocess.run([cxx, "-std=c++17", "-shared", "-s", "-O2", "-DUNICODE", "-D_UNICODE",
                    "-DQT_NO_DEBUG", "-Wl,--no-insert-timestamp",
                    *includes, "qwebview2webview.cpp", "qwebview2webviewplugin.cpp",
                    f"-L{qt}/lib", "-lQt6WebView", "-lQt6Widgets", "-lQt6Gui", "-lQt6Core",
                    "WebView2Loader.dll", "-lurlmon", "-lole32", "-luuid", "-o", "qtwebview_webview2.dll"],
                   cwd=cache, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("qt", type=Path)
    parser.add_argument("cache", type=Path)
    parser.add_argument("--cxx", default=shutil.which("g++") or "g++")
    # mingw_64 的上级目录就是套件版本号，如 F:\Qt\6.11.3\mingw_64
    parser.add_argument("--qt-version", default=None)
    args = parser.parse_args()
    qt = args.qt.resolve()
    version = args.qt_version or qt.parent.name
    build(qt, args.cache.resolve(), args.cxx, version)
