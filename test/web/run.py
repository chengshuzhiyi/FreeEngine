"""Run with Python 3, supplying the path to a deployed FreeKill.exe."""
import http.server
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading


class Page(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write(b'<title>Test</title><body><script>document.body.textContent="fk-"+(6*7)</script>')


exe = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as temp, http.server.ThreadingHTTPServer(("127.0.0.1", 0), Page) as server:
    work = Path(temp)
    for path in ("Fk", "image", "packages"):
        (work / path).mkdir()
    if len(sys.argv) > 2:
        for module in ("Fk", "LunarLtk"):
            shutil.copytree(Path(sys.argv[2]) / module, work / module, dirs_exist_ok=True)
        shutil.copy(Path(__file__).with_name("pages.qml"), work / "Fk/main.qml")
    else:
        shutil.copy(Path(__file__).with_name("main.qml"), work / "Fk")
    for path in ("packages/init.sql", "image/icon.png"):
        shutil.copy(exe.parent / path, work / path)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    proc = subprocess.run([exe, "http://127.0.0.1:%d/" % server.server_port], cwd=work, timeout=30)
    server.shutdown()
    log = (work / "freekill.server.log").read_text(encoding="utf-8")
    print(log)
    if proc.returncode or "FK_WEB_OK" not in log:
        raise SystemExit(f"Web test failed ({proc.returncode})")
