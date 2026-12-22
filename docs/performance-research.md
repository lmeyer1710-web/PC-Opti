# Performance research, December 2026

What else could make a Windows gaming PC faster, checked against tests and vendor docs.
Each measure is sorted by what it does on a real machine, not by how often it's repeated online.

## Built in this round

| Measure | Where | Why it's in |
|---|---|---|
| Game Mode on | Optimizations (registry, revertable) | Built into Windows. AMD's 3D V-Cache driver relies on it to keep games on the cache die of dual-die X3D chips. |
| Optimizations for windowed games | Optimizations (registry, revertable) | Microsoft documents lower frame latency for DX10/11 games in borderless windows; required for Auto HDR. Only the `SwapEffectUpgradeEnable` pair changes, other DirectX settings in the same string are kept. |
| Multiplane overlay off | Optimizations (registry, revertable, not recommended) | NVIDIA's own support fix for flicker and stutter on some driver and monitor combinations. Off by default: MPO saves power and most flicker is fixed by drivers. |
| Memory Integrity check | Health check | Windows turns Memory Integrity (HVCI) on by default from the 13 October 2026 update. Tom's Hardware measured about 5% average FPS loss (up to 10% in some games, even on an RTX 4090). Shown as information with the trade-off; PC-Opti doesn't switch off a security feature by itself. |
| 3D V-Cache scheduling check | Health check | On dual-die X3D chips (7900X3D, 7950X3D, 9900X3D, 9950X3D) games must run on the die with the cache. That depends on AMD's 3D V-Cache Performance Optimizer service, Game Mode, and the Balanced power plan. Flags a missing service or a non-Balanced plan. |
| GPU interrupt mode check | Health check | Flags a GPU forced to line-based interrupts (audio crackle, stutter). Modern NVIDIA and AMD drivers use MSI by default, so this only warns on an explicit override. |

## Changed advice

- **Ultimate Performance plan on dual-die X3D.** AMD's core parking is designed around Balanced. The sample "Ultimate Performance" tweak should not be recommended on those chips; the health check now says so.

## Considered and left out

| Measure | Why not |
|---|---|
| Forcing MSI mode on every device | Modern drivers already use MSI; forcing it on devices that don't support it can stop them working. Checked, not changed. |
| Disabling fullscreen optimizations globally | No measurable gain in recent tests; breaks Auto HDR and windowed flip. |
| "FPS unlocker" registry keys, debloat scripts, deleting services | No measurable gain; risk of breaking Windows Update, Store or anti-cheat. |
| Disabling Defender or Windows Update | Not something PC-Opti will do. |
| NVIDIA driver settings (low latency, power mode) | Needs NVAPI; planned for a later version. Reflex in-game is the better option when a game has it. |

## Still to do

- Real power-plan switching (powercfg) with the same undo journal.
- Read Resizable BAR state from the NVIDIA driver.
- Per-game benchmarks on the user's PC to confirm each measure there.
