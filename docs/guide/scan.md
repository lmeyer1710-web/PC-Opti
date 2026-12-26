# Full scan

The full scan looks for what is behind crashes, Wi-Fi drops and wrong settings. **The scan itself only reads.** Reading changes no setting, service, driver, log or registry value. Since 0.9.0 it can also fix a short list of wrong settings afterwards. See "Automatic fixes" below; you choose how much it does by itself.

Open it from **Health check > Full scan**. (The quick check on the same screen is a shorter look at the usual suspects: refresh rate, Resizable BAR, drivers, RAM speed, game drive, startup load.)

## Before you start

You can tell the scan what you're seeing, which helps it weigh what it finds:

- **Symptoms:** Wi-Fi drops, crashes or restarts, freezes, slow, or "just check everything".
- **When did it start?** Not sure, in the last week, in the last month, or longer ago. A change in the last week makes recent driver and settings changes count for more.
- **Anything else?** One line in your own words.
- **Check Windows files and drives too.** An extra, much slower step. You can cancel at any time.
- **Ask Claude what's behind the problems.** Off unless you have saved a Claude API key in Settings. See "Using Claude" below.

Press **Start full scan**. You can keep using the PC while it runs, and **Cancel** stops it.

## What it reads

The scan runs on your PC in these steps:

1. **Settings, drivers and devices**: relevant Windows settings and driver versions.
2. **Wi-Fi history**: the Wi-Fi adapter and its recent disconnects.
3. **Crashes and restarts**: Windows' crash and power-loss records, and blue-screen dump headers.
4. **Windows files and drives** (only if you ticked the box).
5. **Rules and what changed**: a set of fixed rules compares what it found with known problems, such as "crash recording is off", "Wi-Fi power saving is on" or "a driver changed right before the crashes started".
6. **Claude** (only if you chose it, after you've seen what would be sent).

Anything Windows refuses to share is recorded as "denied", never as fine. If some checks couldn't be read, the results say so, and running Lathe as administrator gives a fuller result.

## Reading the results

Each finding has a plain title, how sure Lathe is, and an evidence list you can open to see the readings behind it. A healthy PC says so. Findings built on thin evidence say that instead of guessing. The report can be copied **without names or addresses**, for asking for help.

Treat the findings as leads. Compare a count you're surprised by with Windows itself (Event Viewer > System; Kernel-Power 41 and BugCheck 1001 are the crash records) before you act on it.

## How serious is it?

Each finding is High, Worth a look or Information, from a written table. See [How Lathe decides how serious a finding is](severity.md).

## How Lathe decided

Each finding can show how it was decided: the **rule** that fired, what **set it off**, and each fact it rested on, with where and when it was read. It also shows the **evidence** (on main, not in a release yet): Documented (Microsoft or the maker says what this means), Measured (this PC recorded it, so it is only as strong as the rule's wording) or Anecdote (it rests on reports from people or a weak source, so it is information only).

## Automatic fixes (since 0.9.0)

Only four fixes exist, each for a setting that has one documented right value:

- **Crash recording is off:** Crash dump type goes from Off to Automatic memory dump.
- **A service is disabled that Windows needs:** DHCP Client, DNS Client or Windows Event Log goes from Disabled back to Automatic.

Rules that never change:

- **The first scan on a PC never fixes anything by itself.** It reports, and says so. Only later scans can apply fixes.
- **A restore point is made first** ("PC-Opti: before …"). If System Protection is off, so none can be made, no automatic fix is applied and the scan says why.
- **No fixes while a game is running.** They show as waiting and apply after the game closes.
- **Every fix is logged and has Undo.** Undoing an automatic fix also puts it on **Settings Lathe leaves alone** (Settings > Scanning), and Lathe will not apply it by itself again.
- If Windows does not keep the new value, Lathe restores the old one and tells you.
- Nothing Claude says ever triggers a fix.

Choose the level under **Settings > Scanning > Automatic fixes**: *Fix automatically* (the default), *Fix and tell me after*, *Ask first*, or *Off* (the scan only reports and every fix is a button you press).

## Using Claude (optional)

If you saved an API key (Settings > Scanning), the scan can ask Claude to explain what might be behind the findings. This is always opt-in, and before anything leaves your PC:

- Lathe shows you **the exact text** it would send, in a window titled "Send this to Claude?".
- Your name, the PC's name, Wi-Fi names, addresses and serial numbers are left out or replaced (a network becomes `network-1`).
- **Send** sends it; **Skip Claude** keeps everything on your PC and you still get the full result.
- Claude's answer is shown as Claude's opinion, labelled as such. It never runs commands and never changes anything.
- Crash dumps and logs are never uploaded.

The key is stored in Windows Credential Manager for your account, and can be removed in Settings at any time. Claude's service bills your own API account.

## What is preview

- The scan has mostly run on test data and test machines, not on many real PCs.
- Crash-dump parsing and some event names are written from documentation and haven't been compared with a wide range of real Windows installs.
- Automatic fixes are new and have not been run on a real PC yet.
