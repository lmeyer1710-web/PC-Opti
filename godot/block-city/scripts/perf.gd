class_name Perf
## Where each frame's time goes, per system, for the timing runs (--bench) and the performance check. Each system's
## per-frame work is wrapped in Perf.add(key, microseconds); the bench reads the totals once a frame and clears them.
## Two clock reads a system a frame: far below anything worth measuring, so it is always on.

static var acc := {}       # key -> microseconds since the last take()
static var peak := {}      # key -> worst single frame (ms) since reset()
static var total := {}     # key -> all microseconds since reset()


static func add(key: String, usec: int) -> void:
	acc[key] = acc.get(key, 0) + usec


## This frame's totals in milliseconds, cleared for the next frame.
static func take() -> Dictionary:
	var out := {}
	for k in acc:
		var ms: float = acc[k] / 1000.0
		out[k] = ms
		total[k] = total.get(k, 0.0) + ms
		peak[k] = maxf(peak.get(k, 0.0), ms)
	acc.clear()
	return out


static func reset() -> void:
	acc.clear()
	peak.clear()
	total.clear()
