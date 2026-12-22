# Lathe

_Formerly PC-Opti. The installer file, install folder and repository keep the old name for now so existing installs keep updating._

A Windows gaming PC optimizer for an NVIDIA GPU + AMD CPU rig. Desktop app built with **Tauri 2 + React + TypeScript + Vite + [Mantine](https://mantine.dev)**, themed in `src/theme.ts` and governed by [`style.md`](style.md).

> Status: preview. v0.7.0 adds a read-only full PC scan (Health check) with an optional Claude explanation; it reports problems and applies no fixes yet. Everything else below still describes the app.
>
> UI preview. Every system call goes through a typed mock API (`src/lib/api.ts`) with realistic data, so the whole app runs in a browser. Rust wiring (registry, services, power plans, NVAPI, sensors) comes next, behind the same API.

## Screens

| | |
|---|---|
| **Overview** | Live CPU/GPU temperature, load and clocks, a 60-second 1px temperature graph, memory, power plan, drivers and a system score, in one seamed telemetry panel. |
| **Optimizations** | Ruled table of tweaks grouped by Power, GPU / NVIDIA, CPU / AMD, Network, Windows services and Visual effects, with what each changes, risk, status and a switch. One primary action: **Apply selected**. Anything that edits the registry or a service opens a dialog listing the exact changes, with **Create restore point first** checked. |
| **Game profiles** | Detected games, each with the tweaks applied only while that game runs (session, NVIDIA, CPU). |
| **Restore & log** | Restore points, and a timestamped log of every registry/setting change with a revert action. |
| **Settings** | Start with Windows, restore-point default, telemetry refresh, temperature unit, game watcher, automatic updates and the update check, Claude API key. |

Screenshots of every screen at 1440x900 and 1280x720 are in [`screenshots/`](screenshots).

## Run it

```bash
npm install
npm run dev          # browser preview at http://localhost:1420
npm run tauri dev    # desktop window (needs Rust and the Tauri prerequisites)
```

## Design rules

[`style.md`](style.md) is the source of truth: stock Mantine components, one theme file, the few most important numbers per screen with details on click, no eyebrows or boxes, short copy, one primary button per screen. The layout is specified in [`docs/layout-spec.md`](docs/layout-spec.md).

Checks:

```bash
npm run screenshots     # Playwright (system Chrome): every screen at both sizes into screenshots/
npm run check:style     # source + computed-style audit: library-only, CSS budget, eyebrows,
                        # shadows, gradients, radius, primaries, tabular numbers
npm test                # component tests (each renders its Storybook story)
npm run storybook       # component catalogue at http://localhost:6006
```

CI runs the type-check, build, tests and style audit on every push.

## Project layout

```
src/theme.ts         every visual token (the only place the look changes)
src/components/      PageHeader, Metric, TrendChart, ChangeList, ChangeDialog, SettingRow, Severity
                     (each with a .stories.tsx and a .test.tsx)
src/screens/         the seven screens
src/lib/api.ts       typed mock API (swap for Tauri commands)
.storybook/          Storybook with the app theme
src-tauri/           Tauri 2 shell
```

## What's new (next release)

- **Automatic updates.** Lathe checks GitHub for a newer release at every start, downloads the installer, checks it, installs it silently and restarts itself, with no prompts. Turn it off with **Settings > Install updates automatically**; **Check now** is there too. How it works and what it trusts: [`docs/updates.md`](docs/updates.md).
- **Release notes after an update.** The first time you open a new version, a window shows that release's notes from GitHub.

## What's new in 0.5

- **Rebuilt on Mantine.** Every screen uses stock Mantine components (with `@mantine/charts` and `@mantine/notifications`). The look is set in one theme file, `src/theme.ts`. The hand-styled shadcn/Tailwind layer is gone.
- **Less on screen.** Each screen shows its few most important numbers; details open on click. No eyebrows, no boxes, short copy.
- **Standards.** `style.md` sets the rules. Shared components have Storybook stories (`npm run storybook`) and tests (`npm test`). `npm run check:style` checks the running app for slop tells.
- Health check fixes several findings in one step; settings save automatically.

## What's new in 0.4

- **Health check:** finds what's actually holding the PC back (refresh rate, Resizable BAR, drivers, RAM speed, game drive, startup load) and fixes it, after showing the exact changes. BIOS-only fixes get the steps and a "Restart into BIOS" option.
- **Benchmarks:** record 60 s PresentMon runs per game and compare average FPS, 1% and 0.1% lows, stutters and latency against a baseline, with a frame-time graph.
- **Score breakdown:** the Overview score is split into factors; any factor short of full marks opens the finding behind it.
- **Optimizations:** search (names and registry keys), "Select recommended", an inline list of exact changes per row, and Revert on applied rows.
- **Activity line:** the top bar confirms every action, with a link to the log.

See `docs/review.md` for the review that drove these changes.

## License

MIT, see [LICENSE](LICENSE). The app changes Windows settings on your PC: read what it will change before you apply anything, and use the restore point and undo it offers.
