# Finding your way around

The sidebar is grouped by what you are doing:

| Group | Screens |
|---|---|
| This PC | **Home**, **Games** |
| Check | **Health check**, **Wi-Fi radar**, **Desk sonar** (see [Desk sonar](desk-sonar.md)), **Mouse test** (report rate, jitter and late reports of your mouse) and **Benchmarks** (can't record yet) |
| Change | **Optimizations**, **Fans** |
| Undo | **Restore & log**, **Settings** |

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
