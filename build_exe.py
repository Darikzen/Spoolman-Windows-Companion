#!/usr/bin/env python3
"""Build the reproducible native Windows GUI launcher using a pinned Zig compiler."""
from __future__ import annotations
import argparse, base64, hashlib, os, subprocess, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
MARKER = b"::SPOOLMAN_PAYLOAD_BEGIN"
DEFAULT_ZIP = ROOT / "dist/Spoolman-Windows-Companion-Source.zip"
DEFAULT_EXE = ROOT / "dist/Spoolman-Windows-Companion.exe"

def build(zig: Path, source_zip: Path, output: Path) -> bytes:
    payload = source_zip.read_bytes()
    bootstrap = (ROOT / "src/bootstrap.ps1").read_text(encoding="utf-8-sig").encode("utf-16le")
    script_b64 = base64.b64encode(bootstrap).decode("ascii")
    with tempfile.TemporaryDirectory(prefix="spoolman-exe-") as temp:
        tempdir = Path(temp)
        header = tempdir / "bootstrap_payload.h"
        header.write_text('#pragma once\nstatic const wchar_t bootstrap_payload_b64[] = L"' + script_b64 + '";\n', encoding="ascii")
        raw = tempdir / "launcher.exe"
        cmd = [str(zig), "cc", "-target", "x86_64-windows-gnu", "-municode", "-Os", "-s", "-Wl,--subsystem,windows", "-I", str(tempdir), str(ROOT / "native/launcher.c"), "-o", str(raw), "-luser32"]
        subprocess.run(cmd, check=True)
        exe = raw.read_bytes() + MARKER + base64.b64encode(payload)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(exe)
    return exe

def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--zig", required=True, type=Path)
    p.add_argument("--source-zip", type=Path, default=DEFAULT_ZIP)
    p.add_argument("--output", type=Path, default=DEFAULT_EXE)
    a = p.parse_args()
    data = build(a.zig.resolve(), a.source_zip.resolve(), a.output.resolve())
    print(f"PASS: {a.output} ({len(data)} bytes), SHA-256 {hashlib.sha256(data).hexdigest()}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
