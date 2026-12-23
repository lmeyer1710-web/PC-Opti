# What Lathe never does

These are the promises Lathe is built around. Each one is a rule the team works to, and most have a test behind them. Where a rule is for something not built yet, it says so.

## It never changes your PC without showing you first

- Tweaks show the exact setting, what it is now and what it will be before anything is applied, and wait for you to press Apply.
- **The one automatic exception** is the four catalogued fixes after a scan (crash recording off; DHCP Client, DNS Client or Windows Event Log disabled). Even these never happen on a PC's first scan, never while a game runs, always follow a restore point, and are always logged with an Undo. You can set them to **Ask first** or **Off**.
- It never changes BIOS settings, flashes firmware or installs drivers by itself. BIOS steps are shown to you to do.

## It never hides what it did

- Every change is in the log with its old and new value and a Revert.
- Undoing an automatic fix makes Lathe leave that setting alone from then on.
- Restoring a game file refuses to overwrite a file the game has changed since.

## It never runs commands an AI wrote

Claude, if you turn it on, gives opinions. Lathe never executes anything Claude says, and nothing Claude says triggers a fix.

## It never uploads your PC

- The scan runs on your PC. Crash dumps and logs are never uploaded.
- If you opt in to Claude, you see the exact text first, you press Send or Skip, and your name, PC name, Wi-Fi names, addresses and serial numbers are left out or replaced.
- Network names are never sent anywhere and are shown as `network-1`, `network-2`.
- No account, no analytics, no tracking.
- The only network traffic Lathe starts on its own is a plain request to GitHub's API to check for updates.
- Since 0.9.2 a test checks that every address Lathe can connect to is on a fixed list, that its window may only connect to itself, and that update requests carry only a generic client name and version. (These are tests in the code, not something you can see in the app.)
- Since 0.9.2 a second allowlist drops event fields before anything is sent to Claude, so it only ever sees fields on that list. If Claude can't be reached, the app says so instead of failing quietly.
- Since 0.9.3 Lathe keeps a local log of what it sent to Claude, reads only a limited amount of the event log, and sends a smaller payload. (The log is written; there is no screen for it yet.)
- The list of where games keep saves (about 18 MB from GitHub) is downloaded only when you click, and nothing else is sent. Backing up saves copies files and never deletes or changes a save.
- A saved tool must be a full path to an `.exe` on a drive. Lathe refuses stream names, odd characters and network drives.
- Since 0.9.3 every Lathe data file is written crash-safe (temp file, then rename), so a power cut doesn't leave half a file.

## It never makes promises about speed

No "up to 20% more FPS". Some tweaks help some PCs a little and some do nothing. The Benchmarks screen is built to judge a change against normal noise, but it can't capture real runs yet. Newer upscaler files "sometimes look better and sometimes break a game".

## It never shows made-up data as yours

In a browser, the whole app runs on sample data and labels it. The desktop app shows none: a test fails if it ever returns browser samples. Where a feature isn't built, the screen says so (Benchmarks says Lathe can't record frame rates yet). A reading Lathe can't get shows as unavailable or "not checked", never as fine.

## It never pretends to be sure

A rule with thin evidence says so. A Claude answer is labelled as Claude's. A movement sensor says "movement", not "person". A crash card says "a clue, not a verdict".

## It never touches what it shouldn't

- **Saves, mods and game folders** are never deleted or cleaned. (Disk reports, when built, only list sizes.)
- **Upscaler files** are only replaced with ones it can verify: signed by the maker and matching a list of known files shipped inside Lathe. Never a file you or anyone uploads, and never in an online game.
- **Anti-cheat** is never bypassed or hidden from. Lathe leaves online games alone.
- **No registry cleaner.** Cleaners show no measurable gain and can break things, so Lathe doesn't have one.
- **Hardware:** no overclocking, no voltage writes, no firmware flashing, no EDID editing. Anything that could physically damage hardware isn't built.
- **Other vendors' control apps:** fan and light control is meant to detect iCUE, Armoury Crate and similar and warn rather than fight them. (Planned.)

## It never spies on other people

The Wi-Fi radar and Desk sonar watch your own PC's surroundings and only sense movement. Neither identifies anyone, neither records, and the radar never keeps neighbours' network names. Lathe has no feature for tracking other people's devices, reading other people's traffic or sensing through walls.

## It never uses a driver without asking

Anything that needs a kernel driver is opt-in with an explanation, and the rest of the app works without it. Lathe never advises turning off Memory Integrity or the vulnerable-driver blocklist.

## It never needs you to trust it blindly

It is open source (MIT). The installer isn't code-signed yet, which is why SmartScreen warns: that is a gap, not a feature, and signing is planned. Updates are checked against GitHub's SHA-256 today, and against a signature once a signing key is in place.

If you find something Lathe does that breaks one of these, that is a bug: report it at <https://github.com/lmeyer1710-web/PC-Opti/issues>.
