# Finding your way around

The sidebar is grouped by what you are doing:

- **This PC:** **Home**, **Games**
- **Check:** **Health check**, **Wi-Fi radar**, **Desk sonar** (see [Desk sonar](desk-sonar.md)), **Mouse test** (report rate, jitter and late reports of your mouse), **Frame pacing** (see below), **GPU memory watcher** (see below) and **Benchmarks** (can't record yet)
- **Change:** **Optimizations**, **Fans**
- **Undo:** **Restore & log**, **Settings**

(Earlier versions called Home "Overview", Games "Game profiles" and the radar "WiFi radar", and listed Game upgrades separately. Old links to `#/upgrades` open Games.)

## Home

One sentence about the PC, such as "Two things are worth a look" or "Nothing needs fixing right now", and one best next action ("Fix in Health check", "Open Optimizations" or "Run health check"). If nothing has been checked yet it says so rather than calling the PC fine.

- **Needs a look:** up to four items, problems first, then a ready update. More are in Health check.
- **Quick actions:** Run health check, Create restore point.
- **Recent changes:** the latest changes in the log.
- **Your games:** the games you played most recently.
- **Show graph:** the CPU and GPU temperature for the last minute.
- **Where points are lost:** how the system score is made up. The score is Lathe's own and not a performance number.

## Games

One page per game, in five parts: its **profile** (tweaks applied only while it runs), its **upscaler files** (see [Game upgrades](game-upgrades.md)), its **last crash**, if one was recorded, its **saves** and its **tools** (since 0.9.3).

**Saves** needs a list of where games keep saves. Downloading it fetches about 18 MB from GitHub, once, and only when you click. You can then back up a game's saves (a copy, never a deletion) and restore one; Lathe keeps what was there as its own backup first. Close the game first. If Lathe finds no save folder for a game, it says so.

**Tools** lists programs you add for a game, such as a mod manager. Give the full path to an `.exe` on a drive (like `C:\Tools\tool.exe`); stream names, odd characters and network drives are refused.

**Launch with its profile** starts the game with the profile applied, and the profile undoes itself when you quit. **Save profile** keeps your choices.

### Crash cards

When a program crashed, Lathe groups the crashes by program and shows how many, when, and any clue: the module it crashed in ("It crashed inside nvwgf2umx.dll, the NVIDIA graphics driver, in all 4 crashes"), the error code in plain words, and how many crashes had a graphics driver reset within two minutes. This points at a likely cause. It doesn't prove one.

## Frame pacing (0.9.4)

A draw-rate meter and a full-screen photo test pattern. The meter shows the typical frame, the slowest 1 in 100 and the longest frame, and what one frame should take on your display. Keep the window in front while it measures. The pattern is for a camera: take a 1/20 s photo of the screen and count the lit cells. It is a rough check of this window, not of a game, and not an fps number.

## Ignoring a finding (0.9.4)

On a finding in Health check, **Ignore this finding** asks why and, optionally, a date to look at it again. The finding stays listed under **Ignored by you** with your reason, Lathe never fixes it, and it tells you if it comes back worse. **Stop ignoring** undoes it.

## Comparing two scans (0.9.4)

In **Restore & log**, pick two saved scans (Lathe saves one each time you scan) to see what is new, what is gone and what changed. If a check found nothing this time, that doesn't prove the cause is gone.

## First scan page (0.9.4)

Before your first scan, Health check shows a plain page: what the scan reads, what needs administrator rights, that nothing leaves the PC, that Claude is optional and off until you turn it on, and that nothing changes on a first scan.

## Export your data (0.9.4)

In **Settings**, **Export your data** builds a JSON or CSV copy of what Lathe has stored. You read it first, then copy it or save it to a file you name. If Windows won't let Lathe copy it, save it to a file instead.

## Start with Windows (0.9.4)

In **Settings**, off by default. Turning it on adds one startup entry for you only; it is in the change log and in Task Manager too.

## GPU memory watcher (on main, for 0.9.6)

Watches how much graphics memory the whole PC is using and says whether it keeps climbing, is steady, or moves up and down. A trend needs about half an hour of readings. It can't say which program holds the memory. It is a clue, not a diagnosis.

## Network quality log (on main, for 0.9.6)

On the **Wi-Fi radar** screen, off until you switch it on. It keeps figures for the router and the internet and the outages it saw, so you can tell a router problem from an internet one. You can clear it, after a confirmation.

## Startup manager (on main, for 0.9.6)

On the **Optimizations** screen. Lists what starts with Windows from the places Lathe can read: filter by All, Starts with Windows or Switched off, or search by name. Each row has a switch. Turning one off keeps the entry, so you can switch it back on; it takes effect the next time you sign in, and each change is logged and can be reverted from Restore & log. Entries Windows needs show a lock and "Always on". Some entries need administrator rights to change; those say so. "Startup impact" says "Not measured" when Lathe has no figure.
