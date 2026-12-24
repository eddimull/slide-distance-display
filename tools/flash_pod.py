#!/usr/bin/env python3
"""Flash a fresh SlidePod over USB and register it on seventh.app.

    python3 tools/flash_pod.py login              # once: sign in as an admin
    python3 tools/flash_pod.py flash              # the latest release, rev 0.3
    python3 tools/flash_pod.py flash --loop       # one pod after another

flash writes the whole flash (bootloader, partition table and app) from the
published release's factory image, after erasing everything (a pod flashed
again forgets its name, settings and pairings). It then restarts the pod,
reads its startup log for its serial, firmware and distance sensor, and
registers it with seventh.app (the admin panel's Pod units, "Flashed").

login opens the admin sign-in in the browser (Google, an admin address) and
asks you to allow this tool; its token is kept in ~/.config/seventh/ and can
only register flashed pods. It lapses after 90 days: log in again.

Needs pyserial and esptool (pip install pyserial esptool), or PlatformIO's
copies, which are used when they're installed.
"""

from __future__ import annotations

import argparse
import hashlib
import http.server
import json
import os
import re
import secrets
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from pathlib import Path

RELEASE = "https://github.com/eddimull/slide-distance-display/releases/download/firmware"
SERVER = os.environ.get("SEVENTH_SERVER", "https://seventh.app")
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "seventh" / "flash.json"
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "seventh" / "firmware"
ESPRESSIF_VID = 0x303A
PIO = Path.home() / ".platformio"

try:
    import serial
    import serial.tools.list_ports
except ImportError:
    pio_site = sorted((PIO / "penv" / "lib").glob("python3*/site-packages"))
    if pio_site:
        sys.path.append(str(pio_site[-1]))
    try:
        import serial
        import serial.tools.list_ports
    except ImportError:
        sys.exit("Needs pyserial: pip install pyserial esptool")


def say(msg: str = "") -> None:
    print(msg, flush=True)


def fail(msg: str) -> None:
    raise SystemExit(f"\n✗ {msg}")


# ── Config (the token) ──────────────────────────────────────────────────


def load_config() -> dict:
    try:
        return json.loads(CONFIG.read_text())
    except (OSError, ValueError):
        return {}


def save_config(cfg: dict) -> None:
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    tmp = CONFIG.with_suffix(".tmp")
    tmp.write_text(json.dumps(cfg, indent=1))
    tmp.chmod(0o600)
    tmp.replace(CONFIG)


# ── login ───────────────────────────────────────────────────────────────


def login(server: str) -> str:
    """The admin page hands a token to a listener on this computer."""
    state = secrets.token_urlsafe(24)
    got: dict = {}

    class Callback(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            url = urllib.parse.urlparse(self.path)
            q = urllib.parse.parse_qs(url.query)
            ok = url.path == "/callback" and q.get("state") == [state] and q.get("token")
            if ok:
                got["token"] = q["token"][0]
            self.send_response(200 if ok else 400)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            body = ("Signed in. You can close this tab and go back to the terminal."
                    if ok else "That wasn't the sign-in this tool asked for.")
            self.wfile.write(
                f"<!DOCTYPE html><meta charset=utf-8><title>Seventh</title>"
                f"<body style='font:16px system-ui;background:#0F1115;color:#E8EAED;"
                f"display:grid;place-items:center;min-height:90vh'><p>{body}</p>".encode())

        def log_message(self, *args):
            pass

    httpd = http.server.HTTPServer(("127.0.0.1", 0), Callback)
    port = httpd.server_address[1]
    url = f"{server}/admin/cli-token?" + urllib.parse.urlencode({"port": port, "state": state})
    say("Signing in: allow the flashing tool in the browser.")
    say(f"If no browser opens, go to:\n  {url}")
    webbrowser.open(url)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    deadline = time.time() + 300
    while "token" not in got and time.time() < deadline:
        time.sleep(0.2)
    httpd.shutdown()
    if "token" not in got:
        fail("No sign-in after 5 minutes.")
    cfg = load_config()
    cfg["servers"] = {**cfg.get("servers", {}), server: {"token": got["token"]}}
    save_config(cfg)
    say(f"✓ Signed in to {server}.")
    return got["token"]


def token_for(server: str) -> str | None:
    return load_config().get("servers", {}).get(server, {}).get("token")


# ── Firmware ────────────────────────────────────────────────────────────


def fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "seventh-flash-pod"})
    with urllib.request.urlopen(req, timeout=60) as res:
        return res.read()


def manifest(beta: bool) -> dict:
    name = "manifest-beta.json" if beta else "manifest.json"
    try:
        return json.loads(fetch(f"{RELEASE}/{name}?t={int(time.time())}"))
    except (urllib.error.URLError, ValueError) as e:
        fail(f"Couldn't read the release's {name}: {e}")


def release_image(rev: int, beta: bool) -> tuple[Path, str]:
    """The factory image for [rev] from the latest release (or beta), and
    its version, downloaded once and checked against the manifest."""
    m = manifest(beta)
    version = m["version"]
    build = m.get("builds", {}).get(str(rev))
    if build is None:
        fail(f"Release {version} has no build for rev {rev}.")
    factory = build.get("factory")
    if factory is None and not beta:
        # Promoted before factory images: the beta of the same version may have one.
        b = manifest(True)
        if b.get("version") == version:
            factory = b.get("builds", {}).get(str(rev), {}).get("factory")
    if factory is None:
        fail(f"Release {version} has no factory image (releases have them from 0.6.15 on).\n"
             f"  Flash a build of your own with --image (see --help).")
    path = CACHE / factory["file"]
    if not path.exists() or hashlib.sha256(path.read_bytes()).hexdigest() != factory["sha256"]:
        say(f"Downloading {factory['file']}…")
        data = fetch(f"{RELEASE}/{factory['file']}")
        if len(data) != factory["size"] or hashlib.sha256(data).hexdigest() != factory["sha256"]:
            fail(f"{factory['file']} doesn't match the manifest; not flashing it.")
        CACHE.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    return path, version


# ── The pod ─────────────────────────────────────────────────────────────


def pod_ports() -> list:
    return [p for p in serial.tools.list_ports.comports() if p.vid == ESPRESSIF_VID]


def wait_for_port(port: str | None) -> str:
    if port:
        return port
    shown = False
    while True:
        found = pod_ports()
        if len(found) == 1:
            return found[0].device
        if len(found) > 1:
            fail("More than one pod is plugged in: " + ", ".join(p.device for p in found)
                 + ". Unplug the others, or pick one with --port.")
        if not shown:
            say("Plug in a pod… (a pod that won't show up: hold its BOOT button while plugging"
                " it in)")
            shown = True
        time.sleep(0.5)


def wait_gone(port: str) -> None:
    say("Unplug it, and plug in the next one (Ctrl-C to stop).")
    while any(p.device == port for p in serial.tools.list_ports.comports()):
        time.sleep(0.5)


def esptool_cmd() -> list[str]:
    try:
        import esptool  # noqa: F401
        return [sys.executable, "-m", "esptool"]
    except ImportError:
        pass
    script = PIO / "packages" / "tool-esptoolpy" / "esptool.py"
    if script.exists():
        py = PIO / "penv" / "bin" / "python"
        return [str(py if py.exists() else sys.executable), str(script)]
    fail("Needs esptool: pip install esptool")


def flash(port: str, image: Path) -> str:
    """Erases the pod and writes [image] at 0; returns its MAC (esptool's)."""
    cmd = esptool_cmd() + [
        "--chip", "esp32s3", "--port", port, "--baud", "921600",
        "--before", "default_reset", "--after", "hard_reset",
        "write_flash", "--erase-all", "0x0", str(image),
    ]
    say(f"Flashing {image.name} on {port}…")
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    mac = None
    out = []
    for line in proc.stdout:
        out.append(line)
        if m := re.match(r"MAC: ([0-9a-f:]{17})", line.strip()):
            mac = m.group(1)
        if line.startswith(("Writing at", "Erasing flash", "Hash of data verified", "Chip is")):
            say("  " + line.strip())
    if proc.wait() != 0 or mac is None:
        tail = "".join(out[-12:])
        fail(f"esptool failed:\n{tail}\n  A pod that won't connect: hold BOOT, plug it in, and try again.")
    return mac.replace(":", "").upper()


def boot_log(port: str, seconds: float = 20) -> list[str]:
    """Restarts the pod and reads its startup log, until it's ready (or an
    error, or [seconds])."""
    deadline = time.time() + 10
    while not any(p.device == port for p in serial.tools.list_ports.comports()):
        if time.time() > deadline:
            fail(f"{port} didn't come back after flashing.")
        time.sleep(0.2)
    s = serial.Serial()
    s.port, s.baudrate, s.timeout = port, 115200, 0.5
    s.dtr, s.rts = False, False
    for _ in range(20):
        try:
            s.open()
            break
        except serial.SerialException:
            time.sleep(0.25)
    else:
        fail(f"Couldn't open {port}.")
    # A restart, so the log is read from the top.
    s.rts = True
    time.sleep(0.1)
    s.rts = False
    lines = []
    end = time.time() + seconds
    while time.time() < end:
        raw = s.readline()
        if not raw:
            continue
        line = raw.decode(errors="replace").strip()
        if not line.startswith("#"):
            continue
        lines.append(line)
        if "SlidePod ready" in line or "ERROR" in line:
            break
    s.close()
    return lines


def read_pod(lines: list[str]) -> dict:
    pod: dict = {}
    for line in lines:
        if m := re.match(r"# (.+), serial ([0-9A-F]{12}), firmware (\S+)", line):
            pod.update(name=m.group(1), serial=m.group(2), firmware=m.group(3))
        if m := re.match(r"# SlidePod ready \(ToF (\S+)\)", line):
            pod["sensor"] = m.group(1)
        if "ERROR" in line:
            pod.setdefault("errors", []).append(line[2:])
    return pod


# ── Registering ─────────────────────────────────────────────────────────


def register(server: str, token: str, pod: dict, rev: int) -> tuple[int, dict]:
    body = json.dumps({"serial": pod["serial"], "hardware": rev, "sensor": pod.get("sensor"),
                       "firmware": pod["firmware"]}).encode()
    req = urllib.request.Request(
        f"{server}/api/provision/pods", data=body, method="POST",
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json",
                 "Accept": "application/json", "User-Agent": "seventh-flash-pod"})
    try:
        with urllib.request.urlopen(req, timeout=30) as res:
            return res.status, json.loads(res.read() or b"{}")
    except urllib.error.HTTPError as e:
        try:
            detail = json.loads(e.read() or b"{}")
        except ValueError:
            detail = {}
        return e.code, detail


def one_pod(args, port: str, image: Path, version: str | None, token: str | None) -> str | None:
    mac = flash(port, image)
    say("Reading its startup log…")
    lines = boot_log(port)
    pod = read_pod(lines)
    for line in lines:
        say("  " + line)
    if "serial" not in pod or "sensor" not in pod:
        fail("The pod didn't finish starting up (log above): not registered.")
    if pod["serial"] != mac:
        fail(f"The pod says serial {pod['serial']}, but esptool saw {mac}: not registered.")
    if version and pod["firmware"] != version:
        fail(f"The pod runs {pod['firmware']}, not {version}: not registered.")
    if pod.get("errors"):
        fail("The pod reported errors (above): not registered.")
    say(f"✓ {pod['name']} ({pod['serial']}): firmware {pod['firmware']}, {pod['sensor']}")
    if args.no_register:
        return token
    if token is None:
        token = login(args.server)
    status, res = register(args.server, token, pod, args.rev)
    if status in (401, 403):
        say("The sign-in has lapsed: signing in again.")
        token = login(args.server)
        status, res = register(args.server, token, pod, args.rev)
    if status == 201:
        say(f"✓ Registered on {args.server}.")
    elif status == 200:
        say(f"✓ Already registered on {args.server}: flashed again.")
    else:
        fail(f"Registering failed ({status}): {res.get('message', res)}\n"
             f"  It's flashed; run again to register it.")
    return token


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--server", default=SERVER, help=f"default {SERVER} (or SEVENTH_SERVER)")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("login", help="sign in as an admin (opens the browser)")
    f = sub.add_parser("flash", help="flash a pod and register it")
    f.add_argument("--rev", type=int, default=3, choices=[1, 2, 3], help="board revision (default 3)")
    f.add_argument("--beta", action="store_true", help="the beta release, not the promoted one")
    f.add_argument("--image", type=Path,
                   help="a factory image of your own instead of the release's (bootloader, "
                        "partitions, boot_app0 and app merged at 0x0)")
    f.add_argument("--port", help="the pod's serial port (default: the one Espressif port)")
    f.add_argument("--loop", action="store_true", help="flash pods one after another")
    f.add_argument("--no-register", action="store_true", help="flash only")
    args = ap.parse_args()
    args.server = args.server.rstrip("/")

    if args.cmd == "login":
        login(args.server)
        return

    if args.image:
        if not args.image.is_file():
            fail(f"No such image: {args.image}")
        image, version = args.image, None
    else:
        image, version = release_image(args.rev, args.beta)
        say(f"Firmware {version}{' (beta)' if args.beta else ''} for rev {args.rev}.")
    token = None if args.no_register else token_for(args.server)
    if not args.no_register and token is None:
        token = login(args.server)
    try:
        while True:
            port = wait_for_port(args.port)
            if not args.loop:
                one_pod(args, port, image, version, token)
                break
            try:
                token = one_pod(args, port, image, version, token)
            except SystemExit as e:
                say(str(e))  # this pod failed; the batch goes on
            wait_gone(port)
    except KeyboardInterrupt:
        say("\nStopped.")


if __name__ == "__main__":
    main()
