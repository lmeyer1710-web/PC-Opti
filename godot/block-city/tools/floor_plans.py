#!/usr/bin/env python3
"""Draws the room plans tools/floor_plans.gd wrote as simple top-down floor plans: outer walls and columns grey,
partitions black, doors as gaps with a quarter-circle swing, each room tinted by its type with its name and area,
furniture as outlined boxes, a title and a legend. One PNG per plan and one sheet of all of them.

Run: python3 tools/floor_plans.py [plans.json] [out_dir]
"""
import json
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

SRC = sys.argv[1] if len(sys.argv) > 1 else "/tmp/block_city_floor_plans.json"
OUT = sys.argv[2] if len(sys.argv) > 2 else "/mnt/project-files/block-city-godot/floorplans"
ORDER = ["hotel-upper", "hotel-ground", "office-tower", "flats", "shops", "seeded-office"]

# Room tints by type, soft enough for the labels to read on.
TINTS = {
    "guest_room": (246, 226, 196), "bedroom": (246, 226, 196), "studio": (246, 226, 196),
    "bathroom": (196, 226, 242), "wc": (196, 226, 242), "toilets": (196, 226, 242),
    "living": (250, 238, 178), "kitchen": (232, 244, 196), "kitchenette": (232, 244, 196),
    "corridor": (232, 232, 232), "hall": (232, 232, 232), "landing": (232, 232, 232),
    "stair": (208, 208, 214), "lift": (208, 208, 214),
    "lobby": (236, 222, 242), "reception": (236, 222, 242),
    "open_plan": (214, 236, 222), "office": (214, 236, 222), "meeting": (200, 226, 214),
    "shop": (250, 214, 206), "stock": (230, 214, 200), "store": (230, 214, 200), "linen": (230, 214, 200),
}
GROUPS = [("Bedrooms", "bedroom"), ("Bathrooms, WCs", "bathroom"), ("Living", "living"), ("Kitchens", "kitchen"),
          ("Corridors, halls", "corridor"), ("Stairs, lifts", "stair"), ("Lobby, reception", "lobby"),
          ("Offices", "open_plan"), ("Meeting", "meeting"), ("Shop floor", "shop"), ("Stock, stores", "stock")]
NAMES = {"guest_room": "Guest room", "open_plan": "Open plan", "wc": "WC", "pay_booth": "Pay booth",
         "kitchenette": "Kitchenette", "stock": "Stock room"}
SHORT = {"bathroom": "Bath", "kitchen": "Kit.", "bedroom": "Bed", "kitchenette": "Kit.", "meeting": "Meet.", "living": "Living"}
WALL = (128, 128, 132)
COLUMN = (96, 96, 100)
GLASS = (120, 170, 210)
PART = (20, 20, 20)
FURN = (90, 70, 50)
SCALE = 46        # pixels a metre
PAD = 40


def font(size, bold=False):
    names = ["DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf"]
    for d in ["/usr/share/fonts/truetype/dejavu", "/usr/share/fonts/dejavu", ""]:
        for n in names:
            try:
                return ImageFont.truetype(os.path.join(d, n) if d else n, size)
            except OSError:
                pass
    return ImageFont.load_default()


def label(t):
    return NAMES.get(t, t.replace("_", " ").capitalize())


def draw_plan(p):
    xs = [v for q in p["pieces"] for v in (q["x0"], q["x1"])] + [v for r in p["rooms"] for q in r["rects"] for v in (q[0], q[2])]
    zs = [v for q in p["pieces"] for v in (q["z0"], q["z1"])] + [v for r in p["rooms"] for q in r["rects"] for v in (q[1], q[3])]
    # Keep to the building: pieces far outside the rooms (a neighbour's wall caught in the band) don't widen it.
    rx = [v for r in p["rooms"] for q in r["rects"] for v in (q[0], q[2])]
    rz = [v for r in p["rooms"] for q in r["rects"] for v in (q[1], q[3])]
    x0, x1 = max(min(xs), min(rx) - 1.0), min(max(xs), max(rx) + 1.0)
    z0, z1 = max(min(zs), min(rz) - 1.0), min(max(zs), max(rz) + 1.0)
    title_h, legend_h = 56, 0
    w = max(int((x1 - x0) * SCALE) + 2 * PAD, int(ImageDraw.Draw(Image.new("RGB", (1, 1))).textlength(p["title"], font=font(20, True))) + 2 * PAD)
    h = int((z1 - z0) * SCALE) + 2 * PAD + title_h
    img = Image.new("RGB", (w, h), (255, 255, 255))
    g = ImageDraw.Draw(img)

    def P(x, z):
        return (PAD + (x - x0) * SCALE, PAD + title_h + (z - z0) * SCALE)

    def box(x0_, z0_, x1_, z1_):
        a, b = P(max(x0_, x0), max(z0_, z0)), P(min(x1_, x1), min(z1_, z1))
        return [a[0], a[1], max(a[0], b[0]), max(a[1], b[1])]

    for r in p["rooms"]:
        for q in r["rects"]:
            g.rectangle(box(*q), fill=TINTS.get(r["type"], (240, 240, 236)))
    order = {"wall": 0, "glass": 1, "column": 2, "partition": 3, "furniture": 4, "leaf": 5}
    for q in sorted(p["pieces"], key=lambda q: order[q["c"]]):
        b = box(q["x0"], q["z0"], q["x1"], q["z1"])
        if b[2] - b[0] < 0.5 or b[3] - b[1] < 0.5:
            continue
        c = q["c"]
        if c == "wall":
            g.rectangle(b, fill=WALL)
        elif c == "glass":
            g.rectangle(b, fill=GLASS)
        elif c == "column":
            g.rectangle(b, fill=COLUMN)
        elif c == "partition":
            g.rectangle(b, fill=PART)
        elif c == "furniture":
            g.rectangle(b, outline=FURN, width=1)
    # Doors: clear the gap, then the swing from the hinge into the room the door opens into.
    for d in p["doors"]:
        ax, pp, t, a, e = d["ax"], d["p"], d["t"], d["o0"], d["o1"]
        if d["kind"] == "open":
            continue
        tint = None
        if ax:
            gap = box(a, pp - t / 2 - 0.02, e, pp + t / 2 + 0.02)
        else:
            gap = box(pp - t / 2 - 0.02, a, pp + t / 2 + 0.02, e)
        g.rectangle(gap, fill=(255, 255, 255))
        leaves = 2 if d["kind"] == "lift" or (e - a) > 1.35 else 1
        side = 1.0 if (d["into"][1] if ax else d["into"][0]) > pp else -1.0
        sw = d.get("swing") or []
        if len(sw) == 3:   # hinge along the wall, which side, how far the leaf reaches
            hinges = [(sw[0], sw[1])]
            side = sw[2]
        else:
            hinges = [(a, 1.0)] if leaves == 1 else [(a, 1.0), (e, -1.0)]
        rad = (e - a) / leaves
        for hu, dirn in hinges:
            cu, cc = hu, pp + side * t / 2
            # The quarter circle the leaf's edge sweeps, from closed (along the wall) to open (square to it).
            pts = []
            for i in range(17):
                ang = math.pi / 2 * i / 16
                u = cu + dirn * rad * math.cos(ang)
                c = cc + side * rad * math.sin(ang)
                pts.append(P(u, c) if ax else P(c, u))
            g.line(pts, fill=(70, 70, 70), width=1)
            leaf_end = (cu, cc + side * rad)
            g.line([P(cu, cc) if ax else P(cc, cu), P(*leaf_end) if ax else P(leaf_end[1], leaf_end[0])], fill=(40, 40, 40), width=2)
    # Labels: type and area at each room's biggest rect's centre.
    f1, f2 = font(13, True), font(11)
    for r in p["rooms"]:
        q = max(r["rects"], key=lambda q: (q[2] - q[0]) * (q[3] - q[1]))
        cx, cz = P((q[0] + q[2]) / 2, (q[1] + q[3]) / 2)
        wpx = (q[2] - q[0]) * SCALE
        name = label(r["type"])
        if r["type"] in ("stair", "lift"):
            name, area = name, ""
        else:
            area = "%.1f m\u00b2" % r["area"]
        fn = f1 if wpx > g.textlength(name, font=f1) + 4 else f2
        if wpx < g.textlength(name, font=fn) + 2 and r["type"] in SHORT:
            name = SHORT[r["type"]]
        if wpx < g.textlength(name, font=fn) + 2 and r["type"] in ("corridor", "hall", "landing", "stair", "lift"):
            continue
        g.text((cx, cz - (6 if area else 0)), name, fill=(20, 20, 20), font=fn, anchor="mm")
        if area:
            g.text((cx, cz + 8), area, fill=(60, 60, 60), font=f2, anchor="mm")
    g.text((PAD, 16), p["title"], fill=(10, 10, 10), font=font(20, True))
    g.text((PAD, 40), "storey %d  \u00b7  %.0f x %.0f m  \u00b7  1 m = %d px" % (p["storey"], x1 - x0, z1 - z0, SCALE), fill=(90, 90, 90), font=font(12))
    return img


def legend(types):
    f = font(13)
    rows = [(n, TINTS[k], "fill") for n, k in GROUPS if any(TINTS.get(t) == TINTS[k] for t in types)]
    rows += [("Outer walls", WALL, "fill"), ("Columns", COLUMN, "fill"), ("Glass", GLASS, "fill"),
             ("Partitions", PART, "fill"), ("Furniture", FURN, "outline"), ("Door and swing", (40, 40, 40), "door")]
    img = Image.new("RGB", (190, 24 * len(rows) + 34), (255, 255, 255))
    g = ImageDraw.Draw(img)
    g.text((12, 8), "Legend", fill=(10, 10, 10), font=font(14, True))
    for i, (n, col, kind) in enumerate(rows):
        y = 32 + i * 24
        if kind == "fill":
            g.rectangle([12, y, 32, y + 16], fill=col, outline=(150, 150, 150))
        elif kind == "outline":
            g.rectangle([12, y, 32, y + 16], outline=col, width=1)
        else:
            g.line([12, y + 16, 12, y], fill=col, width=2)
            g.arc([-8, y - 4, 32, y + 36], 270, 360, fill=(70, 70, 70))
        g.text((40, y + 1), n, fill=(30, 30, 30), font=f)
    return img


def with_legend(img, types):
    lg = legend(types)
    out = Image.new("RGB", (img.width + lg.width, max(img.height, lg.height + 60)), (255, 255, 255))
    out.paste(img, (0, 0))
    out.paste(lg, (img.width, 60))
    return out


def main():
    data = json.load(open(SRC))
    plans = {p["key"]: p for p in data["plans"]}
    os.makedirs(OUT, exist_ok=True)
    imgs = []
    for k in ORDER:
        if k not in plans:
            print("missing", k)
            continue
        p = plans[k]
        img = with_legend(draw_plan(p), {r["type"] for r in p["rooms"]})
        path = os.path.join(OUT, "rooms-%s.png" % k)
        img.save(path)
        imgs.append(img)
        print(path, img.size)
    # The sheet: two across, each scaled to the same width.
    cw = 1100
    cells = [im.resize((cw, int(im.height * cw / im.width))) if im.width > cw else im for im in imgs]
    rows = [cells[i:i + 2] for i in range(0, len(cells), 2)]
    hs = [max(c.height for c in r) for r in rows]
    sheet = Image.new("RGB", (2 * cw + 30, sum(hs) + 20 * len(rows) + 10), (255, 255, 255))
    y = 10
    for r, rh in zip(rows, hs):
        for i, c in enumerate(r):
            sheet.paste(c, (10 + i * (cw + 10), y))
        y += rh + 20
    path = os.path.join(OUT, "rooms-all.png")
    sheet.save(path)
    print(path, sheet.size)


if __name__ == "__main__":
    main()
