# User guide

[Back to the README](../README.md)

## Everyday controls

**Home** shows the observed runtime and startup state. Start and Stop control Spoolman now; Enable/Disable startup controls whether it starts at your Windows sign-in. Disabling startup does not stop a running server, delete inventory or remove a firewall rule.

**Install / repair** checks whether the saved installation and scheduled task belong to the current account. A healthy installation is left running. A stopped owned installation can be started using its existing inventory and saved bindings. Unknown tasks or conflicting files are refused instead of overwritten.

The companion's System/Dark/Light selector changes the desktop window, not Spoolman's web interface. **Show details** expands the operation log. Logs remain available after closing the companion. Closing the optional live-log viewer does not stop the server.

## Local and private-LAN access

Local access uses `http://127.0.0.1:7913` by default. To run alongside another server, choose an unused port under Advanced before installation; `17913` is an example, not a special required port.

Private-LAN access is optional. Fresh LAN setup asks for confirmation, uses a selected private IPv4 address, and scopes its inbound firewall rule to the Private network profile, LocalSubnet, selected address, TCP port and private Python executable. Verify access from the devices you intend to use. Do not forward the port from your router.

Spoolman does not provide authentication in this setup. Any device allowed through the network boundary can read or change inventory. CORS is not authentication.

The Fluidd/browser URL configures an exact allowed browser origin. It does not discover a printer or configure Moonraker. Configure the printer integration separately using Spoolman's documentation. A native API client may not need a browser origin at all.

Repair preserves saved network settings rather than silently widening an existing localhost setup. The current recovery flow is not a general network-settings editor.

## Back up and move inventory

1. Open Backups. Check the source installation, port and database path. If multiple installations are detected, choose deliberately.
2. Choose **Export backup ZIP** and select a new filename in the Save dialog. Export leaves the source inventory unchanged.
3. Keep the ZIP somewhere independent of the installed runtime. It can contain private inventory data.
4. On another PC, install the companion normally, then choose **Restore ZIP**. Confirm that replacing the destination inventory is intended.

A backup contains `spoolman.db` and `manifest.json`, not the original PC's network/runtime settings. Restore checks the archive layout, Spoolman version, checksum, SQLite integrity and table counts. It creates a rollback backup and stops the owned writer before replacing data.

**Choose another database...** is an explicit alternate-source option, not the normal export destination picker. Export needs an available private Python runtime. The companion must not share a live database with an unrelated server.

## Updates and recovery

Use **Check for updates** to load stable upstream releases. Latest stable is the default selection; a specific stable tag can be selected. The last-tested label is maintained with the Companion, not advanced automatically whenever upstream publishes a release.

**Update Spoolman** stays disabled until a successful check finds a newer selected release, then becomes **Update to X.Y.Z**. A failed check or a changed version selection clears that eligibility; check again. The installed version and exact release asset are revalidated before confirmation. Confirm that the printer is idle and that no one is editing inventory. The updater verifies upstream release metadata and the ZIP digest, stages the application and a separate environment, then stops the owned server. It takes the final verified database backup only after the writers stop.

It retains the prior app, environment and config, records switch intent, and verifies API identity and inventory before committing. Saved endpoint and startup intent are preserved. Incompatible runtime requirements or unsupported release layouts must stop rather than force an upgrade.

If a switch fails or is interrupted, recovery uses that transaction's matching runtime and database backup. Use **Recover interrupted update**, enabled only when a pending transaction exists; it does not require an online update check. Do not delete receipts, rename runtime directories by hand, or start a second server against the database. Recovery refuses database replacement while an active writer remains. If recovery cannot safely complete, retain the files and report the exact error.

Selecting an older tag is **not** permission to downgrade an existing newer database. A committed update is not a one-click rollback after normal use: that could erase inventory edits. An empty interrupted fresh installation can retry another supported version, but existing data requires a compatible recovery path.

The update controls change Spoolman, not the Companion executable. Obtain new Companion versions from this repository's releases. The new update flow still needs end-to-end Windows validation; see [testing status](TESTING.md).

## Existing installations and migration

The guided **Replace existing...** flow supports a specific earlier native layout: `%LOCALAPPDATA%\SpoolmanNativeTrial` with its `Spoolman Native` task. It is not a Docker/WSL importer, a general Windows-service importer, or a database merge tool.

For that supported layout, the companion must first have its own installation on an unused port. Detection is read-only. Review both inventories and explicitly select which to keep. With the printer idle, the transaction backs up both inventories, stops the identified writers and preserves the earlier endpoint and network scope while activating the selected inventory.

Verify the web UI and printer integration, then restart Windows and sign in before cleanup. Cleanup is a separate explicit action. **Once old-runtime cleanup begins, do not attempt old-runtime rollback.** Retained databases and backups are not a guarantee that a removed runtime can be automatically restarted.

An already-migrated installation should not repeat this flow. Never start the old and new servers against one database. Unsupported layouts should remain untouched until you have a separate, verified migration plan.

## Troubleshooting

- **Nothing opens:** inspect `%LOCALAPPDATA%\SpoolmanNativeInstaller\launch.log`. The launcher/bootstrap attempts to show startup errors in a dialog. The CMD release is available as an alternate entry point.
- **Unknown publisher or SmartScreen warning:** the preview is unsigned. Use this repository's release, inspect the source and verify the checksum if desired. A checksum is not a publisher signature. Do not disable Windows security globally.
- **Account mismatch at UAC:** launch under the installation owner's account. Elevating into another account is intentionally refused for per-user state.
- **Port or task conflict:** do not delete the task or terminate unrelated Python processes. Use Diagnose/Copy report to identify what owns the saved endpoint.
- **Only another device cannot connect:** check the saved bind address, Windows Private network profile/firewall and printer-side integration settings. A Fluidd browser-origin permission alone does not establish connectivity.
- **Interrupted update or replacement:** preserve the transaction receipts and backups. Use the matching recovery controls, not another migration or a manual database overwrite.

Runtime logs are under `%LOCALAPPDATA%\SpoolmanNative\logs`. **Copy report** can include account identifiers, local paths and network addresses. Review and redact it before posting publicly. Never attach a database or backup unless you deliberately want to share that inventory.
