#!/usr/bin/env python3
"""Serve the Prompt & Load website and local Windows .exe directly over LAN.

Zero internet needed — friends on the same Wi-Fi/Ethernet download at full LAN speed.

Usage:
    python3 web/scripts/serve_lan.py
    python3 web/scripts/serve_lan.py --port 8080 --build
"""

from __future__ import annotations

import argparse
import http.server
import os
import socket
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote

SCRIPT_DIR = Path(__file__).resolve().parent
WEB_DIR = SCRIPT_DIR.parent
ROOT_DIR = WEB_DIR.parent
BUILD_DIR = ROOT_DIR / "build"


def detect_lan_ip() -> str:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("10.255.255.255", 1))
        return sock.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        sock.close()


class LanHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(WEB_DIR), **kwargs)

    def translate_path(self, path: str) -> str:
        clean = unquote(path.split("?", 1)[0].split("#", 1)[0])
        if clean.startswith("/downloads/"):
            rel = clean[len("/downloads/"):].lstrip("/")
            candidate = (BUILD_DIR / rel).resolve()
            try:
                candidate.relative_to(BUILD_DIR.resolve())
            except ValueError:
                return str(BUILD_DIR / "__forbidden__")
            return str(candidate)
        return super().translate_path(path)

    def end_headers(self) -> None:
        if self.path.startswith("/downloads/"):
            self.send_header("Cache-Control", "no-store")
        super().end_headers()


def main() -> None:
    parser = argparse.ArgumentParser(description="Serve Prompt & Load site & .exe over LAN")
    parser.add_argument("--port", type=int, default=8080, help="Port to listen on (default: 8080)")
    parser.add_argument("--build", action="store_true", help="Export Windows .exe before starting")
    args = parser.parse_args()

    if args.build:
        subprocess.run([str(SCRIPT_DIR / "build_windows.sh")], check=True)

    exe_path = BUILD_DIR / "prompt_and_load.exe"
    lan_ip = detect_lan_ip()

    print()
    print("  ======================================================")
    print("   PROMPT & LOAD — LAN DOWNLOAD SERVER")
    print("  ======================================================")
    print(f"   LAN URL:     http://{lan_ip}:{args.port}/")
    print(f"   Local URL:   http://127.0.0.1:{args.port}/")
    if exe_path.exists():
        size_mb = exe_path.stat().st_size / (1024 * 1024)
        print(f"   Binary:      build/prompt_and_load.exe ({size_mb:.1f} MB)")
    else:
        print("   Binary:      NOT BUILT YET (run ./web/scripts/build_windows.sh)")
    print("   Press Ctrl+C to stop.")
    print("  ======================================================")
    print()

    server = http.server.ThreadingHTTPServer(("0.0.0.0", args.port), LanHandler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopped LAN server.")


if __name__ == "__main__":
    main()
