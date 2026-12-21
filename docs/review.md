# PC-Opti UI review (v0.3)

## Where it delivers value

- **A trustworthy change model.** Every registry or service edit is shown as an exact before/after list, a restore point is on by default, every change lands in a timestamped log, and each log entry can be reverted. That's the part most "optimizer" apps get wrong.
- **Live, readable telemetry.** One seamed panel answers "how hot, how busy, how fast" at a glance, with a minute of history.
- **Per-game scope.** Game profiles keep aggressive settings (power plan, priority, NVIDIA driver settings) limited to the time a game is running.
- **A calm, consistent interface.** One typeface, ruled tables, one primary action per screen, no ornament but registration marks. It reads like a tool, not an ad.
- **Hardware awareness.** Features that can't work on this PC (X3D pinning on a single-CCD CPU) are greyed out with the reason.

## Where it falls short

1. **No "measure first".** The PowerShell version's core value was finding real problems (60 Hz monitor, XMP off, old driver, single-channel RAM, Resizable BAR) before tweaking. The new UI has no health check at all, so the user is asked to flip switches without knowing what's actually wrong.
2. **No proof.** There's nowhere to benchmark a game, compare against a baseline, or A/B test a tweak, so the "system score" and every tweak are unverified claims.
3. **The score is a dead end.** It shows 86/100 and one sentence, but you can't see what makes up the score or jump to the fix.
4. **Optimizations is all-or-nothing per row.** You can't see the exact registry values until the dialog, can't revert an applied tweak from the table (its switch is just disabled), can't search, and there's no "select recommended".
5. **No feedback after acting.** After Apply, the dialog closes and statuses change, but nothing says what happened or links to the log.
6. **Everything is mock.** `api.ts` never calls Tauri, so there's no path for the Rust side to plug in incrementally.

## What else would make it more fleshed out

- A **Health** screen: findings by area with severity, detail and a fix (automatic where possible, "Restart into BIOS" for BIOS-only items).
- A **Benchmarks** screen: runs per game with average FPS, 1% lows, stutters and latency, deltas against a baseline, a 1px frame-time graph, and a "Record benchmark" action.
- **Score breakdown** on Overview linking into Health.
- **Optimizations upgrades:** search, "Select recommended", an expandable row showing the exact changes, and a Revert action on applied rows.
- An **activity line** in the top bar showing the last action, with a link to the log.
- A **Tauri invoke path** in `api.ts` so real commands can replace mocks one by one.
- Later: fan control and curves, network check, upscaler updater, Claude diagnosis (all existed in the PowerShell version and need Rust back-ends).

## Iteration 1 scope

Everything in "What else" except the "Later" line, which needs real back-ends.
