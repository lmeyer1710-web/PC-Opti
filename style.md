# Lathe style

The UI is built from **stock Mantine components**. This file sets the rules for using them.
`src/theme.ts` holds every token, and those token values are the only thing that changes the look.

## 1. Library first

- If Mantine has a component for something, use that component. No hand-built `div`/`span`/`button`/`table`/`input` in screens.
- Don't copy or fork component source code. Change appearance only through `theme.ts`: tokens, `defaultProps`, `styles`.
- Custom CSS is capped at one global file of 5 lines or fewer (currently 1: tabular figures). Inline `style` props are capped at 4.
- Charts use `@mantine/charts` through `TrendChart`. Messages use `@mantine/notifications`.

## 2. Tokens (`src/theme.ts`)

| Token | Value |
|---|---|
| Font | IBM Plex Sans everywhere. JetBrains Mono bold only for the Lathe wordmark and large numbers (`Metric`); numbers use tabular figures |
| Text sizes | 12 / 13 / 14 / 16 / 20; headings 22 (h1), 17 (h2), 15 (h3), weight 600 |
| Page / surface / hover / border | `dark.7` #0E1115 / `dark.6` #161A20 / `dark.5` #1E242B / `dark.4` #2B323B |
| Text / dimmed | `dark.0` #E6E9ED / `dark.2` #8E97A3 |
| Accent | `lathe.5` #FACC15 (Lathe yellow): data lines, active navigation and the one primary action. Never a warning colour |
| States | green = good, orange = worth attention, red = problem or destructive |
| Radius | 2 / 4 / 6 / 8 / 12, default 4. Over 8 only for pills and circles |
| Spacing | 8 / 12 / 16 / 24 / 40 |

## 3. Layout

- Every screen opens with a `PageHeader`: the title, one dimmed line of context, and the screen's actions on the right.
- At most **one filled (primary) button per screen**. Everything else is `default`, `subtle` or an `Anchor`.
- Each screen shows its **3–5 most important numbers**. Everything else goes behind an expanding row, a `Collapse` link, a tooltip, or another screen that you reach by clicking the number it relates to.
- Hierarchy comes from size, weight and space, not containers. No cards or boxes around sections. Use table row borders and `Divider` only where they separate things you act on.
- Navigation is grouped by job with a divider between groups: check, tune, measure, then the app itself. No group labels.
- A screen with a long list that needs selecting shows its primary action in a bar fixed to the bottom once something is selected, so it is never scrolled away. That bar then holds the screen's one primary button.
- Dates are written one way: `18 Dec` or `18 Dec, 02:10` (`src/lib/format.ts`).
- Settings are grouped under plain headings (Scanning, Updates, This PC). A control that does nothing yet is shown off and disabled with a line saying so, never on.
- Content is capped at 1100px wide (720px for Settings).

## 4. Writing

- One short line per item at most. Longer explanations go in a tooltip, popover or the expanded detail.
- Use sentence case everywhere. **No eyebrows**: no small, uppercase or letter-spaced labels above headings or numbers.
- A number comes first and its plain label goes under it (`Metric`).
- A list of things to choose shows a one-line description under each name, and applied items show a check mark in place of the checkbox. A log shows the plain name of what changed, with the raw path on hover.
- Low risk is the norm and gets no label. Only medium and high risk get a badge.

## 5. Never

- Gradients, glows or glass effects.
- Shadows on anything except overlays (modals, popovers, menus, notifications, chart tooltips).
- Emoji, or an icon on every label.
- "Welcome back" copy or other filler.
- Rows of identical stat cards.
- Large rounded corners on everything.
- Gradient text.
- Animation that delays a result, blocks a click, or runs when Windows asks for reduced motion.

## 5b. Motion

Lathe is meant to feel polished and quick. Motion is built from Mantine's `Transition` (through `Reveal`) and small hooks, never from custom keyframes.

- Only opacity, position and scale change, so nothing reflows and the GPU does the work. No blurs over the whole window.
- Motion never delays a result or blocks a click. A list's stagger is at most a quarter of a second in all.
- Everything stops when Windows asks for reduced motion, or when Settings > Animations is off (`useMotion`). With motion off the content simply appears.
- The sticky Apply bar never animates, so its button is where the person expects it.
- Tests run with animations off and never wait on timing.

## 6. Safety rule (unchanged)

Anything that writes to the registry, a service or the boot opens `ChangeDialog`. The dialog lists every change (area, setting, now, after) and has **"Create restore point first"** checked by default. Every change is logged and can be reverted.

**Exception: automatic fixes.** A fix may apply without `ChangeDialog` only when all of these hold:

- The Settings row "Automatic fixes" is "Fix automatically" or "Fix and tell me after". The default is "Fix automatically"; the other levels are "Ask first" and "Off".
- A rule found it against a documented right value. Nothing found only by Claude is ever applied automatically.
- It meets every condition in section 9 of the scanner plan (`holistic-pc-scanner.md`): facts read in this scan, a level 1 fix, no weakening of security, not managed by policy, not undone by the person before, no game running, no pending restart, a readable undo log, and no drive errors.
- Lathe first creates the restore point and saves the undo record. If either fails, nothing is applied.

Each automatic fix then appears on Health check under "Fixed automatically" with its old value, new value and **Undo**, and in Restore & log. Undoing one adds that setting to the "leaves alone" list, so it is never fixed automatically again. The wording says the setting was wrong, never that it caused a crash or drop.

## 7. Shared components

| Component | Use |
|---|---|
| `PageHeader` | Title, context line, actions |
| `Metric` | A number, then its label, with an optional diff against a baseline (built on `Stat`) |
| `TrendChart` | A quiet line chart: thin lines, horizontal grid, no dots, no animation |
| `Reveal` | Fades its content in (opacity and position only). Renders at once when animations are off |
| `RadarDisplay` | The WiFi radar dial (SVG). Sweep, glow and ripples use opacity and position only, driven by `useMotion`; with animations off it is a still picture |
| `ChangeList` | The exact settings an action touches; long registry paths shorten, and the full path shows on hover |
| `ChangeDialog` | Confirmation for anything that writes |
| `RowAction` | The one look for an action at the end of a table row: a small bordered button, red-tinted only for restoring the whole system |
| `SettingRow` | A label, an optional hint, and a control |
| `SeverityBadge`, `RiskBadge` | Plain-word status |
| `FindingBadge`, `OpinionBadge`, `VerdictBadge` | Scan states. A rule finding has a filled dot; Claude's opinion is outlined with no dot |
| `ScanOptions`, `ScanProgress`, `ScanResults`, `ScanRow` | The full scan on Health check: before, during and after |
| `ClaudePreview`, `StepsDialog` | The exact text sent to Claude; manual steps for what Lathe won't change itself |

Each component has a Storybook story (`npm run storybook`) and a test that renders that story (`npm test`).

## 8. Checks

`npm run check:style` checks the running app for every rule above that a script can measure. The process for any new screen: build it, take screenshots (`npm run screenshots`), ask "what can go?", cut, and repeat until nothing comes out.
