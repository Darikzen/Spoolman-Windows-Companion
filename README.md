# Spoolman Native Companion for Windows (unofficial)

**Preview v0.5.0 — unsigned; Windows EXE launch and update acceptance are pending.** An independent setup/control helper for unmodified upstream Spoolman, not a Spoolman fork. Windows 10/11 x64, Windows PowerShell 5.1. No Docker, WSL or preinstalled Python required. Startup is at the current user's sign-in, not before login. No global PATH, Python registry/launcher, package, execution-policy, Docker or WSL changes.


## Release selection

Home's **Spoolman version** selector defaults to **Latest stable**. **0.27.1** is marked **last tested with this Companion**, not guaranteed on every machine. **Check for updates** also loads other published stable releases; choose a specific version before Install / repair or Update Spoolman. The last-tested fallback remains visible even if list loading fails; downloads still need official metadata and checksum verification. Existing healthy installs are not changed by Install / repair just because the selector changes: use the explicit updater. Downgrading an existing newer database is refused. Failed/interrupted updates restore the matching pre-update runtime/configuration and verified inventory backup instead of guessing that older code accepts a newer schema.

## Spoolman versions and updates

- **New installation:** by default, resolve the latest stable release (or the explicitly selected stable tag) from the official `Donkie/Spoolman` GitHub API. Prereleases/drafts are not selected. Resolve once, then use that exact release tag, asset URL and GitHub-provided SHA-256 digest throughout installation. Missing/ambiguous assets, digest, supported metadata or changed licensing fail closed; there is no silent fallback to an old embedded Spoolman release.
- **Private Python:** derive the Python version request from the verified release archive's `project.requires-python` metadata rather than a fixed interpreter patch. The bootstrap tool itself remains pinned and checksum-verified; its available Python distributions are finite and may require a future companion update.
- **Existing installation:** opening the companion does not upgrade it. Home > **Check for updates** shows installed/latest versions; **Update Spoolman** asks for explicit approval with the printer idle and no inventory editing. This updates Spoolman, not the companion executable/scripts.
- **Safe switch:** stage verified upstream files and a separate virtual environment before stopping the owned runtime. Verify an inventory backup, retain old application/environment/configuration, then switch stable private paths and validate API version, data ownership and spool IDs/weights. Preserve port, bind/CORS, data path and sign-in startup choice. Retain recovery evidence; an interrupted update must be recovered explicitly through **Update Spoolman** before other changes.
- **Compatibility boundary:** automatic discovery is not a guarantee of compatibility with every future upstream release. Updates retain the current private base interpreter/firewall ownership; an incompatible Python requirement, archive layout or dependency set is refused before live replacement. A failed runtime switch attempts rollback; a rollback that cannot safely stop a writer halts rather than restoring a database under it. A future companion update may be needed for breaking upstream changes.
- No background updater, scheduled polling, surprise service restart or silent database migration is added. Close inventory-editing clients and keep the printer idle during an approved update. Backup ZIPs contain private inventory data.

## Distribution format

The current artifact is the inspectable self-contained **Spoolman-Native-Companion.cmd**, plus a reproducible source ZIP and checksums. GitHub Releases can distribute script assets. This is a per-user installer AND control app, not an MSI product. A proper windowed EXE launcher is a separate packaging option, not a file-extension rename; it does not by itself provide code signing or remove Windows reputation warnings. Runtime directory `SpoolmanNative`, task name and saved inventory paths deliberately stay unchanged when the public-facing companion name changes.

## Choose the right task

- **Home:** install once, then Open web UI to manage spools. Check for updates and Update Spoolman are explicit user actions. Start/Stop control the service now; Enable/Disable startup controls sign-in behavior. Closing this window does not stop Spoolman. Home reads the current endpoint and service/startup state; it does not silently repair anything.
- **Backups:** choose an inventory source for export, then save a new ZIP filename. Restore always targets THIS installed companion, not whichever export source is selected. Install first before restoring. Current inventory is preserved as a rollback ZIP before overwrite.
- **Migration & recovery:** replace the recognised earlier native installation or resume a saved transaction. Do not repeat a completed switch. For an initial side-by-side installation, use a free port in Advanced (17913 suggested) before replacement takes over the original port. Arbitrary Docker/WSL migration is not supported.
- **Advanced & help:** connection options (LAN/Fluidd URL/interface/port/browser-origin), diagnostics, Copy report, Open logs and the independent Open live log viewer. Existing saved settings remain locked during recovery. Review diagnostics for personal paths/identifiers before sharing.

Appearance (System/Dark/Light) is always at the top right. Navigation sits directly below the compact header on a borderless content surface. Status and safe-phase cancellation remain below all pages; **Show details** expands the optional operation log. Fresh/installed/recovery states show different next steps; controls that need an installation are unavailable until one exists. Detailed findings and the Windows/public-release acceptance checklist are in `UX-REVIEW.md`. This is a preview; source review and portable tests are not Windows EXE or update acceptance.

## Run / recover

Download `Spoolman-Native-Companion.exe` from [Releases](https://github.com/agentmanthebot/spoolman-native-companion/releases), close the previous companion window, then double-click the EXE. The `.cmd` is an inspectable fallback. This is a per-user companion, not an MSI; the small EXE launches the same packaged PowerShell UI using Windows system libraries, without a console window. It does not install a second Spoolman instance or change your saved endpoint merely by being opened.

**Unsigned preview:** there is no Authenticode signature or established publisher reputation; Windows or SmartScreen may show a warning. A matching SHA-256 verifies downloaded bytes, not publisher identity. Review the source and verify the checksum rather than disabling Windows security globally.
 The control wizard automatically requests Windows administrator approval if needed, using the documented PowerShell Start-Process RunAs mechanism. Accept UAC using the same account that owns the installation: switching account is detected before the elevated child loads the wizard and is refused. Already-elevated launches do not prompt again. Cancelling leaves the runtime/inventory/settings unchanged (source payload extraction may already have occurred). Only the installer/control UI is elevated; the existing Limited sign-in task and Spoolman service privilege are unchanged. The EXE creates the PowerShell child without a console, not with a hidden GUI-window state. The fallback CMD may briefly show a console. Operation output remains in the GUI and setup.log. Advanced/troubleshooting offers an independent read-only live-log viewer; closing that viewer does not stop Spoolman or the control window. Startup checkpoints are recorded even on successful launches, and failures show an error dialog and are recorded in SpoolmanNativeInstaller/launch.log. The small launcher extracts only the companion source; upstream software and private Python are fetched on first install.

- **New installation:** defaults to localhost port `7913`. Setup asks whether private-LAN/printer access is wanted. The Fluidd browser URL is optional for browser-origin permission, not for connecting a printer; native API clients do not need a browser origin. A local private IPv4 is detected. Port, interface and exact CORS-origin overrides are under **Advanced**.
- **Existing installation:** loads its saved port/network settings, read-only during recovery. **Install / repair** validates the current SID, private config paths and exact scheduled-task action. A healthy owned instance is not restarted or overwritten. A stopped owned instance has only its companion helpers refreshed and is started with its existing inventory, task and bindings. A missing owned startup registration can be recreated. Unknown tasks/config/files are not overwritten. Successful install/repair has an explicit **Setup complete** popup with the running endpoint and sign-in state, plus a changed completion banner; you do not need to interpret the console.
- **Interrupted new setup:** an owner receipt permits the next run to archive incomplete app/venv/staging inputs, retaining inventory, logs and private Python. Unknown files without a receipt, or still-running private bootstrap processes, are left alone for diagnosis.
- **Progress:** current stages, native stdout/stderr, native PID/elapsed heartbeats and download activity are visible in the window and console and persisted to `%LOCALAPPDATA%\SpoolmanNative\logs\setup.log`.
- **Cancel/close:** native phases finish before cancellation is applied at a safe boundary. Other action buttons are guarded while busy; a window-close request waits for the operation to finish safely. Forcibly closing the console or terminating the process bypasses these guards. Native timeout cleanup targets its directly spawned process, not an arbitrary process tree.
- **Diagnose / Copy report:** saved port/bind/data, task validation/state, configured/canonical interpreter paths, listener PID/executable/command line and recent setup/service logs. Reports contain local paths and account identifiers; review before sharing publicly. There is no environment-variable dump.

The runtime/inventory root is `%LOCALAPPDATA%\SpoolmanNative`. An earlier installation at `%LOCALAPPDATA%\SpoolmanNativeTrial` and its `Spoolman Native` task remain separate unless you explicitly use **Replace existing...**. Do not delete either task or any data folders as a recovery shortcut.

For an isolated test alongside another installation, explicitly select a free port, for example **17913 / LAN off**, in Advanced before installing. This does not move your production inventory or replace its `7913` endpoint.

## Replace the earlier native installation

Use **Replace existing...**, not another reinstall or manual config edit. The companion must already be installed with its separate inventory and unused port. Close older installer windows. For LAN replacement, right-click the companion and **Run as administrator using the same Windows account**; preflight refuses insufficient rights before stopping services.

1. **Detect / review** identifies only the supported `SpoolmanNativeTrial` native layout, original `Spoolman Native` task, exact runner/interpreter ownership, SQLite inventory and existing endpoint/firewall intent. Unknown Docker/WSL/custom layouts are refused. Detection does not stop or change services.
2. Compare spool counts/remaining weights and select **Earlier installation inventory** or **Keep this installation inventory** explicitly. There is no automatic merge. Choose the companion copy only if it includes the inventory/edits you want to keep. Confirm the printer is idle. Both inventories are backed up regardless of your selection; a changed inventory/config since review causes refusal instead of silent overwrite.
3. **Back up and switch** gracefully stops the owned workers, disables old startup, verifies the old addresses/port are free and writes integrity-checked backup ZIPs for both inventories. It preserves the selected inventory's IDs and weights, the old port and bind addresses, the old Fluidd/browser permission, and the original firewall address/profile scope using the new private Python executable. It enables the new sign-in startup and verifies the new API owns the selected inventory. Do not force-close the console; cancellation is deferred to safe transaction boundaries.
4. A completion popup says **Existing address preserved**. Test Orca/Fluidd/printer connectivity using their unchanged URLs, then restart Windows and sign in. Reopen **Replace existing...**, confirm integrations work and use **Validate after reboot**. Validation requires an actual later Windows boot and the correct owned endpoint/inventory; it is not inferred from a click alone.
5. **Clean up old runtime** is separate and requires post-reboot validation plus explicit confirmation. It removes the identified old task, old firewall rule and known old runtime files only. It retains the old inventory directory, logs/config evidence, and both migration backup ZIPs. It does not uninstall shared Python, Docker or WSL. Automatic old-runtime rollback is retired when cleanup begins; retained ZIPs remain available for inventory recovery.

A durable transaction receipt and original settings/task XML live under `%LOCALAPPDATA%\SpoolmanNative\replacement`, with per-transaction recovery files. **Roll back** restores original inventories, companion settings/startup state and the prior native runtime state before cleanup. After a successful cutover, if newer usage or edits are detected, automatic rollback is refused and fresh backups are taken rather than replacing them with stale data. Interrupted replacement blocks ordinary modifying controls until recovery; Diagnose/Copy report/Open logs remain available. Never delete the receipt, task or database as a recovery shortcut.

This mode preserves the old firewall's *existing* scope; it does not silently expand a printer-only rule to all LAN clients. Fresh LAN setup uses the separate Private/LocalSubnet policy below. The Fluidd URL configures browser permission, not printer discovery, and migration inherits it without asking you to type it again.

## Optional private LAN

LAN is opt-in. Spoolman has no authentication: **any allowed LAN device can read/modify inventory**. The wizard asks for confirmation before fresh LAN setup. It requires the same intended Windows account running elevated and a selected local RFC1918 IPv4. Browser-origin permission can be added using one exact HTTP(S) origin derived from the Fluidd browser URL; no wildcard origin, credential-bearing URL or wildcard listener is accepted.

The explicitly requested inbound rule is limited to the **Private** network profile, **LocalSubnet**, selected local address, TCP port and canonical private Python executable. It is read back before startup. This deliberately includes phone/other-PC browser clients on the private subnet, rather than incorrectly allowing only the printer IP. Do not expose it to the Internet. Owner Windows firewall/network acceptance is still required. Existing localhost configurations are not silently widened during repair; recovery preserves their saved network configuration, and changing those settings is outside this revision's recovery flow.

## Appearance

**System / Dark / Light**, default System. Windows app-theme preference is read at launch and reactivation, not with a polling timer. The manual choice is remembered in `%LOCALAPPDATA%\SpoolmanNativeInstaller\appearance.txt`, separate from runtime settings. Windows high contrast wins; native dialogs remain OS-managed; native frame coloring is best-effort. This themes only the companion window, not Spoolman's web UI. Actual Windows rendering requires owner acceptance.

## Inventory portability

Use **Export backup ZIP** before changing PC or reinstalling Windows. The **Backup source** list detects this installation's configured database and the earlier native installation's `native-config.json` data directory, labelling both by installation/port/path. When both exist, choose deliberately: export is disabled until a source is selected, rather than silently backing up the isolated empty test inventory. With one installed database it is preselected. Clicking Export then opens **Save inventory backup** to choose the ZIP filename/destination. Only **Choose another database...** opens an existing-source-file picker. Export leaves the original inventory unchanged; 'read-only' described source handling, not ZIP permissions. Export can reuse this installer's private Python or the earlier `SpoolmanNativeTrial` runtime. If neither exists, install an isolated instance on an unused port first.

On the new PC install normally, then **Restore ZIP**. Restore checks the two-file archive layout, Spoolman version, checksum, SQLite integrity and table counts. It requires confirmation and saves a verified rollback ZIP before replacing existing inventory. It stops this installation's worker before replacement/rollback and never treats an unrelated responding API as owned. **Enable startup / Disable startup** is a reversible, read-back sign-in-trigger setting. It does not stop the running service, delete inventory or remove a firewall rule. If the previous version's Remove startup already deleted the owned registration, Enable startup recreates it safely. Use Start/Stop independently to control the service now. The legacy registration-removal routine is no longer exposed as a startup toggle.

The archive contains only `spoolman.db` and `manifest.json`, not machine-specific network/runtime settings. Inventory can be private; protect the ZIP.

## Source / local verification

```sh
python3 -m unittest discover -s tests -v
python3 build.py --build
python3 build.py --verify
```

Run each `tests/*.ps1` with PowerShell 7 on the Linux authoring host. Checks include actual production task validation under a substituted scheduler/account provider; stopped/healthy/missing/foreign-task recovery; inventory byte preservation; real filesystem alias resolution and exact process command checks; address-scoped listener/start/stop contracts; interrupted-setup/config-path/cancel boundaries; real native processes with argument/stream/timeout/error tests; integrated real native output into logs/UI-pump seams in bootstrap-like child scope; actual .NET button delegates with control shims; appearance; every runtime PowerShell module and embedded CMD bootstrap parsing. Shims are not Windows Forms/Task Scheduler/firewall acceptance.

For the opt-in **real Spoolman** integration, set `SPOOLMAN_TEST_PYTHON` to an isolated Python 3.14.7 with the release's requirements installed, and `SPOOLMAN_TEST_APP` to the official extracted Spoolman 0.27.1 app, then run `python3 tests/test_service_integration.py`. This exercises frontend/API, real inventory writes/persistence, production inventory fingerprint/backup/restore round-trip, cooperative stop and worker exit after supervisor termination. Default discovery skips this test unless those environment variables are set.

Artifacts are `dist/Spoolman-Native-Companion.cmd`, `dist/Spoolman-Native-Companion-Source.zip` and `dist/SHA256SUMS.txt`. The source ZIP contains its manifest and every required runtime module; extraction/rebuild is deterministic. The CMD embeds that exact ZIP, not the application, Python or a database.

## Pins / licensing

- Official Spoolman 0.27.1 release ZIP SHA-256: `77ba10fa505a42cef606eabec1a7c9a5b93c51dc40067456a29a7d9480ef27d6`.
- uv 0.12.5 Windows x64 ZIP SHA-256: `4c4d49d8738847d9b71ba319e49a5688c93eac0fe6204b1df24e98528dddf39a`.
- Private CPython **3.14.7**, downloaded through uv's managed Python catalog/checks, with no registry/bin registration. Dependencies are the unchanged release requirements, wheels only. No background upgrades.

Spoolman remains copyright Daniel Hultgren, 2023, MIT licensed; its license is retained with the installed app. Downloaded uv/CPython retain their upstream notices. This companion has its own MIT `LICENSE`.

## Windows JSON replacement failure handling

A reported Windows replacement attempt failed with “Unable to remove the file to be replaced”; the owner receipt recorded RolledBack and service logs showed the companion healthy again at its original 17913 endpoint. This does not identify the interfering process or prove every rollback property independently. JSON writes now retry only native error 1175 up to five total attempts with 250 ms waits, while keeping the same atomic replacement and original-file permissions. Persistent failures include the destination path and native code. No delete-first, ACL relaxation or broad process termination is used. Linux tests inject the native failure into the actual writer, exercise real file publication, and verify bounded failure retains the prior JSON. This is a targeted resilience/diagnostics update, not proof the unknown Windows cause is eliminated.

## Acceptance limits

Local automated checks do not prove Windows PowerShell 5.1 execution, actual WinForms rendering/events, Windows final-path API behavior, UAC/SID, real Task Scheduler registration/sign-in, native socket/firewall behavior, fresh Windows Python provisioning, reboot, or old-PC export/new-PC restore. The owner accepted the original native production installation after reboot and later accepted companion recovery and inventory reimport. Those checks do **not** establish acceptance of the new replacement flow. Replacement, rollback and cleanup still require real Windows acceptance. This candidate intentionally changes the old production endpoint only after explicit review, inventory choice and idle confirmation.

## Build the launchers from source

Use Python 3 and Zig 0.15.2 (official compiler distribution). No compiler is needed on users' Windows machines.

```sh
python3 build.py --build
python3 build_exe.py --zig /path/to/zig
SPOOLMAN_TEST_ZIG=/path/to/zig python3 tests/test_exe.py
```

The EXE is an AMD64 PE GUI-subsystem launcher. It embeds the same source ZIP as the CMD and starts the system Windows PowerShell with `CREATE_NO_WINDOW`; it does not bundle an unrelated script-to-EXE runtime. Its source is `native/launcher.c`. Build and artifact tests do not establish Windows launch, UAC, SmartScreen, Task Scheduler or fresh-install acceptance. The 0.4 UI and the original native runtime were exercised on Windows; the new EXE and 0.5 update flow still need device acceptance.
