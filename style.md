# PC-Opti style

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
| Font | IBM Plex Sans, used everywhere; numbers use tabular figures |
| Text sizes | 12 / 13 / 14 / 16 / 20; headings 22 (h1), 17 (h2), 15 (h3), weight 600 |
| Page / surface / hover / border | `dark.7` #0E1115 / `dark.6` #161A20 / `dark.5` #1E242B / `dark.4` #2B323B |
| Text / dimmed | `dark.0` #E6E9ED / `dark.2` #8E97A3 |
| Accent | `cyan.5` #2DD4E6: data lines and the one primary action |
| States | green = good, yellow = worth attention, red = problem or destructive |
| Radius | 2 / 4 / 6 / 8 / 12, default 4. Over 8 only for pills and circles |
| Spacing | 8 / 12 / 16 / 24 / 40 |

## 3. Layout

- Every screen opens with a `PageHeader`: the title, one dimmed line of context, and the screen's actions on the right.
- At most **one filled (primary) button per screen**. Everything else is `default`, `subtle` or an `Anchor`.
- Each screen shows its **3–5 most important numbers**. Everything else goes behind an expanding row, a `Collapse` link, a tooltip, or another screen that you reach by clicking the number it relates to.
- Hierarchy comes from size, weight and space, not containers. No cards or boxes around sections. Use table row borders and `Divider` only where they separate things you act on.
- Content is capped at 1100px wide (720px for Settings).

## 4. Writing

- One short line per item at most. Longer explanations go in a tooltip, popover or the expanded detail.
- Use sentence case everywhere. **No eyebrows**: no small, uppercase or letter-spaced labels above headings or numbers.
- A number comes first and its plain label goes under it (`Metric`).
- Low risk is the norm and gets no label. Only medium and high risk get a badge.

## 5. Never

- Gradients, glows or glass effects.
- Shadows on anything except overlays (modals, popovers, menus, notifications, chart tooltips).
- Emoji, or an icon on every label.
- "Welcome back" copy or other filler.
- Rows of identical stat cards.
- Large rounded corners on everything.
- Gradient text.
- Decorative animation.

## 6. Safety rule (unchanged)

Anything that writes to the registry, a service or the boot opens `ChangeDialog`. The dialog lists every change (area, setting, now, after) and has **"Create restore point first"** checked by default. Every change is logged and can be reverted.

## 7. Shared components

| Component | Use |
|---|---|
| `PageHeader` | Title, context line, actions |
| `Metric` | A number, then its label, with an optional diff against a baseline (built on `Stat`) |
| `TrendChart` | A quiet line chart: thin lines, horizontal grid, no dots, no animation |
| `ChangeList` | The exact settings an action touches; long registry paths shorten, and the full path shows on hover |
| `ChangeDialog` | Confirmation for anything that writes |
| `SettingRow` | A label, an optional hint, and a control |
| `SeverityBadge`, `RiskBadge` | Plain-word status |

Each component has a Storybook story (`npm run storybook`) and a test that renders that story (`npm test`).

## 8. Checks

`npm run check:style` checks the running app for every rule above that a script can measure. The process for any new screen: build it, take screenshots (`npm run screenshots`), ask "what can go?", cut, and repeat until nothing comes out.
