# Checks that every painted texture tiles: the jump across each tile edge should be no bigger than an ordinary step
# between neighbouring texels. Run from the repo root:  python3 godot/block-city/tools/check_seams.py godot/block-city/textures
import sys, glob, numpy as np
bad = 0
from PIL import Image
for p in sorted(glob.glob(sys.argv[1] + "/*_albedo.png") + glob.glob(sys.argv[1] + "/*_normal.png")):
    a = np.asarray(Image.open(p).convert("RGB")).astype(float)
    inner_v = np.abs(np.diff(a, axis=0)).mean(); inner_h = np.abs(np.diff(a, axis=1)).mean()
    edge_v = np.abs(a[0] - a[-1]).mean(); edge_h = np.abs(a[:, 0] - a[:, -1]).mean()
    if inner_v == 0 or inner_h == 0:
        continue
    flag = " <-- seam" if edge_v > 1.6 * inner_v or edge_h > 1.6 * inner_h else ""
    bad += flag != ""
    print("%-24s top-bottom %.2fx  left/right %.2fx%s" % (p.split("/")[-1], edge_v / inner_v, edge_h / inner_h, flag))
sys.exit(1 if bad else 0)
