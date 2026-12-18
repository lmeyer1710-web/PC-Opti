# Layout spec (0.5, Mantine)

The shell is a Mantine `AppShell` with a 216px navbar: the app name, seven `NavLink`s, and the version plus a "Mock data" badge at the bottom. Main padding is `xl`. The topbar was removed. Action confirmations appear as notifications in the bottom-right corner, each with a link to the record.

| Screen | Primary action | Shown | Behind a click |
|---|---|---|---|
| Overview | Fix the biggest gain (opens the finding) | Score; biggest gain; CPU/GPU temperature and load; 60 s temperature chart | Where points are lost; clocks, memory, power plan, drivers |
| Health check | Fix N automatically | Open findings: name, one-line detail, severity, action | BIOS steps (restart into BIOS); how-to popover; checks that passed |
| Optimizations | Apply N selected | Grouped rows: checkbox, name, risk if not low, Applied + Revert | Summary and exact changes (row expands); filters and search; unavailable items as one footnote |
| Benchmarks | Record a run | Average FPS, 1% low and stutters vs baseline; frame-time chart; runs table | Active tweaks (tooltip on run name); other games (select) |
| Game profiles | Save profile | Game list; on/off switch; three groups of switches | – |
| Restore & log | Create restore point | Changes table with Revert; restore points tab | Full registry path (hover); restore confirmation |
| Settings | – (saves automatically) | Six setting rows | – |
