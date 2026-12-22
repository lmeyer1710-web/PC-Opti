# winget manifest (draft)

Not submitted. winget needs a stable, public installer URL, a SHA-256 for it, and an installer that passes
Microsoft's automated checks (silent install, uninstall leaves nothing behind, no antivirus hit). An unsigned
installer often fails the antivirus check, so this waits on code signing (`docs/code-signing.md`).

Steps when ready (per release):
1. Fill `Lathe.Lathe.installer.yaml` with the release's URL and the hash from `SHA256SUMS.txt`.
2. `winget validate packaging/winget` and `winget install --manifest packaging/winget` on a clean Windows VM.
3. Submit with `wingetcreate` to microsoft/winget-pkgs (needs Louis's GitHub account).

The package id `Lathe.Lathe` is a proposal; ask before submitting.
