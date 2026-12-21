# Testing status

[Back to the README](../README.md)

## v0.5.1 preview

The original native Windows runtime was used with a real inventory and accepted after reboot/sign-in. The earlier companion UI, recovery and inventory reimport were exercised on Windows. The compact 0.4 UI was visually accepted.

That evidence does **not** validate every feature in 0.5.0. The v0.5.0 EXE was reported working by its Windows user; 0.5.1 changes naming and packaging, not runtime behavior. Fresh-PC provisioning and the update transaction still need end-to-end Windows qualification, including UAC, actual Task Scheduler/firewall behavior and recovery on Windows.

## Automated checks at publication

- All 23 PowerShell scripts passed on the Linux authoring host.
- Python discovery ran 12 tests; one opt-in real-backend test was skipped in that run.
- Artifact tests checked AMD64 PE format, GUI subsystem, exact embedded source ZIP and byte-identical executable rebuilds.
- CMD/ZIP packaging checks verified the embedded payload and source/artifact hashes.
- The four public release downloads were fetched anonymously and matched the local bytes and SHA-256 values.

Transaction regressions use real SQLite databases and real directories, with substituted Windows task/process providers. They cover running/stopped updates, refusal gates, writes immediately before stop, swap interruption boundaries, failed-start recovery, repeat recovery, live-writer refusal and invalid receipt paths. These are useful regressions, **not** Windows scheduler, network or GUI acceptance.

A separate prepublication smoke test downloaded official Spoolman 0.27.1, checked its digest and metadata, and staged dependencies on Linux. A platform-layout bridge was used; that is not proof of Windows private-Python provisioning. Earlier real-backend integration checks exercised API/UI, persistence and backup/restore. See [build instructions](BUILDING.md) for the opt-in test.

## Reporting Windows results

Useful reports include the Companion version, Windows version/architecture, Spoolman version, whether this is a fresh or existing install, the action exercised and the observed result. For update reports, distinguish "no update available" from a real version switch. A running task alone does not prove API readiness or inventory preservation.

Do not test destructive paths against your only valuable inventory. Keep an independent backup, use a disposable installation where appropriate, and never run two writers against the same database. Redact personal paths, addresses and inventory details from public reports.
