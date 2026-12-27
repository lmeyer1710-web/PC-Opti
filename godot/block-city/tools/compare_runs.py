# Compares two bench run records (user://runs/run-*.json) and says what changed, but only when the comparison is fair:
# same quality preset, same scene and the same machine, and neither run had its preset changed part way.
# Usage:  python3 godot/block-city/tools/compare_runs.py BEFORE.json AFTER.json
import json, sys

a, b = (json.load(open(p)) for p in sys.argv[1:3])
problems = []
for key in ("preset", "scene", "beyond_web", "detail", "cpu", "gpu", "cores", "headless"):
    if a.get(key) != b.get(key):
        problems.append("%s differs (%s vs %s)" % (key, a.get(key), b.get(key)))
for name, r in (("before", a), ("after", b)):
    if r.get("preset_changed"):
        problems.append("the %s run changed preset part way" % name)
if problems:
    print("Not comparable: " + "; ".join(problems))
    sys.exit(2)
print("preset %s, scene %s, %s on %s" % (a["preset"], a["scene"], a["cpu"], a["gpu"] or "no GPU"))
lower_is_better = ["peak_ms", "p95_ms", "over_20", "over_33", "over_50", "still_after_s"]
for k in lower_is_better:
    x, y = a["results"][k], b["results"][k]
    change = (y - x) / x * 100 if x else 0.0
    print("%-14s %8.1f -> %8.1f  (%+.0f%%)" % (k, x, y, change))
for k in ("freed", "destroyed", "chunks", "debris_hits"):
    print("%-14s %8d -> %8d" % (k, a["results"][k], b["results"][k]))
