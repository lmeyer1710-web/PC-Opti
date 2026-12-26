# Installer and upgrade-in-place testing

What the CI job `Windows installer` (`.github/workflows/windows-installer.yml`) proves about installing, upgrading and removing Lathe, and what only a real PC can show.

## What CI does, in order

1. Builds the NSIS setup `.exe` and the `.msi`.
2. **Fresh install**: runs the setup silently (`/S`), starts the installed app for a few seconds, checks it stays up, and measures its idle cost.
3. **Update manifest and SBOM scripts** run against the build (`make-update-manifest.ps1`, `make-sbom.ps1`).
4. **Uninstall leaves nothing behind**: runs the uninstaller silently, then checks the install folder has no files, no uninstall registry entry for PC-Opti or Lathe is left, the `PCOpti Fan Control` task is gone, no fan folders or Program Files folders remain, and no Start Menu shortcut remains. `ProgramData\PC-Opti` may remain (the app's own data) and is only listed.
5. **Upgrade in place**: installs the newest *published* release, then the freshly built setup over it with `/S /UPDATE`, exactly the way the app's updater runs it. It then checks that exactly one install folder (`Lathe` or `PC-Opti`) has files (the rename hook removes the old PC-Opti copy), that the app is there, and that it starts and stays up for 15 seconds. It then uninstalls.
6. **MSI**: silent install, then silent uninstall.

If no release has been published yet, or the latest release has no setup `.exe`, step 5 is skipped with a message and passes.

## Reading the log

The upgrade step prints the uninstall registry entries after the old install and after the upgrade, and which install folders have files. A failure "expected exactly one install folder" means the old copy was not removed (the pre-install hook in `src-tauri/windows/hooks.nsh`); "app exited after upgrade" means the new version crashed on startup with the old version's data.

## What CI cannot show

- **Real hardware**: sensors, fan control and the PawnIO driver need a real PC and administrator rights. The runner has no fan controller, so the fan task is only checked to be absent after uninstall.
- **The fan task surviving an upgrade**: the old uninstaller must skip its fan cleanup when run as `/UPDATE` (it does, covered by a unit test and the checklist item "Lathe rename and upgrade" in `real-pc-checklist.md`). CI has no fan task to lose.
- **UAC prompts, SmartScreen, pinned shortcuts and the taskbar**: a pinned old shortcut still breaks after the rename; this is known and listed for a real-PC check.
- **Upgrades from versions older than the latest published one**: CI tests only latest to new. 0.6 to 0.8 behaviour was covered by hand and by unit tests of the installer choice, not by this job.
- **Installer signature**: the installer is not code-signed yet, so SmartScreen warns; see `docs/code-signing.md`.

## Adding to it

Keep each check to one question with one clear failure message, run it after the step it depends on, and never make it depend on the network beyond the GitHub release download that is already there.
