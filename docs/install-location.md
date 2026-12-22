# Install location and elevation (review and proposal)

## What is true today (read from the repo, not run on a PC)
- `src-tauri/app.manifest` asks for `highestAvailable`: on an administrator account the app starts elevated (UAC prompt), on a standard account it runs as the user.
- The installer is Tauri's default NSIS per-user mode and installs to `%LOCALAPPDATA%\PC-Opti`. That folder is writable by any program running as the user.
- The updater only auto-installs the per-user NSIS copy and runs it silently (`/S /UPDATE`), which needs no prompt because per-user setup needs no admin.

## The risk
An elevated program whose files sit in a user-writable folder is a privilege-escalation path: any program that runs as the user (no admin needed) can replace `lathe.exe` or a DLL beside it, and the next launch, accepted by the user at a normal UAC prompt for "Lathe", runs that code as administrator. The research helper made the same point; it is an inference from how Windows works and has not been demonstrated here.

## Options
| | A. Keep per-user, run as invoker | B. Per-machine install, keep elevation | C. Per-machine install, split the elevated part |
|---|---|---|---|
| Install folder | `%LOCALAPPDATA%` | `%ProgramFiles%\Lathe` (admin-writable only) | same as B |
| App rights | user; HKLM tweaks and fan service fail | admin (UAC at launch) | user for the UI, a small elevated helper for HKLM |
| Closes the risk | yes, nothing elevated | yes | yes, and least rights for the UI |
| Updater | unchanged | silent install must run elevated: the app already is, so no extra prompt, but standard-account users get a UAC prompt | helper change plus B |
| Effort | small, loses features | medium | large |

## Recommendation: B now, C later
1. Switch NSIS to `installMode: "perMachine"` (installs to Program Files, one UAC prompt at install). Keep `highestAvailable`.
2. Updater: allow the per-machine path in the "is this the installed copy" check and keep `/S /UPDATE`; the elevated app starts the installer without a second prompt. A standard-account run keeps "get it from GitHub".
3. Migration: a new per-machine setup must remove the old per-user copy (`%LOCALAPPDATA%\PC-Opti`) and keep `%APPDATA%\PC-Opti` data. The old per-user copies (0.6.x to 0.8.x) cannot self-update, so this is a manual install anyway; document it in the release notes.
4. Test on a clean Windows VM: fresh install, install over a per-user copy, silent update from the app, uninstall leaves no files or tasks.

This changes the install folder, the updater and the installer, so it needs the lead's and Louis's go-ahead and a real-PC check before it ships. Not implemented in this PR.
