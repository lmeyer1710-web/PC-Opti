<!-- Needs PRs #61 (apply and restore), #58 or #62 (screens) merged. #55 (planning core) is already on main. -->
# Game upgrades (DLSS, FSR and XeSS files)

Many games ship their own copy of an upscaler library: DLSS (`nvngx_dlss.dll`, frame generation, ray reconstruction), FSR (`amd_fidelityfx_dx12.dll`, `amd_fidelityfx_vk.dll`) or XeSS (`libxess.dll`). The copy can be older than the newest one. Lathe can replace a game's copy with a newer one it can verify. It is a preview feature.

Find it on a game's own page under **Games** (in the command-center layout), or on a **Game upgrades** screen in earlier layouts.

## What Lathe will and won't do

- **It only replaces a file with one it can verify:** signed by its maker (NVIDIA, AMD or Intel) and matching a list of known files that ships inside Lathe.
- **Nothing is downloaded.** A newer copy is one already on this PC, for example in another game.
- **Single-player games only.** Online games are listed as "Online game, left alone" with no button, because anti-cheat can treat a changed file as tampering.
- **Never while the game is running.** The preview says "Close the game first".
- **Every replacement is backed up first**, and **Restore** puts the old file back. Restore refuses if the game has changed the file since ("The game updated this file since, so Lathe leaves it alone").
- A read-only file, or one it can't verify, is left alone and the row says why.

## Replacing a file

1. Open the game's page. Each upscaler file shows with its version, for example "DLSS 3.5.10".
2. Press **Preview** (or **Preview 3 files**).
3. The panel lists, per file: the version and hash now, the version and hash it would become, where the new copy comes from, and the folder the backup goes to.
4. Tick the files you want and press **Replace N files**.

## When a swap is undone behind your back

Steam's "verify files" or a game update can put the old file back. Lathe can notice that a swapped file has been reverted and offer to apply the swap again. It never does it silently.

## Restoring

Under **Restore** on the same screen, each backup shows the game, the file, the date and the old version, with **Restore**.

## Honest limits

A newer file sometimes looks better and sometimes breaks a game. Lathe makes no promise about speed or quality. Test the game, and restore if it behaves worse. It has not been tested against a real library of games yet, and the list of known files is small.
