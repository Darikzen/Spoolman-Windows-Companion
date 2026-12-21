import base64
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXE = ROOT / "dist/Spoolman-Windows-Companion.exe"
ZIP = ROOT / "dist/Spoolman-Windows-Companion-Source.zip"
SOURCE = ROOT / "native/launcher.c"

class LauncherTests(unittest.TestCase):
    def test_pe_is_amd64_gui_and_embeds_exact_source_zip(self):
        data = EXE.read_bytes()
        self.assertEqual(data[:2], b"MZ")
        pe = struct.unpack_from("<I", data, 0x3c)[0]
        self.assertEqual(data[pe:pe+4], b"PE\0\0")
        machine, sections, _, _, _, opt_size, _ = struct.unpack_from("<HHIIIHH", data, pe+4)
        self.assertEqual(machine, 0x8664)
        optional = pe + 24
        self.assertEqual(struct.unpack_from("<H", data, optional)[0], 0x20b)
        self.assertEqual(struct.unpack_from("<H", data, optional+68)[0], 2)
        marker = b"::SPOOLMAN_PAYLOAD_BEGIN"
        at = data.rfind(marker)
        self.assertGreater(at, 0)
        encoded = bytes(c for c in data[at+len(marker):] if c in b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")
        self.assertEqual(base64.b64decode(encoded, validate=True), ZIP.read_bytes())

    def test_launcher_uses_safe_process_contract(self):
        source = SOURCE.read_text()
        self.assertIn("GetModuleFileNameW", source)
        self.assertIn("SetEnvironmentVariableW", source)
        self.assertIn("GetSystemDirectoryW", source)
        self.assertIn("CreateProcessW(powershell, cmd, NULL, NULL, FALSE, CREATE_NO_WINDOW", source)
        self.assertIn("WaitForSingleObject", source)
        self.assertIn("GetExitCodeProcess", source)
        self.assertIn("MessageBoxW", source)
        self.assertNotIn("requireAdministrator", source)
        self.assertNotIn("ShellExecute", source)

    def test_build_reproducibility(self):
        zig = __import__("os").environ.get("SPOOLMAN_TEST_ZIG")
        if not zig:
            self.skipTest("set SPOOLMAN_TEST_ZIG to the isolated Zig path")
        with tempfile.TemporaryDirectory() as d:
            out = Path(d) / "one.exe"
            cmd = [sys.executable, str(ROOT / "build_exe.py"), "--zig", zig, "--output", str(out)]
            subprocess.run(cmd, check=True)
            first = out.read_bytes()
            subprocess.run(cmd, check=True)
            self.assertEqual(first, out.read_bytes())

if __name__ == "__main__":
    unittest.main()
