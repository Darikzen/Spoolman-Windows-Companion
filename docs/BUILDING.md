# Building and testing

[Back to the README](../README.md)

## Source layout

- `native/launcher.c`: small Windows GUI-subsystem launcher. Starts the system Windows PowerShell with `CREATE_NO_WINDOW` and passes its own path to the bootstrap.
- `src/bootstrap.ps1`: extracts the embedded companion source and starts the controller; records startup errors.
- `src/wizard.ps1` and other `src/*.ps1`: Windows controller, runtime management and transaction helpers.
- `src/service.py`: runtime supervision. `src/portable.py`: inventory integrity, fingerprint and backup helpers.
- `tests/`: packaging, provider-level and real-filesystem/SQLite regressions, plus an opt-in real Spoolman integration test.

## Build

Use Python 3 and the official Zig 0.15.2 compiler distribution for the Windows x64 executable. Users do not need a compiler. Obtain Zig from its official distribution and verify its published checksum before use.

```sh
python3 build.py --build
python3 build.py --verify
python3 build_exe.py --zig /path/to/zig
SPOOLMAN_TEST_ZIG=/path/to/zig python3 tests/test_exe.py
```

The first command creates the source ZIP and CMD with that exact embedded ZIP. The EXE builder embeds the same ZIP and the PowerShell bootstrap in a compiled AMD64 GUI-subsystem PE. It is not a renamed script and does not bundle Spoolman, Python or a database. Source archive contents are explicitly allowlisted in `build.py`.

Build output lives under `dist/`. Published `SHA256SUMS.txt` covers the EXE, CMD and source ZIP. **`build.py` generates the CMD/ZIP checksum file before the EXE exists; release preparation must add the final EXE hash afterward.** Do not mistake a local two-file checksum manifest for the three-file published manifest.

The repository's main branch may contain newer documentation than the immutable v0.5.0 source archive. Check out tag `v0.5.0` to reproduce that release's packaged source. Documentation edits do not silently replace published binaries.

## Automated tests

Build the distributables before running all Python tests, because executable tests inspect real build outputs.

```sh
SPOOLMAN_TEST_ZIG=/path/to/zig python3 -m unittest discover -s tests -v
```

On the Linux authoring host, run each PowerShell test with PowerShell 7:

```sh
pwsh -NoLogo -NoProfile -File tests/parse_powershell.ps1
pwsh -NoLogo -NoProfile -File tests/test_update.ps1
```

Run the remaining `tests/*.ps1` the same way. Some tests use narrow substitutes for Windows-only providers and controls. They do not prove actual Windows 5.1, WinForms, scheduled-task or firewall behavior; see [testing status](TESTING.md).

For the opt-in real Spoolman integration, provide an isolated Python environment containing the selected release's requirements and an extracted official Spoolman app:

```sh
SPOOLMAN_TEST_PYTHON=/path/to/isolated/python SPOOLMAN_TEST_APP=/path/to/spoolman python3 tests/test_service_integration.py
```

Default unittest discovery skips that backend test when its environment variables are absent. Do not set these paths to a valuable live installation.

## Releases and dependencies

New installs resolve official stable release metadata and the upstream asset digest. Spoolman's Python requirement is read from the verified release archive; updates retain the existing private base Python and refuse incompatible requirements. Arbitrary future Spoolman compatibility is not guaranteed.

The uv bootstrap is pinned in the implementation. Python and dependency downloads retain their upstream notices; Spoolman's own license is retained with the installed application. The Companion's MIT license covers the wrapper, not authorship of these upstream projects.

## Contributions

Keep changes focused. Explain the affected user action, add a regression where feasible, and identify which tests were run on which platform. A claim of Windows support should distinguish actual Windows execution from Linux provider tests. Do not include databases, backups, logs containing personal information, credentials or private runtime files in commits.
