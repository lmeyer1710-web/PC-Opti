# Benchmarks and "Did it help?"

**Benchmarks** records short frame-time runs of a game and compares them with a baseline: average FPS, 1% and 0.1% lows, stutters and latency, with a frame-time graph. Lathe makes no promise of more frames. It shows what your runs measured.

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

The comparison is tested on invented numbers. It has not been run on a range of real PCs. In the browser preview the runs are samples, and the screen labels them "Sample runs, not measured on this PC".
