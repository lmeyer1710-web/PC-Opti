# Lathe

_Formerly PC-Opti. The installer file, the install folder and this repository keep the old name for now, so existing installs keep working._

Lathe is a Windows desktop app that finds what is holding a gaming PC back and lets you fix it, one visible change at a time. It is growing into a **command center** for one PC: its status, its games, its fans and tools, and a history of what changed, all in one place, with no account and nothing sent anywhere. It is built for single-player gaming on an NVIDIA GPU with an AMD CPU, but the scan and most checks work on any Windows 10 or 11 PC.

> **Preview.** Lathe is pre-release software. Releases are published as pre-releases, and most of it has run only on test machines, not on a wide range of real PCs. Read "What is preview" below before you trust it with a PC you can't afford to restore.

Project site: <https://lmeyer1710-web.github.io/PC-Opti/> (once GitHub Pages is switched on for `/docs`).

## What it does

- **Health check.** A quick check of the usual suspects (refresh rate, Resizable BAR, drivers, RAM speed, game drive, startup load, Memory Integrity), each with a plain explanation and what to do about it.
- **Full scan.** A deeper look at crashes, Wi-Fi drops, disk and driver trouble. The scan itself is **read-only**: it reports and explains. After it, Lathe can fix up to four wrong settings (since 0.9.0), never on the first scan of a PC, with a restore point first and an Undo for each. [How the scan works](docs/guide/scan.md).
- **Findings you can question.** Each finding can show how Lathe decided it (the rule, what set it off and the facts it read). You can ignore a finding with a reason and an optional date to look again, and compare two saved scans in Restore & log. Health check can show a redacted support report before you save it, and Settings can export your data as JSON or CSV.
- **Optimizations.** A list of tweaks (power, NVIDIA, AMD, network, services, visual effects). Three can be applied today; the others are shown as advice only, with the reason. Each applicable tweak shows exactly what it changes, how risky it is and whether it is applied. Nothing is applied until you press **Apply selected** and read the list of exact changes. [Optimizations](docs/guide/undo-and-restore.md#applying-tweaks).
- **Restore & log.** Windows restore points, plus a log of every change Lathe made, each with a **Revert**. [Undo and restore points](docs/guide/undo-and-restore.md).
- **Game profiles.** Tweaks that apply only while a given game runs, and are put back when it closes.
- **Fans and live sensors.** A real fan test and control, and live CPU and GPU load, clocks, temperature (NVIDIA GPU) and memory.
- **Benchmarks (not recording yet).** The screen is built to compare frame-time runs against a baseline and to say whether a change moved the numbers more than run-to-run noise ("Did it help?"). **Lathe can't capture frame rates yet**, so on your PC it has no runs to show. [Benchmarks](docs/guide/benchmarks.md).
- **WiFi radar (preview).** Watches how the signal of the networks your PC already sees changes, and shows when something moves near the PC. [WiFi radar](docs/guide/radar.md).

## Install

1. Open the [Releases page](https://github.com/lmeyer1710-web/PC-Opti/releases) and download the newest `Lathe_<version>_x64-setup.exe` (versions before 0.9.2 are named `PC-Opti_<version>_x64-setup.exe`). An `.msi` may be attached as well; the setup `.exe` is the one to use.
2. Run it. It installs for your user only, to `%LOCALAPPDATA%\PC-Opti`, with no administrator prompt.
3. **Windows SmartScreen will say "Windows protected your PC".** The installer is not code-signed yet, so Windows doesn't know the publisher. Click **More info**, then **Run anyway**. If you'd rather check first, GitHub shows a SHA-256 next to each file on the release page; compare it with `Get-FileHash <file>` in PowerShell.
4. Start Lathe from the Start menu. The first time, a short welcome says that Lathe checks the PC, makes a restore point before changing anything, and lets you revert changes. **Run a health check** or **Not now**.

Some features need administrator rights (restore points, services, fan control). Lathe tells you when it does.

Copies of 0.6.x to 0.8.0 can't update themselves. Install a newer version by hand over them; your settings and log are kept.

## Updates

Lathe **checks** GitHub for a newer release each time it starts and tells you in Settings when there is one. **Installing updates automatically is off by default.** With it off, **Install now** in Settings installs it when you choose. With it on, Lathe downloads the installer, checks it against the SHA-256 GitHub reports, installs it silently and restarts.

The installer isn't code-signed, so protect the GitHub account that publishes releases: whoever can publish a release can ship code to every install. The details and the limits of that check are in [`docs/updates.md`](docs/updates.md). The silent install and restart have not yet been proven on a real PC.

## Privacy

- **The scan runs on your PC.** The collector only reads. It changes no setting, service, driver, log or registry value. Fixes are a separate, logged step.
- **Claude is optional and opt-in.** If you save a Claude API key and tick "Ask Claude", Lathe first shows you the **exact text** it would send and lets you press **Skip Claude**. Your name, the PC's name, Wi-Fi names, addresses and serial numbers are left out or replaced (a network becomes `network-1`). Nothing is sent without your press of **Send**.
- **The API key** is stored in Windows Credential Manager for your account. It is never shown again and never given to the app's web view.
- **No uploads of crash dumps or logs.** Claude's answers are shown as opinions and never run anything: Lathe doesn't run commands an AI wrote.
- **WiFi radar** reads signal strength only on your PC, never reads or sends network names off it, and needs no admin rights. Windows may ask for the location permission, because that is how Windows gates Wi-Fi scanning.
- **Updates** send plain requests to `api.github.com`; the only thing identifying is the `PC-Opti-updater/<version>` user agent.
- There is no account, no analytics and no tracking.

## Where it is heading

Lathe is moving from a list of tweaks to a place you run your PC from. What that looks like, and how far along each part is:

| Part | State |
|---|---|
| **Home:** one sentence about the PC, what needs a look, quick actions, recent changes, your games | In 0.9 |
| **Games:** one page per game with its profile, upscaler files and last crash | In 0.9.1 |
| **Game upgrades:** newer DLSS, FSR and XeSS files, verified, backed up and reversible | In 0.9 |
| **Timeline:** what changed since the PC was fine | In 0.9 |
| **Special projects:** WiFi radar, Desk sonar, Block City load test and more | Radar, Desk sonar and the Block City load test are in 0.9; others planned. [Details](docs/guide/special-projects.md) |
| **Startup manager:** switch a startup program off or on, with undo | On the Optimizations screen (0.9.6) |
| **Support report:** a redacted report you can preview and save | Preview dialog in Health check (0.9.3) |
| **Save backup and tool launcher:** back up a game's saves, and launch tools you add per game | In each game's page (0.9.3) |

What stays fixed as it grows: nothing changes without showing you first, everything has an undo, nothing leaves the PC without your say-so. [What Lathe never does](docs/guide/what-lathe-never-does.md).

## What is preview

Said plainly, so nothing here surprises you:

- **Automatic fixes are new** (since 0.9.0) and have not run on a real PC yet. The scan itself only reads.
- **Little has been run on real Windows PCs so far.** The scan, the radar and the automatic update install were built and tested mostly on test machines and by reading the code. Compare what the scan reports with what you see in Windows (Event Viewer, Device Manager) before you act on it.
- **The radar is a preview.** It senses movement near the PC from how the signal wobbles. It doesn't know who or what moved, and it can false-alarm on a noisy link.
- **Not code-signed.** SmartScreen will warn, and antivirus may too.
- **The desktop app shows no made-up data.** Where something isn't built, the screen says so. Benchmarks, for example, says Lathe can't record frame rates in this version, so it has nothing to show. In a normal browser the whole app shows sample data, labelled as such.
- **Few tweaks can be applied.** Most tweaks in Optimizations are now "advice only", because no measured benefit was found. Three can be applied (Game Mode on, optimizations for windowed games, multiplane overlay off); any other tweak Lathe set earlier keeps its Revert.
- **Windows only.** Windows 10 and 11.
- **No promise of more FPS.** Lathe doesn't promise numbers. Benchmark recording isn't built yet, so measure with your own tool (for example PresentMon) before and after a change.

## Run it from source

```bash
npm install
npm run dev          # browser preview at http://localhost:1420 (sample data)
npm run tauri dev    # desktop window (needs Rust and the Tauri prerequisites)
```

Checks, all run in CI on every push:

```bash
npm run build           # type-check and build
npm test                # component tests
npm run check:style     # source and computed-style audit against style.md
npm run screenshots     # Playwright: every screen at 1440x900 and 1280x720
npm run storybook       # component catalogue at http://localhost:6006
```

## Project layout

```
src/theme.ts         every visual token (the only place the look changes)
src/screens/         the screens
src/components/      shared components, each with a story and a test
src/lib/api.ts       the typed API: real Tauri commands in the app, sample data in a browser
crates/pcopti-core   pure logic: tweaks, scan rules, radar, updates (tested on any OS)
crates/pcopti-win    Windows-only code: registry, restore points, Wi-Fi, updater
crates/pcopti-ai     the optional Claude step
src-tauri/           Tauri 2 shell
docs/                guides, the project site and design notes
```

The look is governed by [`style.md`](style.md): stock Mantine components, one theme file, yellow `#facc15` on near-black, one primary button per screen, short copy.

## Documentation

- [Full scan](docs/guide/scan.md)
- [Benchmarks and "Did it help?"](docs/guide/benchmarks.md)
- [WiFi radar](docs/guide/radar.md)
- [Undo and restore points](docs/guide/undo-and-restore.md)
- [What Lathe never does](docs/guide/what-lathe-never-does.md)
- [Special projects](docs/guide/special-projects.md)
- [Glossary](docs/guide/glossary.md)
- [FAQ](docs/guide/faq.md)
- [How updates work](docs/updates.md)
- [Layout spec](docs/layout-spec.md)

## License

MIT, see [LICENSE](LICENSE). The app changes Windows settings on your PC: read what it will change before you apply anything, and use the restore point and undo it offers.
