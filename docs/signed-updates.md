# Signed updates (design)

## Problem
Today the updater trusts GitHub's SHA-256 `digest` of a file hosted by the same account that publishes it.
Whoever can publish a release (a stolen token, a hijacked account, a malicious workflow) can ship code to every
install that has auto-install on. The checksum guards against corruption, not against the publisher.

## Design
- A detached **Ed25519 signature** over the installer, made with a private key that is **not on GitHub**.
- The matching **public key is compiled into the app** (`UPDATE_PUBLIC_KEYS` in `crates/pcopti-core/src/updates.rs`).
- The release carries `<installer>.sig` next to `<installer>`.
- The signed bytes are `lathe-update-v1\n<tag>\n<file name>\n<sha256 hex>\n`. Binding tag and name stops a valid
  signature being moved to another release or file (rollback to an old signed installer, or swapping files).
- The app checks the signature after the existing checks (official URL, size, GitHub digest) and again right
  before it runs the installer. Any failure deletes the file and shows the reason; nothing runs.
- **Rollout switch:** while `UPDATE_PUBLIC_KEYS` is empty nothing changes. Once a key is listed, a release without a valid
  signature is refused ("not signed"), so an attacker who can only publish cannot make anyone install.
- **Rotation:** the list can hold several keys. Ship the new key in a release signed with the old key; later drop the old one.
  A lost key is the one case that strands installs (they must be reinstalled by hand), so back the key up.
- Auto-install stays **off by default**; signing makes turning it on safe to consider, it does not turn it on.
- Why not `tauri-plugin-updater`: it would need a hosted `latest.json`, a different update flow and a rewrite of the
  watcher/changelog logic that already exists and is tested. The signature scheme is the same idea (Ed25519, key in the app)
  and is about 100 lines.

## Where the key lives (needs Louis)
"Off GitHub" means a file on a machine Louis controls (password manager or an encrypted USB backup). Release flow:
1. The Release workflow builds the installers and attaches them (as today).
2. Louis (or a session on his PC, with his OK) runs the signing tool on the downloaded installer:
   `cargo run -p pcopti-core --example sign_update -- sign <keyfile> <tag> <installer> <installer>.sig`
   and uploads the `.sig` to the release.
Until the `.sig` is uploaded the app refuses that release; a normal install from the website still works.
If a fully automatic flow matters more than the strongest protection, the key can instead be a repository secret
(`LATHE_SIGNING_KEY`, read by the same tool): that still stops a tampered CDN or a swapped asset, but not an attacker who can edit workflows or secrets.
Louis chooses; the code supports both.

First-time setup: `... --example sign_update -- keygen <keyfile>` prints the public key array to paste into `UPDATE_PUBLIC_KEYS`.

## Limits
Not code signing: Windows SmartScreen still warns until the installer is Authenticode-signed (see the SignPath plan).
Never exercised on a real PC: silent install after a signature check.

## Decision: key as a GitHub repository secret (Louis, 2026-12-23)

Louis chose to keep the installer signing key as a repository secret named `LATHE_SIGNING_KEY` (the 32-byte private key as 64 hex characters). The release workflow signs every installer with it and uploads `<installer>.sig`; without the secret that step is skipped.

Setup, done by Louis once (it needs his GitHub account, so it cannot be done from the automation):

1. On a machine he trusts: `cargo run -p pcopti-core --example sign_update -- keygen lathe-update.key`. Keep the file as a backup somewhere private, never in the repository.
2. Add the file's contents as the repository secret `LATHE_SIGNING_KEY` (Settings, Secrets and variables, Actions).
3. Send the printed public key to the release engineer, who puts it in `UPDATE_PUBLIC_KEYS` and then updates are verified.

The key must be in place before the release whose installers should be updatable by signature, and `UPDATE_PUBLIC_KEYS` must only be filled in once that release has been signed (older releases have no `.sig` and would be refused).

## latest.json (groundwork)

Each release also carries `latest.json`: version, tag, and for each installer its address, size, SHA-256 and, once the signing key exists, the hex signature (`"signed": true`). Without the key it is unsigned (`"signed": false`, signature `null`). The app does not read it yet; it still uses the GitHub API and the `<installer>.sig` asset. The file adds no trust of its own: the SHA-256 and signature are verified exactly as before.
