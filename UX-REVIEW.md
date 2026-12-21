# UX review — compact companion 0.4

## Changed after owner rejection of 0.3
- Navigation uses a compact flat-button strip under a short header; no native TabControl or white tab-page frame.
- System/Dark/Light selector is always in the header.
- Home contains observed service/startup state and everyday actions; LAN/Fluidd/network configuration moved to Advanced & help.
- Main content has no inset border. Pages scroll only if content exceeds the viewport; the entire form does not scroll.
- Persistent status and safe cancellation remain in the footer. Detailed output is collapsed by default and toggled with Show/Hide details.
- Detail results append on separate lines instead of replacing stage history or running into the next timestamp.
- New UI modules have UTF-8 BOMs for Windows PowerShell 5.1 source decoding.
- Native System/Light/Dark palettes, high-contrast precedence and existing saved preferences retained. Standard OS input/dropdown/scroll chrome may still follow Windows rendering; no claim of fully custom dark scrollbars.

## Startup repair candidate
Normal GUI processes no longer inherit Hidden startup-window state. A narrowly scoped native helper hides only the dedicated launcher console. Startup checkpoints and explicit activation/taskbar visibility make failures observable. This changes the launch mechanism; the original Windows failure's root cause is not established, and normal UAC launch still needs owner acceptance.

## Evidence boundary
Production layout, navigation clicks, detail expansion/collapse, resize geometry, read-only status, existing action callbacks and process/provider contracts are exercised locally. These are Linux PowerShell/control seams, not Windows rendering proof. Public release remains blocked on Windows DPI/minimum-size, keyboard/high-contrast/readability, same-account UAC launch, fresh-PC setup, service/firewall and reboot acceptance. No runtime, inventory or endpoint changes are performed by this UI build.

## Companion 0.5 additions
Home now exposes Check for updates and Update Spoolman without changing the owner-accepted compact navigation/appearance arrangement. Brand is Spoolman Windows Companion; runtime/task/data identifiers are preserved. Update confirmation states service downtime, printer-idle/no-edit requirement and retained backup. Fresh installs resolve official latest stable; existing installs only update on explicit request. This is not a companion self-updater or a promise of universal future compatibility. Windows GUI/provider acceptance of this new flow is pending.

The Home version selector defaults to Latest stable, visibly marks 0.27.1 as last tested, and loads stable alternatives on Check for updates. It is disabled while an operation is busy. Explicit version choice is not permission to downgrade a newer database. Compatibility/last-tested labels must never be presented as a guarantee on every Windows machine.
