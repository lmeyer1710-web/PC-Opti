# PC-Opti

A Windows gaming PC optimizer for an NVIDIA GPU + AMD CPU rig. Desktop app built with **Tauri 2 + React + TypeScript + Vite + Tailwind v4**, using shadcn/ui components restyled to [`style.md`](style.md).

> Status: UI preview. Every system call goes through a typed mock API (`src/lib/api.ts`) with realistic data, so the whole app runs in a browser. Rust wiring (registry, services, power plans, NVAPI, sensors) comes next, behind the same API.

## Screens

| | |
|---|---|
| **Overview** | Live CPU/GPU temperature, load and clocks, a 60-second 1px temperature graph, memory, power plan, drivers and a system score, in one seamed telemetry panel. |
| **Optimizations** | Ruled table of tweaks grouped by Power, GPU / NVIDIA, CPU / AMD, Network, Windows services and Visual effects, with what each changes, risk, status and a switch. One primary action: **Apply selected**. Anything that edits the registry or a service opens a dialog listing the exact changes, with **Create restore point first** checked. |
| **Game profiles** | Detected games, each with the tweaks applied only while that game runs (session, NVIDIA, CPU). |
| **Restore & log** | Restore points, and a timestamped log of every registry/setting change with a revert action. |
| **Settings** | Start with Windows, restore-point default, telemetry refresh, temperature unit, game watcher, Claude API key. |

Screenshots of every screen at 1440x900 and 1280x720 are in [`screenshots/`](screenshots).

## Run it

```bash
npm install
npm run dev          # browser preview at http://localhost:1420
npm run tauri dev    # desktop window (needs Rust and the Tauri prerequisites)
```

## Design rules

[`style.md`](style.md) is the source of truth: one typeface (IBM Plex Sans), tabular numbers everywhere, 0px radius except true circles, no shadows, 1px seams instead of cards, cyan for live data, violet for keyboard focus, one primary button per screen. The layout is specified in [`docs/layout-spec.md`](docs/layout-spec.md).

Checks:

```bash
npm run screenshots     # Playwright (system Chrome): every screen at both sizes into screenshots/
npm run check:style     # computed-style audit: typeface, radius, shadows, card grids,
                        # primary buttons, tabular numbers, violet focus
```

CI runs the type-check, build and style audit on every push.

## Project layout

```
src/components/ui/   shadcn/ui components (button, input, card, sidebar, dialog, switch,
                     table, tabs, tooltip, progress, checkbox), restyled to style.md
src/components/      ChangeDialog, LineGraph, Risk/Status, RuledFill
src/screens/         the five screens
src/lib/api.ts       typed mock API (swap for Tauri commands)
src-tauri/           Tauri 2 shell
```

## What's new in 0.4

- **Health check:** finds what's actually holding the PC back (refresh rate, Resizable BAR, drivers, RAM speed, game drive, startup load) and fixes it, after showing the exact changes. BIOS-only fixes get the steps and a "Restart into BIOS" option.
- **Benchmarks:** record 60 s PresentMon runs per game and compare average FPS, 1% and 0.1% lows, stutters and latency against a baseline, with a frame-time graph.
- **Score breakdown:** the Overview score is split into factors; any factor short of full marks opens the finding behind it.
- **Optimizations:** search (names and registry keys), "Select recommended", an inline list of exact changes per row, and Revert on applied rows.
- **Activity line:** the top bar confirms every action, with a link to the log.

See `docs/review.md` for the review that drove these changes.
