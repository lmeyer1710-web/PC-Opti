# PC-Opti layout spec

All values come from `style.md`. Units are CSS pixels at 1x.

## App frame

- **Two rails.** A fixed left sidebar (224px) and a content column that fills the rest. They are separated by a single 1px `--seam` vertical rule that runs the full window height.
- **Top bar**, 48px tall, spans the content column only. It holds the screen title (`--text-title`) on the left and, on the right, the machine summary (CPU, GPU, Windows; `--text-body`, `--fg-muted`) and a "Mock data" label (`--text-micro`, `--risk-medium`). A 1px `--seam` rule closes it at the bottom.
- **Sidebar**: product name "PC-OPTI" as `--text-micro` at the top (48px row, aligned with the top bar, closed by the same horizontal seam so the rule runs edge to edge). Below it, five nav items, 36px tall, `--text-body`, 16px left padding. The active item gets `--panel-raised` fill, `--fg` text and a 2px `--cyan` bar on its left edge; inactive items are `--fg-muted`. At the bottom: a 1px seam, then the build/version line in `--text-micro`.
- **Content area**: 24px padding on all sides. Inside it, panels are placed on a 12-column grid with **0 gutter**; neighbouring panels share their 1px seam instead of leaving gaps.
- **Registration marks**: 8px L-ticks in `--seam-strong`, 4px outside each corner of every top-level panel (the telemetry panel, each table frame, the profile panes, the settings frame). Nowhere else.

## 1. Overview

One seamed telemetry panel, full width, three bands stacked inside one 1px frame:

1. **Readout band** (6 cells, equal width, 1px vertical seams): CPU temp, CPU load, CPU clock, GPU temp, GPU load, GPU clock. Each cell: caption (`--text-micro`) top-left at 12px/16px padding; value (`--text-metric`, tabular) below; unit (`--text-body`, `--fg-muted`) beside the value. Values that are live render in `--fg`; the cell's current value also drives the graph.
2. **Graph band**, 220px tall at 1440x900 (180px at 1280x720), full width: 60 seconds of CPU temp (1px `--cyan`) and GPU temp (1px dashed `--fg-muted`). Horizontal gridlines every 10 °C in `--seam`; y-axis labels `--text-micro` in `--fg-dim` on the left inside the band; legend top-right in `--text-micro`.
3. **System band** (4 cells, 1px seams): Memory (used / total GB, speed, 2px progress bar), Power plan (name + "Ultimate Performance active" state), Drivers (GPU driver version, chipset), System score (`--text-score`, out of 100, caption "System score", one-line reason in `--fg-muted`).

No cards, no grid of boxes with gaps: every cell shares seams with its neighbours.

## 2. Optimizations

- **Action row** (no panel), 32px: on the left a count "3 selected · 2 need a restore point" (`--text-body`, `--fg-muted`); on the right the screen's only primary button, **Apply selected**. A ghost "Clear selection" sits left of it.
- **Ruled table**, full width, inside one framed panel with registration marks. Header row 36px, `--text-micro` captions on `--panel`. Columns: Name 26%, What it changes 38%, Risk 12%, Status 14%, Switch 10% (right-aligned).
- **Category group rows** (Power, GPU / NVIDIA, CPU / AMD, Network, Windows services, Visual effects): 36px, `--text-micro` caption + item count, `--panel-raised` fill, 1px seams above and below.
- **Item rows**: 36px min height, 1px `--seam` between rows, no zebra striping. Name in `--fg`; "What it changes" in `--fg-muted`; risk as dot + word; status as coloured word. Rows that don't apply to this PC are `--fg-dim` with the switch disabled and a tooltip on the status.
- **Apply dialog**: centred, 560px wide, 1px `--seam-strong` frame, no shadow, scrim `#0A0C0F` at 70%. Title (`--text-title`), the exact list of changes as a ruled list (setting path in `--fg`, `old → new` in `--fg-muted`, tabular), a checkbox "Create restore point first" (checked), progress bar while applying, footer with secondary "Cancel" and primary "Apply 3 changes".

## 3. Game profiles

Two panes inside one framed panel, sharing a vertical seam:

- **Left pane, 320px**: header row "Detected games" (`--text-micro`), then a list of games, 52px rows: name (`--fg`), store + last played (`--text-micro`, `--fg-muted`). Selected row: `--panel-raised` with a 2px `--cyan` left bar. Profiles that are active show a cyan dot.
- **Right pane**: header row with the game name (`--text-title`) and the screen's only primary button, **Save profile**. Below, tabs (Session tweaks / NVIDIA / CPU) drawn as text tabs with a 2px `--cyan` underline on the active tab and a 1px seam under the tab row. Each tab is a ruled list of switches: label, one-line description, switch on the right.

## 4. Restore & log

- Tabs: **Restore points** / **Change log**, same tab style as above.
- Restore points: action row with primary **Create restore point**; ruled table: Created (tabular date-time), Description, Type, Size, and a secondary **Restore** button per row (opens a confirm dialog).
- Change log: ruled table: Time (tabular), Area, Setting (path), Change (`old → new`), and a ghost **Revert** per row (opens the same exact-change dialog). No primary button on this tab.

## 5. Settings

One framed panel, max width 720px, ruled rows (52px): label + helper text on the left, control on the right. Rows: Start with Windows (switch), Create a restore point before every change (switch, on), Telemetry refresh interval (input, ms), Temperature unit (tabs: °C / °F), Game watcher (switch), Claude API key (password input). Footer row with the screen's only primary button **Save settings**.

## Type sizes per element

| Element | Token |
|---|---|
| Sidebar product name, captions, column headers, group rows, units on dense rows | `--text-micro` 11px |
| Nav items, table cells, buttons, inputs, body | `--text-body` 13px |
| Screen title, dialog title, game name | `--text-title` 15px |
| Telemetry values | `--text-metric` 28px |
| System score | `--text-score` 48px |

## 0.4 additions

- Nav: 01 Overview, 02 Health check, 03 Optimizations, 04 Benchmarks, 05 Game profiles, 06 Restore & log, 07 Settings.
- **Health check:** band of severity counts (dot + caption + title number), "Checked hh:mm:ss", flush primary "Run health check". Table grouped by area: Check, Result, Details, How to fix, Action (Fix = secondary; BIOS steps = ghost; "By you" = dim text).
- **Benchmarks:** band of game tabs (seamed cells, cyan bar), run count, flush primary "Record benchmark". Five readouts with deltas vs baseline (green better, red worse; lower is better for stutters and latency). 200px frame-time graph, selected run cyan, baseline dashed. Ruled runs table; row click selects.
- **Overview:** score breakdown band below the system band, seven seamed cells, short factors in amber and clickable.
- **Optimizations:** band gains search input and ghost "Select recommended · n". "+"/"−" expands a row into a seam-topped four-column change list. Applied rows show ghost "Revert" (opens the change dialog with from/to swapped).
- **Top bar:** activity cell after the title cell: time (dim), text, cyan "View log" link.
