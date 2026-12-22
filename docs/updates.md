# Updates

At every start Lathe (PC-Opti) looks for a newer release on GitHub and says in Settings when there is one. **Installing automatically is off by default.** With **Install updates automatically** on, it installs the newer version with no prompts and restarts; with it off, **Install now** in Settings does the same when you press it. After an update, the first launch shows that version's release notes.

## What happens

1. **10 seconds after start**, a background thread asks `api.github.com` for the project's releases (`lmeyer1710-web/PC-Opti`). Startup never waits for it.
2. The newest release by version number wins. Drafts and tags that are not versions are ignored. Pre-releases count, because current releases are published as pre-releases.
3. It installs only a version **strictly newer** than the running one. The same or an older version does nothing, so it never downgrades.
4. It downloads the `PC-Opti_<version>_x64-setup.exe` file to `%TEMP%\PC-Opti-update`, checks it, then starts it silently (`/S /UPDATE`) and exits. The installer replaces the app, and PC-Opti starts again (the installer does it, with a fallback that starts it if the installer did not).
5. The installer is the per-user one (Tauri's default `currentUser` mode, installing to `%LOCALAPPDATA%\PC-Opti`), so `/S` needs no administrator prompt.

It does not install:

- while a game the watcher is tracking is running (it tries at the next start);
- when the running copy is not the per-user install (a dev build, a portable copy, an MSI install). The Settings row then says an update exists and to get it from GitHub;
- the same version again within 24 hours of an attempt that did not take, so a failing installer cannot loop.

## Settings

**Install updates automatically** (default off until the silent install has been proven on a real PC). When off, PC-Opti still checks at start and says an update is available; **Install now** in Settings installs it. **Check now** asks GitHub immediately and ignores the back-off below.

State lives in `%APPDATA%\PC-Opti\updater.json`: the switch, `lastSeenVersion`, failure count and the last install attempt.

## Release notes

On the first start of a new version (running version greater than `lastSeenVersion`), a window shows the GitHub release notes for tag `v<version>`. They are Markdown, read into plain data and drawn with normal components: no HTML from GitHub is ever inserted, tags and comments are dropped, and links show their text only (**View on GitHub** opens the release page). If GitHub cannot be reached, the window still opens with a short message. Closing it records the version.

A fresh install shows nothing. Someone who already had PC-Opti's data folder but no `updater.json` (updating from a version before this feature) sees the notes once.

## Trust model

- **Where from.** The installer URL must be exactly `https://github.com/lmeyer1710-web/PC-Opti/releases/download/<tag>/<file>` for the release's own tag. Anything else is refused. Redirects to GitHub's download servers are followed, but only over HTTPS.
- **Integrity.** GitHub reports a SHA-256 `digest` for each uploaded file. When it is present the download must match it, or it is deleted and nothing runs. When it is absent (older uploads) the install still requires the official URL and a byte count that equals the size GitHub reports. The file is hashed again just before it runs. A `digest` in a format PC-Opti does not understand is refused, not treated as missing.
- **Size.** Between 1 MB and 500 MB, and the download is cut off if it exceeds the listed size.
- **Transport.** HTTPS with rustls and the bundled Mozilla root certificates (no OpenSSL, no Windows certificate store). Plain HTTP is never used.
- **Privacy.** Plain GET requests. The only thing sent that identifies anything is the `User-Agent` `PC-Opti-updater/<version>`, which GitHub requires. No machine or user data.

- **Signature.** Once a public key is built in, the installer must have a valid `<installer>.sig` (Ed25519, key kept off GitHub), or it is refused. See `docs/signed-updates.md`. No key is built in yet, so this is not enforced today.

Limits to know:

- **The installer is not code-signed**, and there is no signing key as with `tauri-plugin-updater`. The digest comes from the same GitHub account that hosts the file, so it protects against a corrupt or truncated download and against a tampered CDN, **not** against someone who controls the repository's releases. Whoever can publish a release can ship code to every install. Protect the GitHub account (2FA) and release permissions accordingly. Moving to signed updates later means generating a key, storing it as a repository secret, and switching to the Tauri updater plugin.
- The unauthenticated GitHub API allows 60 requests per hour per IP. The app makes one or two per start.
- The installer is unsigned, so antivirus or SmartScreen may block or quarantine it. That counts as a failed attempt. The silent install and the restart have not yet been tested on a real PC; check the first real update by hand.
- A release published before its installers finish building (the release workflow builds them after publishing) shows "no installer yet"; the next start tries again.

## Failures

Nothing here can crash the app. A network or download failure sets a status line and backs off: 5 minutes after the first failure, doubling each time, capped at 24 hours (checked at start only). A manual **Check now** is never held back. An unexpected panic in the update thread is caught and shown as a status.

## Where the code is

| Part | File |
|---|---|
| Versions, release and asset choice, digest, back-off, changelog decision (pure, tested) | `crates/pcopti-core/src/updates.rs` |
| GitHub requests, download, hashing, running the installer | `crates/pcopti-win/src/updater.rs` |
| Startup thread, state file, commands and events | `src-tauri/src/updater.rs` |
| Settings controls, release notes window, Markdown reader | `src/screens/Settings.tsx`, `src/components/ChangelogModal.tsx`, `src/lib/markdown.ts` |
