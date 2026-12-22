# Benchmarks and "Did it help?"

**Benchmarks** is meant to record short frame-time runs of a game and compare them with a baseline: average FPS, 1% and 0.1% lows, stutters and latency, with a frame-time graph. Lathe makes no promise of more frames.

> **Today Lathe can't capture frame rates**, so the screen says "No benchmark runs yet" and has nothing to show. It will fill in once frame capture (planned with PresentMon) is added. Until then, treat everything below as how it will work, and measure with your own tool.

## Did it help? (next release, not in 0.8.5)

After you turn tweaks on or off, Benchmarks compares the runs before and after and says whether the difference is bigger than normal run-to-run noise. Each change set gets one answer:

- **Better** or **Worse**: the average and 1% low moved by more than the noise measured on your own runs.
- **No measurable change**: the movement is within noise. You can revert the tweak from the log.
- **Mixed**: one number rose and another fell by more than noise.
- **Needs a repeat**: one run on each side can't tell a real change from noise. Record each setup twice, then compare. **Record again** starts a run.

If several tweaks changed together, it says it cannot tell which one did it.

## Getting a result you can trust

A few percent is normal between runs of the same game. Use the same spot, the same settings and a quiet PC (nothing else running). Record at least two runs before and two after a change.

## What is preview

The comparison is tested on invented numbers. In the browser preview it shows sample runs labelled as such; the desktop app shows none.
