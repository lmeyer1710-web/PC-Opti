> **Not released yet.** This describes the new navigation and Games hub (PR #62), which hasn't landed. The Home screen has merged; the sidebar layout below hasn't.

<!-- Needs PR #62 (command center and Games hub) and PR #63 (Home) merged. -->
# Finding your way around

The sidebar is grouped by what you are doing:

| Group | Screens |
|---|---|
| This PC | **Home**, **Games** |
| Check | **Health check**, **Wi-Fi radar**, **Benchmarks** (sample data for now; and **Desk sonar**, if its PR has landed: see [Desk sonar](desk-sonar.md)) |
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

One page per game, in three parts: its **profile** (tweaks applied only while it runs), its **upscaler files** (see [Game upgrades](game-upgrades.md)) and its **last crash**, if one was recorded.

**Launch with its profile** starts the game with the profile applied, and the profile undoes itself when you quit. **Save profile** keeps your choices.

### Crash cards

When a program crashed, Lathe groups the crashes by program and shows how many, when, and any clue: the module it crashed in ("It crashed inside nvwgf2umx.dll, the NVIDIA graphics driver, in all 4 crashes"), the error code in plain words, and how many crashes had a graphics driver reset within two minutes. This points at a likely cause. It doesn't prove one.
