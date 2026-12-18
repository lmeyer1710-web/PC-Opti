# PC-Opti

**GameBoost.ps1** is a PowerShell script for Windows 10/11 that applies common gaming performance tweaks. Every change can be undone.

## How to run

1. Download `GameBoost.ps1`.
2. Open PowerShell in the folder where you saved it and run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\GameBoost.ps1
   ```
3. Approve the admin prompt, pick an option from the menu, then restart.

To see what it would change without changing anything, add `-DryRun`:
```powershell
powershell -ExecutionPolicy Bypass -File .\GameBoost.ps1 -DryRun
```

## Safety

- Makes a **System Restore point** before the first change.
- Saves the **original value** of every setting it touches to `%ProgramData%\GameBoost\original-values.json`.
- Menu option **5 (Revert)** puts every setting back exactly as it was.

## What it can do

| Tweak | Default | Notes |
|---|---|---|
| Ultimate/High Performance power plan | Recommended | Uses more power; on laptops, best when plugged in |
| Game Mode on | Recommended | |
| Hardware-accelerated GPU scheduling | Recommended | Needs a supported GPU and driver; restart required |
| Xbox Game Bar background recording off | Recommended | Turns off automatic clip capture |
| Higher scheduling priority for games (MMCSS) | Recommended | Restart required |
| Mouse acceleration off | Optional | Raw 1:1 aim; sign out to apply |
| Visual effects for performance, no transparency | Optional | Windows looks plainer |
| Store apps not running in the background | Optional | Mostly affects Windows 10 |

It also has:
- **Temp file cleanup**, which skips files that are in use
- **A list of startup programs**, so you can turn off the ones you don't need in Task Manager > Startup apps

## What it can't do

- **No big FPS jumps.** These tweaks cut stutter and background interference. Expect a few percent at most. Your GPU, drivers and in-game settings matter far more.
- **No drivers, BIOS or overclocking.** Updating GPU drivers and turning on XMP/EXPO for your RAM often help more than anything here.
- **No risky "debloat" tweaks.** It does not turn off Defender, Windows Update, core services or security features.
- **It doesn't turn off startup apps for you.** It only lists them.
- **Some tweaks depend on your hardware.** When a tweak isn't supported (for example, a laptop that only allows the Balanced plan), the script skips it and moves on.

## Requirements

- Windows 10 (2004 or later) or Windows 11
- Windows PowerShell 5.1, which comes with Windows (restore points don't work in PowerShell 7)
- An administrator account
