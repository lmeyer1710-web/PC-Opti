# PC-Opti

A Windows 10/11 gaming optimizer that **measures first**. It finds real problems, applies reversible tweaks, and proves with frame-time benchmarks whether each change helped. Claude can diagnose your results and suggest fixes, but nothing runs until you approve it.

## Quick start

1. Download the repo (**Code > Download ZIP**) and unzip it.
2. Double-click **`Start-PCOpti.bat`** and approve the admin prompt.
3. Go to **Health > Run health check** and fix anything marked *Problem* or *Warn*.

Prefer a text menu? Run `powershell -ExecutionPolicy Bypass -File .\PCOpti.ps1`. Add `-DryRun` to preview tweaks without changing anything.

## Your hardware, detected

Every time PC-Opti starts it reads your CPU, GPU, memory and Windows version. The banner at the top shows what it found, and the **My PC** tab lists every feature as *Works*, *Limited* or *Not available*, with the reason. Features that don't apply to your PC (for example the frame generation mod on an RTX 40 card, or X3D core pinning on a single-CCD CPU) are greyed out wherever they appear, and the commands refuse them too.

## Optimize everything

One button applies every fix PC-Opti can make by itself:
- restore point
- recommended tweaks that work on your PC
- monitors set to their best refresh rate
- game-profile watcher and automatic fan control turned on
- faster DNS (only when clearly faster)
- newest signed DLSS/FSR/XeSS in games without anti-cheat

Whatever is left (XMP/EXPO, Resizable BAR, PBO) can only be changed in the BIOS, so PC-Opti lists those items and offers **Restart into BIOS**. Claude's suggested fixes can also be applied together with **Apply all fixes** (one confirmation, restore point first).

## Features

| Tab | What it does |
|---|---|
| **Health** | Read-only checks for what costs the most FPS: monitor stuck at 60 Hz, AMD chipset and X3D scheduling drivers, Ryzen BIOS tuning guidance (EXPO, PBO, Curve Optimizer), timer resolution, interrupt (MSI) mode of the GPU and network card, RAM below its rated speed (XMP/EXPO off), single-channel RAM, old or missing GPU driver, Resizable BAR, games on a hard drive, low disk space, CPU slowing down under load (optional 20-second test), startup clutter, heavy background apps. Saves an HTML report. |
| **Tweaks** | Reversible one-click tweaks (table below). Makes a restore point first and saves every original value. You can revert one tweak or all of them. |
| **Game profiles** | Per game: high-performance GPU, priority, performance power plan only while playing, apps to close and reopen, **calming of background apps that hog the CPU**, **Ryzen X3D core pinning** (cache or frequency CCD, detected from the CPU's L3 layout), and **NVIDIA driver settings** (FPS cap, Low Latency Mode, prefer maximum performance) written through NVIDIA's driver-settings API, with the originals restored when you delete the profile. A watcher applies the profile when the game starts and restores everything when you quit. It can start with Windows, and it runs without admin rights. |
| **Benchmark** | Records average FPS, 1% and 0.1% lows, and stutters with Intel's [PresentMon](https://github.com/GameTechDev/PresentMon) (downloaded from its official releases, and refused unless validly signed by Intel). Also records latency when PresentMon reports it. **Record video** captures the screen (on the GPU's encoder, NVENC, when available), and **Make before/after video** builds a side-by-side video with each run's stats and a live per-second FPS counter. FFmpeg installs automatically. Compares every run with your baseline. **A/B test** records, applies one tweak, records again, and asks whether to keep it. |
| **Upscalers** | Finds the DLSS, FSR and XeSS files in your games and swaps in the newest version found on your PC, or a DLL you downloaded. Newer versions often look sharper and ghost less. Only files validly signed by NVIDIA, AMD or Intel are used, originals are backed up (one-click restore), and games with anti-cheat are skipped. |
| **Network** | Wired or Wi-Fi, ping, jitter and packet loss to your router and the internet (so you can tell a home problem from your provider's), and DNS speed. One click switches DNS, and one click restores it. |
| **Frame gen** | For RTX 20/30 cards: finds your games that support DLSS Frame Generation and installs the [dlssg-to-fsr3](https://github.com/Nukem9/dlssg-to-fsr3) mod (FSR 3 frame generation in place of DLSS FG) from the zip you download from Nexus Mods. Expect noticeably more FPS, a bit more input lag and occasional glitches. Existing files are backed up and removal restores them. **Never use it in online games with anti-cheat: a modified DLL can get you banned.** PC-Opti refuses games where it finds anti-cheat, but it can't detect every online game. |
| **Fans** | AI-assisted fan tuning. It maps each fan control to its fan, finds each fan's lowest reliable speed, then runs a load (built-in CPU stress or your game) at different fan settings to measure how much each fan cools the CPU and GPU. From that it works out the quietest speeds that hold your target temperatures, turns them into fan curves, and Claude can review the results (airflow balance, fans that barely help, curve sanity). Everything it needs installs automatically on first use: [LibreHardwareMonitor](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor) from its GitHub releases, and the signed [PawnIO](https://pawnio.eu) driver through winget (or its GitHub release after a signature check). Restart once if no fans show up. Safety: temperatures are checked every 2 s, all fans go to 100% at the safety limit, pumps and unresponsive fans are never slowed, and fans always go back to automatic control. When the test finishes, **PC-Opti applies the curves automatically**: a background task (starts with Windows) runs them, speeds fans up at once and slows them gently, goes to 100% near the temperature limit, hands the fans back to the BIOS if sensors fail or it stops, and restarts itself within a minute if it ever dies. **Turn off automatic fan control** hands the fans back to the BIOS. |
| **Ask Claude** | Sends a summary of your hardware, findings and benchmarks to Claude. You can preview exactly what is sent. Claude returns a diagnosis and fixes you approve one at a time. You can also report a PC-Opti bug as a GitHub issue that `@claude` can fix. |

**Export setup / Import setup** saves your profiles, settings and active tweaks to one file, so a new PC can be set up the same way.

## Tweaks

| Tweak | Default | Notes |
|---|---|---|
| Ultimate/High Performance power plan | Recommended | Or let game profiles turn it on only while you play |
| Game Mode | Recommended | |
| Hardware-accelerated GPU scheduling | Recommended | Supported GPU and driver; restart |
| Optimizations for windowed games | Recommended | Windows 11; lower latency in borderless games |
| Xbox Game Bar background recording off | Recommended | |
| Higher scheduling priority for games (MMCSS) | Recommended | Restart |
| Automatic daily restore point | Recommended | Turns on System Protection |
| Power throttling off | Optional | Hybrid Intel CPUs and laptops; more power use |
| No Sticky Keys pop-up | Optional | |
| Mouse acceleration off | Optional | Sign out to apply |
| Visual effects for performance | Optional | |
| Store apps in background off | Optional | Mainly Windows 10 |
| Global timer resolution requests | Optional | Windows 11; restart, then A/B test it |

## What it deliberately doesn't do

- **No security trade-offs.** It never turns off Defender, the firewall, UAC, Windows Update or Memory Integrity (it tells you Memory Integrity's FPS cost and leaves the choice to you). Claude's suggested commands go through the same safety check.
- **No snake oil.** No RAM "cleaners", registry cleaners, "disable Nagle" or similar tweaks that testing shows do nothing or make things worse.
- **No BIOS, driver or overclocking changes.** The health check tells you when XMP, Resizable BAR or a driver update would help, and how to do it.
- **No miracles.** Tweaks mostly smooth out stutter. Big FPS gains come from fixing what the health check finds and from in-game settings.

## Ask Claude setup

You have two options:
- **API key:** create one at [console.anthropic.com](https://console.anthropic.com) and paste it in the **Ask Claude** tab. It is stored encrypted for your Windows account (DPAPI). API usage is billed by Anthropic.
- **No key:** click **Copy for Claude app** and paste the report into a Claude chat.

To have Claude fix bugs in PC-Opti itself, install the [Claude GitHub app](https://github.com/apps/claude) on this repo. **Report a PC-Opti bug** then opens a pre-filled issue that mentions `@claude`.

## Where things are stored

Everything goes in `%LOCALAPPDATA%\PCOpti`: original values (`original-values.json`), profiles, benchmarks, reports, and logs (`pcopti.log`, `watcher.log`, `errors.log`).

## Requirements

- Windows 10 (2004 or later) or Windows 11
- Windows PowerShell 5.1 (comes with Windows)
- An administrator account

## Development

`PCOpti/lib/*.ps1` holds the module code and `PCOpti.ps1` is the entry point. Tests use Pester 5 (`Invoke-Pester ./tests`), and GitHub Actions runs PSScriptAnalyzer and the tests on every push.
