# PC-Opti style

An instrument, not a website. Dark, flat, ruled. Information is separated by 1px seams, never by floating cards, shadows or rounded corners. This file overrides every library default.

## Typeface

- **One typeface: IBM Plex Sans** (self-hosted via `@fontsource/ibm-plex-sans`, weights 400, 500, 600). No second family, no monospace, no system fallback stack other than `sans-serif`.
- **Every number is tabular**: `font-variant-numeric: tabular-nums` is set on `html`, so metrics, times, versions and percentages never jitter.
- Labels (panel captions, column headers, group rows) are 11px, weight 500, uppercase, letter-spacing 0.08em, muted colour.

| Token | Size / line height | Weight | Use |
|---|---|---|---|
| `--text-micro` | 11px / 16px | 500, uppercase, +0.08em | Captions, column headers, units on dense rows |
| `--text-body` | 13px / 20px | 400 | Table cells, body, buttons, inputs |
| `--text-title` | 15px / 20px | 600 | Screen title in the top bar, dialog title |
| `--text-metric` | 28px / 32px | 500 | Telemetry values |
| `--text-score` | 48px / 48px | 500 | System score |

## Colour

Dark only. Colour carries meaning; nothing is decorative.

| Token | Value | Use |
|---|---|---|
| `--bg` | `#0A0C0F` | App background |
| `--panel` | `#0E1115` | Panel and table fill |
| `--panel-raised` | `#13171C` | Hovered rows, selected list item, dialog body |
| `--seam` | `#1F252D` | All 1px rules, seams and frames |
| `--seam-strong` | `#2C343E` | Input and switch outlines, registration marks |
| `--fg` | `#E4E7EB` | Primary text |
| `--fg-muted` | `#8B949F` | Secondary text, labels |
| `--fg-dim` | `#5A636E` | Disabled text, axis ticks |
| `--cyan` | `#2DD4E6` | Live data: graph lines, active values, "Applied" status, switch on-state |
| `--violet` | `#8B5CF6` | Keyboard focus only |
| `--risk-low` | `#4ADE80` | Low risk |
| `--risk-medium` | `#F5B83D` | Medium risk |
| `--risk-high` | `#F26D6D` | High risk, destructive actions |
| `--primary-bg` | `#E4E7EB` | The one primary button per screen |
| `--primary-fg` | `#0A0C0F` | Text on the primary button |

Banned: zinc, slate, gray, neutral, stone Tailwind palettes and any colour not in this table.

## Shape

- **Radius: 0px everywhere.** Only true circles (status dots, switch thumbs) are round, and they use `border-radius: 9999px` explicitly.
- **Shadows: none.** No `box-shadow` except the focus outline below, which is drawn with `outline`.
- **Borders: 1px solid `--seam`.** Adjacent regions share a seam; there are no gaps between panels.

## Spacing

4px base. Allowed steps: 4, 8, 12, 16, 24, 32, 48. Table rows are 36px tall; inputs and buttons are 32px tall; the top bar is 48px; the sidebar is 224px wide.

## Focus

Every focusable element shows `outline: 2px solid var(--violet); outline-offset: 2px` on `:focus-visible`. Never removed, never replaced by a ring utility or a box-shadow.

## Controls

- **Primary button**: `--primary-bg` fill, `--primary-fg` text, one per screen.
- **Secondary button**: transparent, 1px `--seam-strong` border, `--fg` text; hover `--panel-raised`.
- **Ghost button**: no border, `--fg-muted` text; hover `--fg`.
- **Destructive**: secondary shape with `--risk-high` text.
- **Switch**: 28x16 track, 1px `--seam-strong` outline, square track (0 radius), round 10px thumb; on-state thumb and outline `--cyan`.
- **Checkbox**: 14px square, 1px `--seam-strong`; checked fill `--cyan` with a dark tick.
- **Input**: 32px, transparent fill, 1px `--seam-strong`, no inner shadow.
- **Progress**: 2px track `--seam`, fill `--cyan`.
- **Tooltip**: `--panel-raised` fill, 1px `--seam-strong`, 12px text, no arrow.

## Data

- Graphs: 1px lines, `--cyan` for the primary series, `--fg-muted` 1px dashed for the secondary; no fills, no gradients, no dots; gridlines 1px `--seam`.
- Risk is always label + colour: a 6px round dot in the risk colour followed by the word (Low, Medium, High).
- Status: Applied (`--cyan`), Not applied (`--fg-muted`), Not available (`--fg-dim`, with a tooltip saying why).

## Registration marks

Major panels carry 8px L-shaped corner ticks in `--seam-strong`, sitting 4px outside each corner, like print registration marks. They are the only ornament.

## Motion

120ms ease-out for state changes (switches, hover). No entrance animations, no spinners longer than needed, no bouncing.
