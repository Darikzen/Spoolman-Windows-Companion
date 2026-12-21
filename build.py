#!/usr/bin/env python3
"""Reproducibly package the source ZIP and appended-payload double-click CMD."""
from __future__ import annotations
import argparse, base64, hashlib, io, re, sys, zipfile
from pathlib import Path

ROOT=Path(__file__).resolve().parent
DIST=ROOT/'dist'
FILES=['README.md','LICENSE','build.py','src/portable.py','src/service.py','src/wizard.ps1','tests/test_portable.py','tests/test_service_integration.py','tests/parse_powershell.ps1','tests/test_windows_contracts.py','tests/test_wizard_contracts.ps1','tests/test_gui_callbacks.ps1','tests/test_theme.ps1','tests/test_recovery_admission.ps1','src/theme.ps1','src/identity.ps1','src/operations.ps1','tests/test_identity.ps1','tests/test_operations.ps1','tests/test_lifecycle.ps1','tests/test_setup_state.ps1','tests/test_stream_integration.ps1','tests/test_ux.ps1','src/legacy.ps1','src/replacement.ps1','src/replacement-ui.ps1','tests/test_legacy.ps1','tests/test_replacement.ps1','tests/test_replacement_data.py','tests/test_replacement_ui.ps1','tests/test_replacement_write.ps1','src/elevation.ps1','tests/test_elevation.ps1','src/diagnostics.ps1','src/bootstrap.ps1','tests/test_console.ps1','tests/test_bootstrap_failure.ps1','src/ux.ps1','tests/test_ux_layout.ps1','tests/test_ui_containers.ps1','UX-REVIEW.md','src/releases.ps1','src/update.ps1','tests/test_releases.ps1','tests/test_update.ps1','tests/test_download.ps1','build_exe.py','native/launcher.c','tests/test_exe.py','.gitignore','docs/USER-GUIDE.md','docs/BUILDING.md','docs/TESTING.md','.github/ISSUE_TEMPLATE/bug_report.yml']
CMD_NAME='Spoolman-Windows-Companion.cmd'
ZIP_NAME='Spoolman-Windows-Companion-Source.zip'
MARKER='::SPOOLMAN_PAYLOAD_BEGIN'


def digest(data): return hashlib.sha256(data).hexdigest()


def entries():
    return {name:(ROOT/name).read_bytes() for name in FILES}


def source_zip():
    files=entries()
    hashes=''.join(f'{digest(data)}  {name}\n' for name,data in sorted(files.items()))
    files['SHA256SUMS.txt']=hashes.encode()
    buf=io.BytesIO()
    with zipfile.ZipFile(buf,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=9) as z:
        for name,data in sorted(files.items()):
            info=zipfile.ZipInfo(name,(2026,1,1,0,0,0)); info.compress_type=zipfile.ZIP_DEFLATED; info.external_attr=0o100644<<16
            z.writestr(info,data,compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    return buf.getvalue(),hashes


def launcher(payload):
    b64=base64.b64encode(payload).decode('ascii')
    chunks='\r\n'.join(b64[i:i+120] for i in range(0,len(b64),120))
    command=base64.b64encode((ROOT/'src/bootstrap.ps1').read_text(encoding='utf-8-sig').encode('utf-16le')).decode('ascii')
    bootstrap=('@echo off\r\nsetlocal\r\nset "SPOOLMAN_INSTALLER_SELF=%~f0"\r\npowershell.exe -WindowStyle Normal -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -EncodedCommand '+command+'\r\nexit /b %errorlevel%\r\n'+MARKER+'\r\n'+chunks+'\r\n')
    return bootstrap.encode('ascii')


def build():
    DIST.mkdir(exist_ok=True)
    payload,hashes=source_zip(); (ROOT/'SHA256SUMS.txt').write_text(hashes,encoding='utf-8',newline='\n')
    # Recreate archive after manifest file was generated; deterministic source bytes remain the same.
    payload,_=source_zip()
    (DIST/ZIP_NAME).write_bytes(payload)
    cmd=launcher(payload); (DIST/CMD_NAME).write_bytes(cmd)
    sums=''.join(f'{digest((DIST/n).read_bytes())}  {n}\n' for n in (CMD_NAME,ZIP_NAME))
    (DIST/'SHA256SUMS.txt').write_text(sums,encoding='ascii',newline='\n')
    return verify()


def verify():
    zip_path=DIST/ZIP_NAME; cmd_path=DIST/CMD_NAME
    if not zip_path.is_file() or not cmd_path.is_file(): raise ValueError('Build artifacts missing; run python3 build.py --build')
    payload=zip_path.read_bytes(); cmd=cmd_path.read_bytes()
    if b'\n' in cmd.replace(b'\r\n',b''): raise ValueError('CMD is not consistently CRLF')
    lines=cmd.split(b'\r\n')
    if max(map(len,lines))>=8191: raise ValueError('CMD line exceeds Windows command-line limit')
    text=cmd.decode('ascii'); pos=text.rfind(MARKER)
    if pos<0: raise ValueError('Appended payload marker missing')
    encoded=re.sub('[^A-Za-z0-9+/=]','',text[pos+len(MARKER):])
    if base64.b64decode(encoded,validate=True)!=payload: raise ValueError('CMD embedded payload differs from source ZIP')
    with zipfile.ZipFile(io.BytesIO(payload)) as z:
        names=z.namelist(); expected=sorted(FILES+['SHA256SUMS.txt'])
        if names!=expected: raise ValueError(f'Unexpected ZIP file list: {names!r}')
        manifest=z.read('SHA256SUMS.txt').decode()
        for line in manifest.splitlines():
            sha,name=line.split('  ',1)
            if digest(z.read(name))!=sha: raise ValueError(f'Source hash mismatch: {name}')
    for line in (DIST/'SHA256SUMS.txt').read_text().splitlines():
        sha,name=line.split('  ',1)
        if digest((DIST/name).read_bytes())!=sha: raise ValueError(f'Distributable hash mismatch: {name}')
    print(f'PASS: exact source payload embedded in {CMD_NAME}; CRLF; max line {max(map(len,lines))} bytes (<8191); {len(names)} ZIP entries; source and artifact SHA-256 verified')
    print(f'{CMD_NAME} {digest(cmd)} ({len(cmd)} bytes)')
    print(f'{ZIP_NAME} {digest(payload)} ({len(payload)} bytes)')
    return 0

if __name__=='__main__':
    parser=argparse.ArgumentParser(); group=parser.add_mutually_exclusive_group(required=True); group.add_argument('--build',action='store_true'); group.add_argument('--verify',action='store_true')
    args=parser.parse_args()
    try: build() if args.build else verify()
    except Exception as exc: print(f'FAIL: {exc}',file=sys.stderr); raise SystemExit(1)
