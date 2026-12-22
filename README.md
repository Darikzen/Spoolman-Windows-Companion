# Spoolman Windows Companion

**Install and manage Spoolman on Windows, without Docker or WSL.**

[![Release](https://img.shields.io/github/v/release/Darikzen/Spoolman-Windows-Companion?label=release)](https://github.com/Darikzen/Spoolman-Windows-Companion/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

[Download for Windows](https://github.com/Darikzen/Spoolman-Windows-Companion/releases/tag/v0.5.2) · [Getting started](#getting-started) · [User guide](docs/USER-GUIDE.md) · [Report a problem](https://github.com/Darikzen/Spoolman-Windows-Companion/issues)

![GUI Screenshot](GUI-Screenshot.png)

[Spoolman](https://github.com/Donkie/Spoolman) tracks your 3D-printer filament inventory and usage. This companion takes care of running it on a Windows PC: install it, open its web interface, manage startup, and back up your inventory from one desktop window.

An independent community project, not an official Spoolman release or a replacement for Spoolman's web interface. It runs **unmodified upstream Spoolman** with a private Python runtime. You do not need to install Python yourself.

## Why this exists

Spoolman is a small service. Running Docker Desktop and WSL just for it can add unnecessary memory overhead. This companion runs it directly on Windows, without that extra stack.

Already using Docker for other services? You may not need this.

## What you can do

- **Install Spoolman natively.** No Docker Desktop, WSL or Linux VM required for this installation.
- **Manage it from a desktop window.** Start, stop, open the web UI, inspect logs and enable or disable startup at Windows sign-in.
- **Keep control of updates.** Use the latest stable Spoolman release by default, select a specific stable version, or see the last-tested version. Updates run only when you request them.
- **Back up and move inventory.** Export a ZIP and restore it on another installation, with integrity checks and a backup before replacement.
- **Connect other devices when needed.** Localhost by default, with optional private-LAN access for your printing setup.
- **Use your preferred appearance.** System, dark and light themes for the companion window.

Spoolman still provides the filament database, web interface and printer integrations. This project manages the Windows runtime around it.

## Download

**[Download Spoolman Windows Companion for Windows x64](https://github.com/Darikzen/Spoolman-Windows-Companion/releases/download/v0.5.2/Spoolman-Windows-Companion.exe)**

Requires **Windows 10 or 11, x64**, Windows PowerShell 5.1 and an internet connection for initial installation and updates. Administrator approval is requested by the controller; use the same Windows account that will own the installation. Startup runs at that user's sign-in, not before login.

Other release files: [CMD launcher](https://github.com/Darikzen/Spoolman-Windows-Companion/releases/download/v0.5.2/Spoolman-Windows-Companion.cmd) · [Source ZIP](https://github.com/Darikzen/Spoolman-Windows-Companion/releases/download/v0.5.2/Spoolman-Windows-Companion-Source.zip) · [Checksums](https://github.com/Darikzen/Spoolman-Windows-Companion/releases/download/v0.5.2/SHA256SUMS.txt)

> [!NOTE]
> **First public release, currently unsigned.** Windows may show an unknown-publisher or SmartScreen warning. The EXE launch has been confirmed on one Windows installation; fresh-PC provisioning and the update flow still need broader Windows validation. See [testing status](docs/TESTING.md) before relying on them for an important inventory. Keep an independent backup.

## Getting started

1. Download the EXE from this repository's release page and open it. Approve the Windows prompt using the same account.
2. For a **new installation**, select **Install / repair**. Leave access local unless another device needs to connect. The companion downloads Spoolman and its private runtime and shows progress.
3. When setup completes, choose **Open web UI** to manage your filament in Spoolman. The default local address is `http://127.0.0.1:7913`.
4. Use **Backups** to export your inventory. Use the startup control if you want Spoolman to run when you sign in.

**Already installed with this companion?** Close the older companion window and open the new one. It reads your existing settings; opening it does not upgrade Spoolman or move your inventory. Use **Check for updates** first; **Update to X.Y.Z** becomes available only when a newer selected release is found. Do not repeat migration for an already-migrated installation.

**Already using Docker, WSL or another manual installation?** This is not a general-purpose migration tool. Do not point two running servers at the same database. Read the [migration limits](docs/USER-GUIDE.md#existing-installations-and-migration) first.

## Versions and updates

**Latest stable** is the default for new installs. You can also choose another official stable release. **Spoolman 0.27.1** is marked last tested; that is compatibility evidence, not a guarantee for every Windows PC.

Changing the selector does not upgrade a healthy installation. The explicit updater stages a separate runtime and takes a verified inventory backup after stopping the owned server. It retains recovery files if switching fails. Blind database downgrades are refused. Future upstream changes may still require a Companion update.

This updates **Spoolman**, not the Companion itself. Download new Companion releases here. See [updates and recovery](docs/USER-GUIDE.md#updates-and-recovery) for details.

## What gets installed?

- Spoolman, its database, private Python and logs live under `%LOCALAPPDATA%\SpoolmanNative`.
- The extracted companion and launcher logs live under `%LOCALAPPDATA%\SpoolmanNativeInstaller`.
- A per-user scheduled task manages sign-in startup. The controller requests elevation; the Spoolman task runs with limited privileges.
- It does not uninstall Docker or WSL, replace a shared Python installation, or change global PATH or the saved system execution policy.

The small EXE launches the included PowerShell/WinForms companion. Its [C source](native/launcher.c), [PowerShell code](src) and [build instructions](docs/BUILDING.md) are public. No account or cloud service is required to manage a local installation; downloads use upstream services.

**Network access:** private-LAN access is opt-in. Spoolman does not provide authentication here; devices allowed to connect can read and modify inventory. Do not expose it directly to the internet. [Network configuration](docs/USER-GUIDE.md#local-and-private-lan-access)

## Help and contribute

Found a launch, installation, backup or runtime-management issue? [Open an issue](https://github.com/Darikzen/Spoolman-Windows-Companion/issues/new/choose) with your Windows version, Companion/Spoolman versions, steps to reproduce and the error text. Remove private paths, addresses and inventory details from logs before posting. For Spoolman's own web interface or printer integration, start with the [upstream documentation](https://github.com/Donkie/Spoolman/wiki).

Bug fixes, documentation improvements and Windows test reports are welcome. Read [building and testing](docs/BUILDING.md) before submitting code. There is no claim of an independent security audit or production certification.

## License and credits

Companion code is [MIT licensed](LICENSE). [Spoolman](https://github.com/Donkie/Spoolman), created by Daniel Hultgren and contributors, is a separate project with its own license. Downloaded Python, uv and other dependencies retain their upstream notices.
