class_name Towers
extends RefCounted
## Tall towers for the seeded maps, each an original design built round a structural idea of its own, so each comes
## down its own way:
##
##   petal      a round concrete tower on a central core and a ring of columns, its flat floors running out into
##              scalloped balconies that cantilever off the slab edge all the way round, over a podium of parking
##              decks that wind up round the core in a continuous spiral ramp. The balconies hang on by their bars
##              and tear off in tension; cut the ring and the floors hang off the core until it gives.
##   bays       a concrete tower on a core and perimeter columns whose facade is made of bay windows that push out
##              of the slab edge by a different amount on every storey, the pattern shifting a little each floor so
##              the faces seem to twist, with deep balconies cut in. The bays are cantilevers: they peel off first.
##   diagrid    twin steel towers whose structure is on the outside: a lattice of diagonals meeting at cast nodes,
##              carrying the floors at their edges round a small concrete core. A diagonal lost passes its load
##              round the diamond to its neighbours; lose enough and the lattice unzips.
##   tapered    a glass tower with rounded corners that narrows as it rises, faster near the top, on a concrete core
##              and perimeter columns that lean in a little at every floor to follow it, with an open crown of fins.
##   leaning    two steel towers leaning toward each other, joined at the top by a bridge of storey-deep trusses that
##              runs across the gap and cantilevers out over the street, with a lattice of diagonals on their faces.
##              Each leans on the other through the bridge: lose one leg and the bridge and the other tower go over.
##
## Pieces are boxes, square to the world (as everywhere in Block City), so a curve is a run of boxes stepping round
## it, a lean is a column stepped over by a little at each floor (the one above standing on the one below over most of
## its foot), and a diagonal is a stair of short boxes, each lapping the next (Members.brace). Every builder returns
## what generator.gd's builders return: {"structure", "size" (footprint and height, centred on the lot), "drop_y",
## "kind", "storeys", "basement"}. The front faces +z.

const KINDS := ["petal", "bays", "diagrid", "tapered", "leaning"]
const GLASS_T := 0.08          ## curtain wall glass
const PANE := 2.4              ## longest pane of glass along a face (m)


# ------------------------------------------------------------------ plans in rows

## Lines from a to e through every one of `fixed` that lies between them, the gaps between filled in evenly so no
## step is longer than pitch.
static func cut_lines(a: float, e: float, fixed: Array, pitch: float) -> Array:
	var pts: Array = [a, e]
	for v in fixed:
		if float(v) > a + 0.05 and float(v) < e - 0.05:
			pts.append(float(v))
	pts.sort()
	var out: Array = [pts[0]]
	for k in range(1, pts.size()):
		var lo: float = out[-1]
		var hi: float = pts[k]
		if hi - lo < 0.05:
			continue
		var n := maxi(1, ceili((hi - lo) / pitch - 0.01))
		for m in range(1, n + 1):
			out.append(lo + m * (hi - lo) / n)
	return out


## A plan as rows along x, one between each pair of zs: [{z0, z1, spans: [[x0, x1], ...]}]. span_at(z0, z1) gives the
## row's spans (empty: no row there).
static func rows_of(zs: Array, span_at: Callable) -> Array:
	var rows: Array = []
	for k in zs.size() - 1:
		var z0: float = zs[k]
		var z1: float = zs[k + 1]
		var sp: Array = span_at.call(z0, z1)
		var keep: Array = []
		for s in sp:
			if float(s[1]) - float(s[0]) > 0.3:
				keep.append(s)
		if not keep.is_empty():
			rows.append({"z0": z0, "z1": z1, "spans": keep})
	return rows


## [x0, x1] less the core's x range [c0, c1] (when the row crosses it).
static func less(x0: float, x1: float, c0: float, c1: float) -> Array:
	if c1 <= x0 or c0 >= x1:
		return [[x0, x1]]
	var out: Array = []
	if c0 - x0 > 0.05:
		out.append([x0, c0])
	if x1 - c1 > 0.05:
		out.append([c1, x1])
	return out


## Half the width of a rectangle of half-sizes w by d with corners rounded to radius r, at z (from its centre).
static func round_rect(w: float, d: float, r: float, z: float) -> float:
	var az := absf(z)
	if az > d:
		return -1.0
	if az <= d - r:
		return w
	var dz := az - (d - r)
	return w - r + sqrt(maxf(r * r - dz * dz, 0.0))


## A floor slab over the rows, its underside at y, T thick, each span cut along x at xcuts and into pieces no longer
## than run: one deck member, its panels cast together. Returns the pieces made.
static func row_slab(b: Structure.Builder, rows: Array, y: float, T: float, run: float, xcuts: Array = [], m := "concrete") -> Array:
	var first := b.pieces.size()
	Members.member(b, "deck", func(): b.with_mat(m, func():
		for r in rows:
			var cuts: Array = xcuts + r.get("cuts", [])
			for sp in r.spans:
				var xs := cut_lines(float(sp[0]), float(sp[1]), cuts, run)
				for k in xs.size() - 1:
					b.box("board", xs[k], y, r.z0, xs[k + 1] - xs[k], T, r.z1 - r.z0)))
	return b.pieces.slice(first)


## The outside faces of a plan in rows: each a dictionary {x (true: a face square to x), plane, a0, a1, out (+1 or -1)}.
## A face lying against `solid` (the core) is left out.
static func envelope(rows: Array, solid := Rect2()) -> Array:
	var faces: Array = []
	var by_z := {}
	for r in rows:
		by_z[snappedf(r.z0, 0.001)] = r
	var near_solid := func(x: float, z: float) -> bool:
		return solid.has_area() and solid.grow(0.06).has_point(Vector2(x, z))
	for k in rows.size():
		var r: Dictionary = rows[k]
		for sp in r.spans:
			var x0: float = sp[0]
			var x1: float = sp[1]
			if not near_solid.call(x0, (r.z0 + r.z1) / 2):
				faces.append({"x": true, "plane": x0, "a0": r.z0, "a1": r.z1, "out": -1.0})
			if not near_solid.call(x1, (r.z0 + r.z1) / 2):
				faces.append({"x": true, "plane": x1, "a0": r.z0, "a1": r.z1, "out": 1.0})
		# The front and back faces: what the next row along does not cover.
		for side in [1.0, -1.0]:
			var z: float = r.z1 if side > 0 else r.z0
			var other: Array = []
			for q in rows:
				if absf((q.z0 if side > 0 else q.z1) - z) < 0.001:
					other = q.spans
			for sp in r.spans:
				var bits: Array = [[float(sp[0]), float(sp[1])]]
				for o in other:
					var next: Array = []
					for bt in bits:
						next.append_array(less(bt[0], bt[1], float(o[0]), float(o[1])))
					bits = next
				for bt in bits:
					if bt[1] - bt[0] < 0.2 or near_solid.call((bt[0] + bt[1]) / 2, z):
						continue
					faces.append({"x": false, "plane": z, "a0": bt[0], "a1": bt[1], "out": side,
						"c0": absf(bt[0] - float(sp[0])) < 0.001, "c1": absf(bt[1] - float(sp[1])) < 0.001})
	return faces


## Glass round a storey on the faces of its plan (envelope()), just inside each face, from y0 up h. Where a front or
## back face ends at a corner its glass stops short of the side glass, so the two never overlap. Returns the panes.
static func glaze(b: Structure.Builder, faces: Array, y0: float, h: float, inset := 0.02, m := "glass") -> Array:
	var first := b.pieces.size()
	b.with_mat(m, func():
		for f in faces:
			var a0: float = f.a0
			var a1: float = f.a1
			# A sliver of a face (where a row steps out a few centimetres) gets no pane of its own.
			if a1 - a0 < 0.5:
				continue
			if not f.x:
				if f.get("c0", false):
					a0 += inset + GLASS_T
				if f.get("c1", false):
					a1 -= inset + GLASS_T
			if a1 - a0 < 0.2:
				continue
			var p: float = f.plane - f.out * inset - (GLASS_T if f.out > 0 else 0.0)
			var n := maxi(1, ceili((a1 - a0) / PANE - 0.01))
			for k in n:
				var u := a0 + k * (a1 - a0) / n
				if f.x:
					b.box("board", p, y0, u, GLASS_T, h, (a1 - a0) / n)
				else:
					b.box("board", u, y0, p, (a1 - a0) / n, h, GLASS_T))
	return b.pieces.slice(first)


## The rooms of a plan in rows, as rects inside the glass (for Interiors' "shaped" plan): rows with the same spans one
## above the other are joined into one rect, and none is left thinner than a metre (furniture wants room).
static func rects_of(rows: Array, inset := 0.15, solid := Rect2()) -> Array:
	var lo := INF
	var hi := -INF
	for r in rows:
		lo = minf(lo, r.z0)
		hi = maxf(hi, r.z1)
	var open: Dictionary = {}     # "x0,x1" -> Rect2 being grown
	var out: Array = []
	for r in rows:
		var keys := {}
		for sp in r.spans:
			var x0: float = sp[0]
			var x1: float = sp[1]
			if not (solid.has_area() and absf(x0 - solid.end.x) < 0.01):
				x0 += inset
			if not (solid.has_area() and absf(x1 - solid.position.x) < 0.01):
				x1 -= inset
			if x1 - x0 < 1.2:
				continue
			var key := "%.2f,%.2f" % [x0, x1]
			keys[key] = true
			var z0: float = r.z0 + (inset if absf(r.z0 - lo) < 0.001 else 0.0)
			var z1: float = r.z1 - (inset if absf(r.z1 - hi) < 0.001 else 0.0)
			if open.has(key) and absf((open[key] as Rect2).end.y - r.z0) < 0.002:
				var q: Rect2 = open[key]
				open[key] = Rect2(q.position.x, q.position.y, q.size.x, z1 - q.position.y)
			else:
				if open.has(key):
					out.append(open[key])
				open[key] = Rect2(x0, z0, x1 - x0, z1 - z0)
		for key in open.keys():
			if not keys.has(key):
				out.append(open[key])
				open.erase(key)
	out.append_array(open.values())
	return out.filter(func(q: Rect2): return q.size.y >= 1.0 and q.size.x >= 1.2)


## The rooms of a storey whose plan is a rectangle of half-sizes w by d (corners rounded to r) round a core: four
## clean rects inside the glass, a band across the back and front and one either side of the core. The rounded
## corners' last slivers are left as they are (the rooms stop where the curve begins to bite).
static func ring_rects(w: float, d: float, r: float, solid: Rect2, inset := 0.25) -> Array:
	var zc := d - 0.3 * r - inset
	var xh := round_rect(w, d, r, d - 0.3 * r) - inset
	var out: Array = []
	if zc - solid.end.y > 1.2 and xh > 1.0:
		out.append(Rect2(-xh, -zc, 2 * xh, solid.position.y + zc))
		out.append(Rect2(-xh, solid.end.y, 2 * xh, zc - solid.end.y))
	if solid.position.x + xh > 1.2:
		out.append(Rect2(-xh, solid.position.y, solid.position.x + xh, solid.size.y))
		out.append(Rect2(solid.end.x, solid.position.y, xh - solid.end.x, solid.size.y))
	return out.filter(func(q: Rect2): return q.size.x >= 1.2 and q.size.y >= 1.2)


## The rooms of a round floor of radius r round a square core of side c: a band across the back and the front and a
## room either side of the core, each inside the circle.
static func disc_rects(r: float, c: float, inset: float) -> Array:
	var zc := minf(c / 2 + 2.0, r - 0.9)
	var xh := sqrt(maxf(r * r - zc * zc, 0.0)) - inset
	var xs := sqrt(maxf(r * r - c * c / 4, 0.0)) - inset
	var out: Array = [Rect2(-xh, -zc, 2 * xh, zc - c / 2), Rect2(-xh, c / 2, 2 * xh, zc - c / 2),
		Rect2(-xs, -c / 2, xs - c / 2, c), Rect2(c / 2, -c / 2, xs - c / 2, c)]
	return out.filter(func(q: Rect2): return q.size.x >= 1.2 and q.size.y >= 1.2)


# ------------------------------------------------------------------ cores, columns, foundations

## A concrete core of stair and lift walls: four shear walls round [x0, x0 + w] by [z0, z0 + d], t thick, from y0 up
## hh (through the floor slab above, so the slabs butt into its faces and the next storey's walls stand on it). With
## door, the front wall has a doorway 1.2 m wide in its middle under a lintel of wall. off: how far along x this
## storey's core is set over (a leaning tower's core steps with it).
static func core(b: Structure.Builder, x0: float, z0: float, w: float, d: float, y0: float, hh: float, t: float, door := true) -> void:
	Members.shear_wall(b, true, z0, x0, x0 + w, y0, hh, t, 2)
	if door and hh > 2.6:
		var m := x0 + w / 2
		Members.shear_wall(b, true, z0 + d - t, x0, m - 0.6, y0, hh, t, 1)
		Members.shear_wall(b, true, z0 + d - t, m + 0.6, x0 + w, y0, hh, t, 1)
		Members.shear_wall(b, true, z0 + d - t, m - 0.6, m + 0.6, y0 + 2.3, hh - 2.3, t, 1)
	else:
		Members.shear_wall(b, true, z0 + d - t, x0, x0 + w, y0, hh, t, 2)
	Members.shear_wall(b, false, x0, z0 + t, z0 + d - t, y0, hh, t, 1)
	Members.shear_wall(b, false, x0 + w - t, z0 + t, z0 + d - t, y0, hh, t, 1)


## A raft on piles under a core: a thick concrete pad below the street, bolted to the ground.
static func core_raft(b: Structure.Builder, x0: float, z0: float, w: float, d: float, depth := 1.4, margin := 0.6) -> void:
	Members.member(b, "pile_cap", func(): b.with_mat("concrete", func():
		b.box("block", x0 - margin, -depth, z0 - margin, w + 2 * margin, depth, d + 2 * margin, -1.0, true)))


## A concrete column centred on (x, z), CW square, standing at y0, h tall (in segs pieces).
static func col(b: Structure.Builder, x: float, z: float, cw: float, y0: float, h: float, segs := 1) -> void:
	Members.column(b, x - cw / 2, y0, z - cw / 2, cw, h, cw, segs)


## A pile cap under a column centred on (x, z).
static func cap_under(b: Structure.Builder, x: float, z: float, cw: float, pad := 0.5) -> void:
	Members.pile_cap(b, x - cw / 2 - pad, z - cw / 2 - pad, cw + 2 * pad, cw + 2 * pad)


## Pile caps under columns at the given centres: each CW + 2 pad square, left out where it would run into the core's
## raft (solid) or another column's cap (that column then stands on the street over its neighbour's piles).
static func caps(b: Structure.Builder, at: Array, cw: float, solid: Rect2, pad := 0.25) -> void:
	var made: Array = []
	for c: Vector2 in at:
		var q := Rect2(c.x - cw / 2 - pad, c.y - cw / 2 - pad, cw + 2 * pad, cw + 2 * pad)
		if q.intersects(solid) or made.any(func(o: Rect2): return o.intersects(q)):
			continue
		made.append(q)
		cap_under(b, c.x, c.y, cw, pad)


## Storey heights: the street-level storey G tall, the rest H, slabs T thick between. y0: a storey's floor.
static func y_of(s: int, G: float, H: float, T: float) -> float:
	return 0.0 if s == 0 else G + T + (s - 1) * (H + T)


static func h_of(s: int, G: float, H: float) -> float:
	return G if s == 0 else H


## Plant on the roof: a lift motor room over the core and a few units beside it.
static func plant(b: Structure.Builder, x0: float, z0: float, w: float, d: float, roof: float, rng: RandomNumberGenerator, x_max := INF) -> void:
	b.with_mat("concrete", func(): b.box("block", x0, roof, z0, w, 2.2, d))
	b.with_mat("steel", func():
		for k in rng.randi_range(0, 1):
			if x0 + w + 0.4 + k * 1.5 + 1.1 <= x_max:
				b.box("block", x0 + w + 0.4 + k * 1.5, roof, z0 + 0.3, 1.1, 0.9, 0.9))


## The Interiors plan for a tower: each storey's floor as rects, the stair in the rect beside the core.
static func fit(b: Structure.Builder, W: float, D: float, floors: Array, shapes: Array, stair: Rect2, cw: float) -> void:
	Interiors.fit_out(b, {"kind": "shaped", "W": W, "D": D, "wall": 0.15, "xs": [], "zs": [], "col": cw,
		"floors": floors, "beam": 0.0, "core": Rect2(), "front": "+z", "shapes": shapes, "stair": stair})


# ------------------------------------------------------------------ the tapered glass tower

## A glass tower with rounded corners that narrows as it rises, gently at first and faster over its top storeys, so
## its outline is a bullet's. A concrete core of stair and lift walls in the middle carries most of the weight and
## keeps it square; a ring of perimeter columns carries the floor edges, each stepped in a little at every floor to
## follow the taper (each column stands on the one below over most of its foot, so together they lean in as a real
## tower's sloping columns do). Flat slabs from core to edge, glass round every storey on the line of the floor above,
## so each floor's edge shows as a thin band. Over the roof an open crown of aluminium fins hides the plant. Piles
## under everything. Cut the ring on one side and the floors there hang off the core, then the core goes over that way.
static func tapered(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "rc_core_perimeter", Members.pick_redundancy(rng, "tapered"), "piles")
	var W0 := snappedf(minf(lot.x - 0.8, 15.0), 0.1)
	var D0 := snappedf(minf(lot.y - 0.8, 12.4), 0.1)
	var N := rng.randi_range(13, 17)        # storeys over the street-level one; slab N is the roof
	var G := 5.0
	var H := 3.3
	var T := 0.28
	var CW := 0.7
	var Wc := 5.0 if W0 > 13.5 else 4.4
	var Dc := 3.8
	var TW := 0.3
	var rng2 := Members.own_rng(rng, "tapered shape")
	var crown_k := rng2.randf_range(0.08, 0.12)
	# Half-widths of each storey's floor plate (slab s is the one over storey s).
	var narrow := func(s: int) -> float:
		var f := float(s) / N
		var top := maxf(0.0, (f - 0.7) / 0.3)
		return 1.0 - 0.12 * f * f - crown_k * top * top
	var hw := func(s: int) -> float: return W0 / 2 * float(narrow.call(s))
	var hd := func(s: int) -> float: return D0 / 2 * float(narrow.call(s))
	var rad := func(s: int) -> float: return minf(float(hw.call(s)), float(hd.call(s))) * 0.42
	var solid := Rect2(-Wc / 2, -Dc / 2, Wc, Dc)
	var plan := func(s: int) -> Array:
		var w: float = hw.call(s)
		var d: float = hd.call(s)
		var r: float = rad.call(s)
		var zs := cut_lines(-d, d, [-Dc / 2, Dc / 2, -(d - r), d - r], 1.35)
		return rows_of(zs, func(z0: float, z1: float) -> Array:
			# The row reaches as far as the plan does at its narrower edge, so it stays inside the curve.
			var x := minf(round_rect(w, d, r, z0 + 0.001), round_rect(w, d, r, z1 - 0.001))
			if x <= 0.5:
				return []
			if (z0 + z1) / 2 > -Dc / 2 and (z0 + z1) / 2 < Dc / 2:
				return less(-x, x, -Wc / 2, Wc / 2)
			return [[-x, x]])
	var nx := 4 if W0 >= 13.0 else 3
	# The perimeter columns of a storey: along the front and back, and along the sides, inside the rounded corners.
	var columns := func(s: int) -> Array:
		var w: float = hw.call(s)
		var d: float = hd.call(s)
		var r: float = rad.call(s)
		var inset := CW / 2 + 0.25
		var out: Array = []
		for i in nx:
			var x := lerpf(-(w - r - 0.6), w - r - 0.6, float(i) / (nx - 1))
			out.append(Vector2(x, -(d - inset)))
			out.append(Vector2(x, d - inset))
		# One column at the middle of each side, inside its straight part.
		out.append(Vector2(-(w - inset), 0.0))
		out.append(Vector2(w - inset, 0.0))
		return out
	var floors: Array = []
	var shapes: Array = []
	for s in N + 1:
		var y0 := y_of(s, G, H, T)
		var h := h_of(s, G, H)
		b.with_mat("concrete", func():
			core(b, -Wc / 2, -Dc / 2, Wc, Dc, y0, h + T, TW, true)
			for c: Vector2 in columns.call(s):
				col(b, c.x, c.y, CW, y0, h, 3 if s == 0 else 1), true)
		var rows: Array = plan.call(s)
		row_slab(b, rows, y0 + h, T, 2.0)
		# Glass on the line of the floor over it, standing on the (wider) floor under it.
		glaze(b, envelope(rows, solid), y0, h - 0.03)
		floors.append({"y0": y0, "h": h, "ground": s == 0})
		shapes.append(ring_rects(float(hw.call(s)), float(hd.call(s)), float(rad.call(s)), solid))
	var roof := y_of(N + 1, G, H, T)
	# A cap over the core and the crown: aluminium fins standing round the roof's edge, open to the sky.
	Members.deck(b, -Wc / 2 + TW, -Dc / 2 + TW, Wc - 2 * TW, Dc - 2 * TW, roof - T, T, 2, 1)
	var top_rows: Array = plan.call(N)
	var fins: Array = []
	b.with_mat("aluminium", func():
		for f in envelope(top_rows):
			# Clear of the face's ends, so fins on two faces meeting at a corner never touch.
			var a0: float = f.a0 + 0.35
			var a1: float = f.a1 - 0.35
			if a1 - a0 < 0.3:
				continue
			var n := maxi(1, roundi((a1 - a0) / 1.1))
			for k in n:
				var u: float = a0 + (k + 0.3) * (a1 - a0) / n
				var wide := minf(0.4 * (a1 - a0) / n, 0.45)
				var p: float = f.plane - f.out * 0.05 - (0.12 if f.out > 0 else 0.0)
				var fin: Structure.Piece
				if f.x:
					fin = b.box("board", p, roof, u, 0.12, 4.2, wide)
				else:
					fin = b.box("board", u, roof, p, wide, 4.2, 0.12)
				fin.trim = true
				fin.paint = 0xd8dcdf
				fins.append(fin))
	plant(b, -Wc / 2 + 0.3, -Dc / 2 + 0.3, 2.4, 2.0, roof, rng)
	# Piles: a raft under the core, a pile cap under each perimeter column.
	core_raft(b, -Wc / 2, -Dc / 2, Wc, Dc)
	for c: Vector2 in columns.call(0):
		cap_under(b, c.x, c.y, CW)
	var stair := Rect2(Wc / 2 + 0.05, -Dc / 2, 2.6, 2.8)
	fit(b, W0, D0, floors, shapes, stair, CW)
	Buildings.fixtures(b, "panel", 3.2, 0.55, 200)
	var label := "Tapered glass tower"
	return {"structure": b.finish(name, label), "size": Vector3(W0, roof + 4.2, D0), "drop_y": G + T + 1.2,
		"kind": "tapered", "storeys": N + 1, "basement": 0, "frame": "concrete core and columns"}




# ------------------------------------------------------------------ the tower of shifting bays

const BAY_STEP := 0.4          ## how far each step of a bay window pushes out of the slab edge (m)
const BAY_MAX := 3             ## the deepest bay, in steps
const BAY_W := 2.2             ## about how wide each bay is along its face

## A concrete tower on a core and perimeter columns, its facade made of bay windows: every face is divided into bays
## about BAY_W wide, and on every storey each bay pushes out of the slab edge by 0 to BAY_MAX steps of BAY_STEP, read
## off a wave that moves along the face a little each floor, so the bays shift from storey to storey and the faces seem
## to twist round the tower. A bay is a slab cantilevered out of the floor's edge (the floor of the bay over it shares
## it, so each cantilever reaches as far as the deeper of the two bays it carries), its glass on the front and on
## whichever side its neighbour leaves open, its slab edges clad white. Some of the deepest bays are left open as
## balconies with a railing. The cantilevers hang off the floor by its bars: a blast or a lost column tears them off
## first, and they fall away in strips down the face before the floors behind them go.
static func bays(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "rc_core_flat_slab", Members.pick_redundancy(rng, "bays"), "piles")
	var reach := BAY_MAX * BAY_STEP
	var W := snappedf(minf(lot.x - 2 * reach - 0.2, 13.0), 0.1)
	var D := snappedf(minf(lot.y - 2 * reach - 0.2, 10.4), 0.1)
	var N := rng.randi_range(11, 15)
	var G := 4.6
	var H := 3.1
	var T := 0.28
	var CW := 0.6
	var Wc := 4.4 if W > 11.0 else 4.0
	var Dc := 3.6
	var solid := Rect2(-Wc / 2, -Dc / 2, Wc, Dc)
	var look := Members.own_rng(rng, "bays")
	var phase0 := look.randf()
	var drift := look.randf_range(0.07, 0.13) * (1.0 if look.randf() < 0.5 else -1.0)
	var cladding: int = Generator._pick(look, [0xeeece6, 0xe4e6e8, 0xf2efe8])
	# The faces: [along x, plane (the slab edge), out (+1/-1), from, to]. Front, right, back, left, so the wave runs on
	# round the corners.
	var faces := [[true, D / 2, 1.0, -W / 2, W / 2], [false, W / 2, 1.0, D / 2, -D / 2], [true, -D / 2, -1.0, W / 2, -W / 2], [false, -W / 2, -1.0, -D / 2, D / 2]]
	var mods: Array = []     # per face: the bays' edges along it, in the face's own direction
	var count := 0
	for f in faces:
		var len := absf(float(f[4]) - float(f[3]))
		var n := maxi(2, roundi(len / BAY_W))
		var edges: Array = []
		for k in n + 1:
			edges.append(lerpf(float(f[3]), float(f[4]), float(k) / n))
		mods.append({"edges": edges, "first": count})
		count += n
	# How far each bay pushes out on each storey (in steps), and which are open balconies. Storey 0 (the street) and
	# the roof have none.
	var depth := func(s: int, fi: int, k: int) -> int:
		if s <= 0 or s > N:
			return 0
		var u := float(mods[fi].first + k) / count
		var v := 0.5 + 0.5 * sin(TAU * (u * 2.0 + s * drift + phase0))
		return clampi(floori(v * (BAY_MAX + 1)), 0, BAY_MAX)
	var open := func(s: int, fi: int, k: int) -> bool:
		return depth.call(s, fi, k) == BAY_MAX and (k + s * 2 + fi) % 4 == 0
	# Perimeter columns, their outer faces 0.2 inside the slab edge; one more at the middle of each side.
	var inset := CW / 2 + 0.2
	var cols: Array = []
	for i in 4:
		var x := lerpf(-W / 2 + inset, W / 2 - inset, i / 3.0)
		cols.append(Vector2(x, -D / 2 + inset))
		cols.append(Vector2(x, D / 2 - inset))
	cols.append(Vector2(-W / 2 + inset, 0.0))
	cols.append(Vector2(W / 2 - inset, 0.0))
	# Two more in front of the core, either side of its door, where the slab spans furthest from the core to the
	# front columns.
	cols.append(Vector2(-Wc / 2 + 0.4, Dc / 2 + 1.3))
	cols.append(Vector2(Wc / 2 - 0.4, Dc / 2 + 1.3))
	var zs := cut_lines(-D / 2, D / 2, [-Dc / 2, Dc / 2], 1.7)
	var rows := rows_of(zs, func(z0: float, z1: float) -> Array:
		if (z0 + z1) / 2 > -Dc / 2 and (z0 + z1) / 2 < Dc / 2:
			return less(-W / 2, W / 2, -Wc / 2, Wc / 2)
		return [[-W / 2, W / 2]])
	var floors: Array = []
	var shapes: Array = []
	var put := func(along: bool, u0: float, u1: float, n0: float, n1: float, y: float, h: float, m: String) -> Structure.Piece:
		var lo := minf(u0, u1)
		var hi := maxf(u0, u1)
		var a := minf(n0, n1)
		var e := maxf(n0, n1)
		# Not through with_mat: a closure can't hand the piece back out.
		var old_m := b.mat
		b.mat = m
		var p: Structure.Piece
		if along:
			p = b.box("board", lo, y, a, hi - lo, h, e - a)
		else:
			p = b.box("board", a, y, lo, e - a, h, hi - lo)
		b.mat = old_m
		return p
	for s in N + 1:
		var y0 := y_of(s, G, H, T)
		var h := h_of(s, G, H)
		var top := y0 + h
		b.with_mat("concrete", func():
			core(b, -Wc / 2, -Dc / 2, Wc, Dc, y0, h + T, 0.3, true)
			for c: Vector2 in cols:
				col(b, c.x, c.y, CW, y0, h, 3 if s == 0 else 1), true)
		row_slab(b, rows, top, T, 2.0, [-W / 2 + 2 * inset, W / 2 - 2 * inset])
		# The cantilevers out of this slab's edge: as deep as the deeper of the bay under it and the bay over it.
		Members.member(b, "deck", func():
			for fi in faces.size():
				var f: Array = faces[fi]
				var e: Array = mods[fi].edges
				for k in e.size() - 1:
					var steps := maxi(depth.call(s, fi, k), depth.call(s + 1, fi, k))
					if steps == 0:
						continue
					var out: float = f[2]
					var edge: float = f[1]
					var c := put.call(f[0], e[k], e[k + 1], edge, edge + out * steps * BAY_STEP, top, T, "concrete") as Structure.Piece
					c.paint = cladding)
		# The glass of this storey's bays: a front pane on each, a side pane where the bay beside it pushes out less,
		# and on the bays left open (and at the street) the glass stays on the slab edge.
		for fi in faces.size():
			var f: Array = faces[fi]
			var e: Array = mods[fi].edges
			var along: bool = f[0]
			var out: float = f[2]
			var edge: float = f[1]
			var gd := func(k: int) -> float:
				if k < 0 or k >= e.size() - 1 or open.call(s, fi, k):
					return 0.0
				return depth.call(s, fi, k) * BAY_STEP
			for k in e.size() - 1:
				var g: float = gd.call(k)
				var u0: float = e[k]
				var u1: float = e[k + 1]
				var dir := signf(u1 - u0)
				# A front or back face's glass on the slab edge stops short of the side faces' at the corners.
				if g == 0.0 and along:
					if k == 0:
						u0 += dir * (0.02 + GLASS_T)
					if k == e.size() - 2:
						u1 -= dir * (0.02 + GLASS_T)
				var pl := edge + out * (g - 0.02)
				put.call(along, u0, u1, pl, pl - out * GLASS_T, y0, h - 0.03, "glass")
				if open.call(s, fi, k):
					# The balcony's railing along the front of its floor.
					var rail_at: float = edge + out * (int(depth.call(s, fi, k)) * BAY_STEP)
					var r := put.call(along, e[k] + dir * 0.05, e[k + 1] - dir * 0.05, rail_at, rail_at - out * 0.06, y0, 1.05, "steel") as Structure.Piece
					r.trim = true
					r.paint = 0x3a3f44
				# The side pane between this bay and the next one along (or the face's end), inside the deeper of them.
				var gn: float = gd.call(k + 1) if k < e.size() - 2 else 0.0
				if absf(g - gn) > 0.05:
					var lo := minf(g, gn)
					var hi := maxf(g, gn)
					var bnd: float = e[k + 1]
					var inward := -dir if g > gn else dir
					put.call(along, bnd, bnd + inward * GLASS_T, edge + out * lo, edge + out * (hi - 0.1), y0, h - 0.03, "glass")
				if k == 0 and g > 0.05:
					var at0: float = e[0]
					put.call(along, at0, at0 + dir * GLASS_T, edge, edge + out * (g - 0.1), y0, h - 0.03, "glass")
		floors.append({"y0": y0, "h": h, "ground": s == 0})
		shapes.append(ring_rects(W / 2, D / 2, 0.0, solid))
	var roof := y_of(N + 1, G, H, T)
	Members.deck(b, -Wc / 2 + 0.3, -Dc / 2 + 0.3, Wc - 0.6, Dc - 0.6, roof - T, T, 2, 1)
	# A parapet round the roof on the slab edge.
	b.with_mat("concrete", func():
		for f in faces:
			var along: bool = f[0]
			var edge: float = f[1]
			var out: float = f[2]
			var a0 := minf(f[3], f[4]) + (0.0 if along else 0.25)
			var a1 := maxf(f[3], f[4]) - (0.0 if along else 0.25)
			var n := maxi(1, ceili((a1 - a0) / 3.0))
			for k in n:
				var p := put.call(along, a0 + k * (a1 - a0) / n, a0 + (k + 1) * (a1 - a0) / n, edge, edge - out * 0.25, roof, 1.0, "concrete") as Structure.Piece
				p.trim = true
				p.paint = cladding)
	plant(b, -Wc / 2 + 0.3, -Dc / 2 + 0.3, 2.2, 1.8, roof, rng)
	core_raft(b, -Wc / 2, -Dc / 2, Wc, Dc)
	caps(b, cols, CW, Rect2(-Wc / 2 - 0.6, -Dc / 2 - 0.6, Wc + 1.2, Dc + 1.2))
	fit(b, W, D, floors, shapes, Rect2(Wc / 2 + 0.05, -Dc / 2, 2.6, 2.8), CW)
	Buildings.fixtures(b, "panel", 3.2, 0.55, 200)
	return {"structure": b.finish(name, "Tower of shifting bays"), "size": Vector3(W + 2 * reach, roof + 1.0, D + 2 * reach),
		"drop_y": G + T + 1.2, "kind": "bays", "storeys": N + 1, "basement": 0, "frame": "concrete core and columns"}


# ------------------------------------------------------------------ diagrids

const DIAG_SEC := 0.34         ## a diagrid tube's section (m), and so the depth of the band it fills on the face
const NODE_U := 0.7            ## a cast node's width along the face
const NODE_H := 0.75           ## and its height
const DIAG_STEP := 1.1         ## the height of each step of a diagonal (pieces are boxes: a diagonal is a stair of them)


const RING_D := 0.45           ## depth of the ring girder under a diagrid floor's edge
const RING_W := 0.3


## A steel ring girder round a floor's edge, under the slab at y (its top), from x0 to x1 and z0 to z1 (the slab's
## outline), in lengths of at most 3 m, each a girder welded to the next.
static func ring(b: Structure.Builder, x0: float, x1: float, z0: float, z1: float, y: float, depth: float, width: float) -> void:
	b.with_mat("steel", func():
		for z in [z0, z1 - width]:
			var n := maxi(1, ceili((x1 - x0) / 3.0))
			for k in n:
				Members.girder(b, true, x0 + k * (x1 - x0) / n, x0 + (k + 1) * (x1 - x0) / n, z + width / 2, y, depth, width, "welded")
		for x in [x0, x1 - width]:
			var a := z0 + width
			var e := z1 - width
			var n := maxi(1, ceili((e - a) / 3.0))
			for k in n:
				Members.girder(b, false, a + k * (e - a) / n, a + (k + 1) * (e - a) / n, x + width / 2, y, depth, width, "welded"), true)


## One diagonal of a diagrid: steel from (u0, y0) to (u1, y1) in the band centred on `plane` (along x at z = plane, or
## along z), a stair of short boxes each lapping the next (as Members.brace), carrying weight: it is what the floors
## hang on. One member, fixed to the nodes at its ends by gussets.
static func diagonal(b: Structure.Builder, along_x: bool, plane: float, u0: float, y0: float, u1: float, y1: float, sec := DIAG_SEC) -> void:
	var steps := maxi(3, roundi((y1 - y0) / DIAG_STEP))
	var first := b.pieces.size()
	Members.member(b, "brace", func(): b.with_mat("steel", func():
		var du := (u1 - u0) / steps
		var dy := (y1 - y0) / steps
		var lap := maxf(sec * 0.5, 0.07)
		for k in steps:
			var u := minf(u0 + k * du, u0 + (k + 1) * du)
			var y := y0 + k * dy
			var w := absf(du) + lap
			if along_x:
				b.box("beam", u - lap / 2, y, plane - sec / 2, w, dy, sec)
			else:
				b.box("beam", plane - sec / 2, y, u - lap / 2, sec, dy, w), true), "gusset")
	# Drawn (and colliding, once it falls) as one straight tube of the band's section along the diagonal, not a stair
	# of plates. It still carries weight as its stair of boxes does: the diagrid is the tower's main structure, and
	# its checks (tests/check_towers.gd) are tuned to that.
	var d := Vector3(u1 - u0, y1 - y0, 0.0) if along_x else Vector3(0.0, y1 - y0, u1 - u0)
	for k in range(first, b.pieces.size()):
		b.pieces[k].axis = d.normalized()
		b.pieces[k].bar = Vector3(d.length() / steps, sec * 0.8, sec)
		b.pieces[k].section = "CHS 323.9x16"


## A diagrid on one face: a cast steel node at each crossing and diagonals between them, the lattice of diamonds that
## carries the floors' edges down and keeps the tower square. The face runs from u0 to u1 along x (along_x, the band
## from plane to plane + out * DIAG_SEC) or along z, k diamonds across it. levels: each row of nodes as [bottom, top,
## shift] (shift: how far along the face that row is set over, for a leaning tower; the nodes on even rows stand at the
## k + 1 points across the face, those on odd rows at the k midpoints, so each diamond is two rows tall). Returns the
## nodes made: [level, u] -> piece.
static func diagrid_face(b: Structure.Builder, along_x: bool, plane: float, out: float, u0: float, u1: float, k: int, levels: Array, odd := false) -> Dictionary:
	var w := (u1 - u0) / k
	var c := plane + out * DIAG_SEC / 2
	var nodes := {}
	var at := func(m: int) -> Array:
		var row: Array = []
		var shift: float = levels[m][2]
		if (m % 2 == 0) != odd:
			for i in k + 1:
				row.append(clampf(u0 + i * w, u0 + NODE_U / 2, u1 - NODE_U / 2) + shift)
		else:
			for i in k:
				row.append(u0 + (i + 0.5) * w + shift)
		return row
	var rows: Array = []
	for m in levels.size():
		rows.append(at.call(m))
	b.with_mat("steel", func():
		for m in levels.size():
			var y0: float = levels[m][0]
			var y1: float = levels[m][1]
			for u: float in rows[m]:
				Members.member(b, "column", func():
					var n: Structure.Piece
					if along_x:
						n = b.box("block", u - NODE_U / 2, y0, c - DIAG_SEC / 2, NODE_U, y1 - y0, DIAG_SEC, -1.0, y0 < b.ground + 0.001)
					else:
						n = b.box("block", c - DIAG_SEC / 2, y0, u - NODE_U / 2, DIAG_SEC, y1 - y0, NODE_U, -1.0, y0 < b.ground + 0.001)
					nodes[[m, u]] = n, "welded"), true)
	# The diagonals: from each node up to the nearest node on either side in the row above.
	for m in levels.size() - 1:
		var ya: float = levels[m][1]
		var yb: float = levels[m + 1][0]
		for ua: float in rows[m]:
			for ub: float in rows[m + 1]:
				var d := ub - ua - (float(levels[m + 1][2]) - float(levels[m][2]))
				if absf(d) > w * 0.75 or absf(d) < 0.1:
					continue
				var dir := signf(ub - ua)
				diagonal(b, along_x, c, ua + dir * NODE_U / 4, ya, ub - dir * NODE_U / 4, yb)
	return nodes


## Twin steel towers whose structure is on the outside: each wrapped in a diagrid, a lattice of steel diagonals meeting
## at cast nodes every two storeys, which carries the edges of the floors and keeps the tower square, round a slim
## concrete core of stair and lift walls that carries the middle of the floors. No columns inside: the floors span
## from the core to the lattice. Glass is set back behind the diagonals, and planters line the edges of every few
## floors. One tower is taller than the other; a glazed lobby of one storey joins them at the street. A diagonal lost
## (or a node) passes its load round the diamond to the ones beside it, so a single cut leaves the tower standing; cut
## across a whole face and the lattice unzips up that face.
static func diagrid(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "steel_diagrid", Members.pick_redundancy(rng, "diagrid"), "piles")
	var gap := 2.6
	var Wt := snappedf(minf((lot.x - 0.6 - gap) / 2, 7.0), 0.1)
	var Dt := snappedf(minf(lot.y - 0.6, 11.0), 0.1)
	var G := 4.4
	var H := 3.4
	var T := 0.25
	var M := rng.randi_range(6, 7)            # the taller tower's height in diamonds (two storeys each)
	var heights := [M, M - rng.randi_range(1, 2)]
	var Wc := 2.6
	var Dc := 3.4 if Dt >= 10.0 else 3.0
	var green := [0x4f7a3a, 0x5d8a43, 0x3f6b33]
	var floors: Array = []
	var shapes: Array = []
	for s in 2 * M:
		floors.append({"y0": y_of(s, G, H, T), "h": h_of(s, G, H), "ground": s == 0})
		shapes.append([])
	var top := 0.0
	for t in 2:
		var cx := (Wt + gap) / 2 * (-1.0 if t == 0 else 1.0)
		var Mt: int = heights[t]
		var S := 2 * Mt                         # storeys
		# The node rows: on the ground, then centred on every second floor slab up to the roof.
		var levels: Array = [[0.0, 0.6, 0.0]]
		for m in range(1, Mt + 1):
			var yc := y_of(2 * m, G, H, T) - T / 2
			levels.append([yc - NODE_H / 2, yc + NODE_H / 2, 0.0])
		var xi := Wt / 2 - DIAG_SEC                 # the slab's edge, inside the lattice
		var zi := Dt / 2 - DIAG_SEC
		var odd := t == 1
		diagrid_face(b, true, Dt / 2, -1.0, cx - xi, cx + xi, 2, levels, odd)
		diagrid_face(b, true, -Dt / 2, 1.0, cx - xi, cx + xi, 2, levels, odd)
		diagrid_face(b, false, cx + Wt / 2, -1.0, -Dt / 2, Dt / 2, 3, levels, not odd)
		diagrid_face(b, false, cx - Wt / 2, 1.0, -Dt / 2, Dt / 2, 3, levels, not odd)
		var solid := Rect2(cx - Wc / 2, -Dc / 2, Wc, Dc)
		var zs := cut_lines(-zi, zi, [-Dc / 2, Dc / 2], 1.7)
		var rows := rows_of(zs, func(z0: float, z1: float) -> Array:
			if (z0 + z1) / 2 > -Dc / 2 and (z0 + z1) / 2 < Dc / 2:
				return less(cx - xi, cx + xi, cx - Wc / 2, cx + Wc / 2)
			return [[cx - xi, cx + xi]])
		var faces := envelope(rows, solid)
		for s in S:
			var y0 := y_of(s, G, H, T)
			var h := h_of(s, G, H)
			core(b, cx - Wc / 2, -Dc / 2, Wc, Dc, y0, h + T, 0.25, true)
			row_slab(b, rows, y0 + h, T, 1.8)
			# A steel ring girder under the slab's edge all round, welded to the nodes and diagonals it passes: the
			# floor rests on it and it hangs the floor's edge on the lattice.
			ring(b, cx - xi, cx + xi, -zi, zi, y0 + h, RING_D, RING_W)
			glaze(b, faces, y0, h - RING_D - 0.03, RING_W + 0.03)
			# Planters along the front and back edges, between the glass and the lattice, every third floor.
			if s % 3 == 2:
				b.with_mat("wood", func():
					for z in [zi - 0.11, -zi + 0.01]:
						var p := b.box("board", cx - xi + RING_W + 0.15, y0, z, 2 * xi - 2 * RING_W - 0.3, 0.55, 0.1)
						p.trim = true
						p.paint = green[s % green.size()])
			shapes[s].append_array(ring_rects(xi, zi, 0.0, solid, RING_W + 0.25).map(func(q: Rect2): return Rect2(q.position + Vector2(cx, 0), q.size)))
		var roof := y_of(S, G, H, T)
		Members.deck(b, cx - Wc / 2 + 0.25, -Dc / 2 + 0.25, Wc - 0.5, Dc - 0.5, roof - T, T, 1, 1)
		plant(b, cx - Wc / 2 + 0.25, -Dc / 2 + 0.25, Wc - 0.5, 1.6, roof, rng, cx + Wt / 2 - DIAG_SEC - 0.4)
		top = maxf(top, roof)
		core_raft(b, cx - Wc / 2, -Dc / 2, Wc, Dc)
		# A pile cap under every ground node.
		var rel := func(p: Structure.Piece) -> Vector3: return p.pos - b.origin
		var caps: Array = []
		for p in b.pieces:
			var r: Vector3 = rel.call(p)
			if p.role == "column" and p.mat == "steel" and p.pos.y < 0.5 and absf(r.x - cx) < Wt / 2 + 0.01:
				caps.append(Rect2(r.x - p.size.x / 2, r.z - p.size.z / 2, p.size.x, p.size.z))
		for q: Rect2 in caps:
			Members.pile_cap(b, q.position.x - 0.15, q.position.y - 0.15, q.size.x + 0.3, q.size.y + 0.3, 1.1)
	# The lobby between the towers at the street: a steel frame of one storey, glass front and back, its roof on the
	# lattices either side and two columns.
	var ld := Dt * 0.6
	var lx := gap / 2
	b.with_mat("steel", func():
		for z in [-ld / 2, ld / 2 - 0.3]:
			col(b, 0.0, z + 0.15, 0.3, 0.0, G, 2), true)
	Members.member(b, "deck", func(): b.with_mat("concrete", func():
		for k in 2:
			b.box("board", -lx + k * lx, G, -ld / 2, lx, T, ld)))
	b.with_mat("glass", func():
		for z in [ld / 2 - 0.1, -ld / 2 + 0.02]:
			b.box("board", -lx, 0.0, z, lx - 0.15, G - 0.03, GLASS_T)
			b.box("board", 0.15, 0.0, z, lx - 0.15, G - 0.03, GLASS_T))
	Buildings.footing(b, -0.35, -ld / 2 - 0.2, 0.7, 0.7)
	Buildings.footing(b, -0.35, ld / 2 - 0.5, 0.7, 0.7)
	# The stair in front of the taller tower's core (the towers are too slim for one beside it).
	var stair := Rect2(-(Wt + gap) / 2 - 1.2, Dc / 2 + 0.05, 2.4, 2.5)
	fit(b, 2 * Wt + gap, Dt, floors, shapes, stair, 0.0)
	Buildings.fixtures(b, "panel", 3.2, 0.55, 200)
	return {"structure": b.finish(name, "Twin diagrid towers"), "size": Vector3(2 * Wt + gap, top + 2.2, Dt),
		"drop_y": G + T + 1.2, "kind": "diagrid", "storeys": 2 * M, "basement": 0, "frame": "steel diagrid"}


# ------------------------------------------------------------------ the leaning towers and their bridge

## Two steel towers that lean toward each other, each storey set over toward the other tower by a little, joined over
## their top two storeys by a bridge that runs across the gap between them and cantilevers out over the street in front.
## Each tower has a concrete core (stepped with it) and columns along its sides, and a diagrid on its front and back
## faces carrying the floor edges; ring girders under every floor edge. The bridge is framed in deep welded girders on
## every line, X braced in the bays that reach out over the street, its front face a diagrid of its own. Neither
## tower is quite stable alone at the top: each leans on the other through the bridge. Cut one tower's legs and it
## hangs off the bridge until the bridge and the other tower go over its way.
static func leaning(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	# A bridge out over the street is engineered to hang on: always tied through (its floors reach further).
	Members.design(b, "steel_diagrid_linked", "robust", "piles")
	var X0 := snappedf((lot.x - 0.6) / 2, 0.1)
	var Wt := snappedf(minf(5.2, X0 - 1.4), 0.1)
	var Dl := snappedf(minf(lot.y - 0.6, 12.4), 0.1)
	var C := clampf(Dl - 8.2, 2.0, 3.6)       # how far the bridge reaches out over the street past the towers' fronts
	var Dt := Dl - C
	var zb := -Dl / 2
	var zf := zb + Dt
	var zt := Dl / 2
	var G := 4.4
	var H := 3.3
	var T := 0.25
	var Sb := 2 * rng.randi_range(4, 5)       # the first storey of the bridge (even: the lattice's top row is its floor)
	var N := Sb + 2                           # storeys in all
	var gap0 := 2 * X0 - 2 * Wt
	var lean := snappedf(clampf((gap0 - 1.0) / (2 * Sb), 0.08, 0.2), 0.01)
	var CW := 0.5
	var Wc := 2.4
	var Dc := 2.6
	var zc := zf - DIAG_SEC - 2.0 - Dc        # the cores' back walls
	var sh := func(s: int) -> float: return minf(s, Sb) * lean
	# Each tower's extent along x on storey s.
	var span := func(t: int, s: int) -> Vector2:
		if t == 0:
			return Vector2(-X0 + sh.call(s), -X0 + Wt + sh.call(s))
		return Vector2(X0 - Wt - sh.call(s), X0 - sh.call(s))
	var cores := func(s: int) -> Array:
		var out: Array = []
		for t in 2:
			var e: Vector2 = span.call(t, s)
			out.append(Rect2((e.x + e.y) / 2 - Wc / 2, zc, Wc, Dc))
		return out
	var zi0 := zb + DIAG_SEC
	var zi1 := zf - DIAG_SEC
	# The slab over storey s: the towers' floors, or from the bridge's floor up the bridge's (towers, gap and the
	# reach out front). The bridge's floor is also the lattice's top row of nodes: over the towers, its strip in the
	# band of the front lattice is left to the nodes.
	var plan := func(s: int, towers_only: bool) -> Array:
		var cs: Array = cores.call(s)
		var bridge := s >= Sb - 1 and not towers_only
		var z1 := zt - DIAG_SEC if bridge else zi1
		var zs := cut_lines(zi0, z1, [zc, zc + Dc, zi1, zf] if bridge else [zc, zc + Dc], 1.7)
		return rows_of(zs, func(a: float, e: float) -> Array:
			var mid := (a + e) / 2
			var parts: Array = []
			if bridge and not (s == Sb - 1 and mid > zi1 and mid < zf):
				var l: Vector2 = span.call(0, s)
				var r: Vector2 = span.call(1, s)
				parts = [[l.x, r.y]]
			elif bridge:
				parts = [[float(span.call(0, s).y), float(span.call(1, s).x)]]
			else:
				for t in 2:
					var e2: Vector2 = span.call(t, s)
					parts.append([e2.x, e2.y])
			if mid > zc and mid < zc + Dc:
				var next: Array = []
				for pt in parts:
					var bits: Array = [pt]
					for q: Rect2 in cs:
						var nb: Array = []
						for bt in bits:
							nb.append_array(less(bt[0], bt[1], q.position.x, q.end.x))
						bits = nb
					next.append_array(bits)
				parts = next
			return parts)
	var floors: Array = []
	var shapes: Array = []
	for s in N:
		var y0 := y_of(s, G, H, T)
		var h := h_of(s, G, H)
		var top := y0 + h
		var cs: Array = cores.call(s)
		for q: Rect2 in cs:
			core(b, q.position.x, q.position.y, q.size.x, q.size.y, y0, h + T, 0.3, true)
		# Columns along each tower's sides, just inside the ring girders.
		b.with_mat("steel", func():
			for t in 2:
				var e: Vector2 = span.call(t, s)
				for x in [e.x + BRIDGE_IN, e.y - BRIDGE_IN]:
					for z in [lerpf(zi0, zi1, 0.3), lerpf(zi0, zi1, 0.7)]:
						# Under the bridge's frame a column stops under its girder.
						col(b, x, z, CW, y0, h - (RING_D if s >= Sb - 1 else 0.0), 3 if s == 0 else 1), true)
		var rows: Array = plan.call(s, false)
		row_slab(b, rows, top, T, 1.8)
		if s < Sb - 1:
			for t in 2:
				var e: Vector2 = span.call(t, s)
				ring(b, e.x, e.y, zi0, zi1, top, RING_D, RING_W)
		else:
			_bridge_frame(b, span.call(0, s), span.call(1, s), zi0, zf, zt - DIAG_SEC, top, s == Sb - 1)
		# Glass on the line of the floor over each storey (the towers', or the bridge's), under the ring girders.
		var ceiling: Array = plan.call(s, s < Sb)
		var faces := envelope(ceiling)
		faces = faces.filter(func(f): return not _against_core(f, cs))
		glaze(b, faces, y0, h - RING_D - 0.03, RING_W + 0.03)
		# The cantilevered bays of the bridge are X braced in the planes of its girders along z.
		if s >= Sb:
			var l: Vector2 = span.call(0, s)
			var r: Vector2 = span.call(1, s)
			for x in [l.x + 0.55, l.y - 0.67, r.x + 0.55, r.y - 0.67]:
				Members.x_brace(b, false, x, zf + RING_W + 0.05, zt - DIAG_SEC - 0.55, y0, top - RING_D, 0.12, 1.0)
		floors.append({"y0": y0, "h": h, "ground": s == 0})
		shapes.append(_leaning_rooms(s, Sb, span, cs, zi0, zi1, zt - DIAG_SEC))
	# The lattices: on each tower's front and back faces up to the bridge's floor, each row of nodes centred on every
	# second floor and set over with the lean; and across the bridge's front, from its floor to its roof.
	for t in 2:
		var dir := 1.0 if t == 0 else -1.0
		var levels: Array = [[0.0, 0.6, 0.0]]
		for m in range(1, Sb / 2 + 1):
			var yc := y_of(2 * m, G, H, T) - T / 2
			# The row sits on the slab over storey 2m - 1, so it is set over as that storey is.
			levels.append([yc - NODE_H / 2, yc + NODE_H / 2, dir * float(sh.call(2 * m - 1))])
		var e0: Vector2 = span.call(t, 0)
		diagrid_face(b, true, zf, -1.0, e0.x, e0.y, 2, levels, t == 1)
		diagrid_face(b, true, zb, 1.0, e0.x, e0.y, 2, levels, t == 1)
	# Across the bridge's front, out over the street, a screen of fins fixed to its edge in front of the
	# glass, slanted in steps the way the lattice runs (they hang off the floors: the bridge's edge carries no lattice
	# of its own, it is the girders' tip).
	var lb: Vector2 = span.call(0, Sb)
	var rb: Vector2 = span.call(1, Sb)
	# Steel fins (painted pale): aluminium ones would be further out from the towers than that light metal reaches.
	b.with_mat("steel", func():
		for s in range(Sb, N):
			var y0 := y_of(s, G, H, T)
			var h := h_of(s, G, H)
			var n := maxi(4, roundi((rb.y - lb.x) / 1.6))
			for k in n:
				var u := lerpf(lb.x + 0.3, rb.y - 0.5, (k + (0.5 if s % 2 == 0 else 0.0)) / n)
				var fin := b.box("board", u, y0 - T, zt - DIAG_SEC, 0.18, h + T, 0.12)
				fin.trim = true
				fin.paint = 0xcfd3d6
				# Welded to the tip girders: they reach out as far as the girders they are fixed to.
				fin.role = "girder"
				fin.member = b.members
				b.members += 1)
	var roof := y_of(N, G, H, T)
	var c0: Rect2 = cores.call(N - 1)[0]
	for q: Rect2 in cores.call(N - 1):
		Members.deck(b, q.position.x + 0.3, q.position.y + 0.3, q.size.x - 0.6, q.size.y - 0.6, roof - T, T, 1, 1)
	plant(b, c0.position.x + 0.3, c0.position.y + 0.3, c0.size.x - 0.6, 1.8, roof, rng)
	# Piles: a raft under each core, a cap under each column and each of the lattices' feet.
	var caps: Array = []
	for p in b.pieces:
		var r: Vector3 = p.pos - b.origin
		if p.mat == "steel" and p.role == "column" and p.pos.y - p.size.y / 2 < 0.01 and r.y > 0.0:
			caps.append(Rect2(r.x - p.size.x / 2, r.z - p.size.z / 2, p.size.x, p.size.z))
	for q: Rect2 in caps:
		Members.pile_cap(b, q.position.x - 0.15, q.position.y - 0.15, q.size.x + 0.3, q.size.y + 0.3, 1.1)
	for q: Rect2 in cores.call(0):
		core_raft(b, q.position.x, q.position.y, q.size.x, q.size.y, 1.4, 0.25)
	var stair := Rect2(-X0 + sh.call(Sb) + RING_W + 0.6, zi0 + RING_W + 0.3, 2.4, 2.6)
	fit(b, 2 * X0, Dl, floors, shapes, stair, CW)
	Buildings.fixtures(b, "panel", 3.2, 0.55, 200)
	return {"structure": b.finish(name, "Leaning towers joined by a bridge"), "size": Vector3(2 * X0, roof + 2.2, Dl),
		"drop_y": G + T + 1.2, "kind": "leaning", "storeys": N, "basement": 0, "frame": "leaning steel diagrid"}


## Whether a face of a plan lies against one of the cores (its glass would stand in the core's wall).
static func _against_core(f: Dictionary, cores: Array) -> bool:
	for q: Rect2 in cores:
		var mid: float = (f.a0 + f.a1) / 2
		var pt := Vector2(f.plane, mid) if f.x else Vector2(mid, f.plane)
		if q.grow(0.06).has_point(pt):
			return true
	return false


const BRIDGE_IN := 0.7         ## how far in from a tower's side its columns and the bridge's girders along z stand


## The bridge's frame under one of its floors (its top at y): welded girders along x on the back edge, on the line of
## the towers' fronts and on the front edge, and along z on each tower's outer and inner sides, from the back to the
## front edge (the ones that reach out over the street are the cantilevers). On the bridge's own floor (`first`) the
## band of the towers' front lattices is left to their nodes.
static func _bridge_frame(b: Structure.Builder, l: Vector2, r: Vector2, z0: float, zf: float, z1: float, y: float, first: bool) -> void:
	b.with_mat("steel", func():
		for zz in [z0, zf, z1 - RING_W]:
			var n := maxi(1, ceili((r.y - l.x) / 3.0))
			for k in n:
				Members.girder(b, true, l.x + k * (r.y - l.x) / n, l.x + (k + 1) * (r.y - l.x) / n, zz + RING_W / 2, y, RING_D, RING_W, "welded")
		# Across the gap between the towers, two more girders along x, framing into the inner girders either side.
		for t in [1.0 / 3.0, 2.0 / 3.0]:
			Members.girder(b, true, l.y - BRIDGE_IN + RING_W / 2, r.x + BRIDGE_IN - RING_W / 2, lerpf(z0, zf, t), y, RING_D, RING_W, "welded")
		# The girders along z stand on the towers' side columns (which stop under them), so the frame has its own way
		# down besides the lattices' nodes.
		for x in [l.x + BRIDGE_IN, l.y - BRIDGE_IN, r.x + BRIDGE_IN, r.y - BRIDGE_IN]:
			for seg in [[z0 + RING_W, zf - (DIAG_SEC if first else 0.0)], [zf + RING_W, z1 - RING_W]]:
				var a: float = seg[0]
				var e: float = seg[1]
				var n := maxi(1, ceili((e - a) / 3.0))
				for k in n:
					Members.girder(b, false, a + k * (e - a) / n, a + (k + 1) * (e - a) / n, x, y, RING_D, RING_W, "welded"), true)


## The rooms of one storey of the leaning towers: each tower's ring of rooms round its core, and on the bridge's two
## storeys bands right across (back, front with the reach over the street) and the strips beside the cores.
static func _leaning_rooms(s: int, Sb: int, span: Callable, cores: Array, z0: float, zf: float, z1: float) -> Array:
	var i := RING_W + 0.3
	var out: Array = []
	var a: Rect2 = cores[0]
	var c: Rect2 = cores[1]
	if s < Sb:
		for t in 2:
			var e: Vector2 = span.call(t, s)
			var q: Rect2 = cores[t]
			out.append(Rect2(e.x + i, z0 + i, e.y - e.x - 2 * i, q.position.y - z0 - i))
			out.append(Rect2(e.x + i, q.end.y, e.y - e.x - 2 * i, zf - i - q.end.y))
			out.append(Rect2(e.x + i, q.position.y, q.position.x - e.x - i, q.size.y))
			out.append(Rect2(q.end.x, q.position.y, e.y - i - q.end.x, q.size.y))
	else:
		var x0: float = span.call(0, s).x + i
		var x1: float = span.call(1, s).y - i
		out.append(Rect2(x0, z0 + i, x1 - x0, a.position.y - z0 - i))
		out.append(Rect2(x0, a.end.y, x1 - x0, z1 - i - a.end.y))
		out.append(Rect2(x0, a.position.y, a.position.x - x0, a.size.y))
		out.append(Rect2(a.end.x, a.position.y, c.position.x - a.end.x, a.size.y))
		out.append(Rect2(c.end.x, a.position.y, x1 - c.end.x, a.size.y))
	return out.filter(func(q: Rect2): return q.size.x >= 1.2 and q.size.y >= 1.2)


# ------------------------------------------------------------------ the round tower of petals

const PETAL_STRIP := 0.6       ## how wide each strip of a balcony is (pieces are boxes: a curve is a run of strips)
const RAIL_T := 0.12           ## a balcony's upstand, cast with its edge
const RAIL_H := 1.0

## The balconies round a round floor: lobes (half discs of radius rp, centred on the floor's edge at each petal's
## angle) cut into strips PETAL_STRIP wide running out from the floor's edge, square to whichever axis the strip's part
## of the edge faces (so the strips on the sides run along x, those at the front and back along z, and none crosses
## the diagonals). Each strip is a cantilever cast into the floor's edge, its upstand along its outer end. at(x, z)
## gives the strip's floor height there (the parking decks' spiral). edge(dominant x?, along, sign) gives where the
## floor ends on that side at that line. Returns the strips made.
static func petals(b: Structure.Builder, centres: Array, rp: float, R: float, edge: Callable, at: Callable, T: float, paint: int, rails := true) -> Array:
	var made: Array = []
	var outer := func(along_x: bool, u: float, side: float) -> float:
		# How far out the lobes reach along the axis at u across it (-INF where none does).
		var best := -INF
		for c: Vector2 in centres:
			var cu := c.y if along_x else c.x       # the lobe's centre across the strip
			var cn := c.x if along_x else c.y       # and along it
			if signf(cn) != side:
				continue
			var d := absf(u - cu)
			if d < rp:
				best = maxf(best, absf(cn) + sqrt(rp * rp - d * d))
		return best
	for along_x in [true, false]:
		for side in [1.0, -1.0]:
			var n := ceili(2 * R / PETAL_STRIP)
			for k in n:
				var u0 := -R + k * 2 * R / n
				var u1 := u0 + 2 * R / n
				var um := (u0 + u1) / 2
				var reach: float = minf(outer.call(along_x, u0 + 0.05, side), outer.call(along_x, u1 - 0.05, side))
				if reach == -INF:
					continue
				# Out from the floor's edge, and never on the far side of the diagonal (the other axis's strips are there).
				var start: float = edge.call(along_x, u0, u1, side)
				# Never on the far side of the diagonal (the other axis's strips are there); a strip the diagonal
				# would start away from the floor's edge is left out, as it would touch no floor.
				if start < maxf(absf(u0), absf(u1)) - 0.001 or reach - start < 0.35:
					continue
				# Its height: the floor's where it meets it (on the spiral, the deck piece it is cast into).
				var y: float = at.call(Vector2(side * (start - 0.1), um) if along_x else Vector2(um, side * (start - 0.1)))
				var a: float = side * start
				var e: float = side * reach
				var old := b.mat
				b.mat = "concrete"
				var strip: Structure.Piece
				var m := b.members
				b.role = "deck"
				b.member = m
				b.members += 1
				if along_x:
					strip = b.box("board", minf(a, e), y, u0, absf(e - a), T, u1 - u0)
				else:
					strip = b.box("board", u0, y, minf(a, e), u1 - u0, T, absf(e - a))
				b.role = ""
				b.member = -1
				strip.paint = paint
				made.append(strip)
				if rails:
					# The upstand along the strip's outer end, standing on it.
					var r: Structure.Piece
					if along_x:
						r = b.box("board", e - (RAIL_T if side > 0 else 0.0), y + T, u0, RAIL_T, RAIL_H, u1 - u0)
					else:
						r = b.box("board", u0, y + T, e - (RAIL_T if side > 0 else 0.0), u1 - u0, RAIL_H, RAIL_T)
					r.trim = true
					r.paint = paint
					made.append(r)
				b.mat = old
	return made


## A round concrete tower on a core of stair and lift walls and a ring of columns, its floors flat slabs that run out
## all the way round into balconies shaped like petals, each a cantilever cast into the slab's edge with a white
## upstand on its rim. Under it a podium of parking decks that wind up round the core in one continuous spiral ramp:
## each part of a deck is a little higher than the part before it round the turn, so a car drives round and up,
## and one turn later is a deck higher. Over the podium an open storey of columns and plant, then the flats. The
## balconies hang on by their bars and tear off first in a blast; cut the ring of columns and the floors hang off the
## core until their weight, storey on storey, is more than the slab's edge can carry.
static func petal(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "rc_core_flat_slab", Members.pick_redundancy(rng, "petal"), "piles")
	var R := snappedf(minf(lot.x, lot.y) / 2 - 0.3, 0.1)     # out to the balconies' rims
	var rp := clampf(R * 0.18, 0.8, 1.1)                       # each petal's radius
	var Rs := R - rp                                           # the floor's own edge, where the petals are centred
	var C := 4.0 if Rs >= 4.6 else 3.6                         # the core, square
	var CW := 0.55
	var Rc := Rs - 0.9                                         # the ring of columns
	var ncol := 10 if Rs >= 4.6 else 8
	var npet := 14 if Rs >= 4.6 else 12
	var P := rng.randi_range(3, 4)                             # turns of the parking spiral
	var A := rng.randi_range(8, 11)                            # storeys of flats
	var G := 3.4                                               # the street storey, under the spiral's first turn
	var Tp := 0.35                                             # the parking decks
	var Lp := 3.0                                              # one turn of the spiral climbs this much
	var H := 3.0
	var T := 0.28
	var white := 0xeeebe4
	var solid := Rect2(-C / 2, -C / 2, C, C)
	var turn0 := Members.own_rng(rng, "petal").randf() * TAU
	var centres: Array = []
	for k in npet:
		# Half a petal round from the spiral's foot, so the ramp's step falls between two petals.
		var t := turn0 + TAU * (k + 0.5) / npet
		centres.append(Vector2(cos(t), sin(t)) * Rs)
	var zs := cut_lines(-Rs, Rs, [-C / 2, C / 2], 1.3)
	# Each row reaches as far as the circle does three quarters of the way to its outer edge, so the steps of the
	# outline sit on the circle on average (the outermost rows would vanish if they stopped at their outer edge).
	var rows := rows_of(zs, func(z0: float, z1: float) -> Array:
		var zm := maxf(absf(z0), absf(z1)) - 0.25 * (z1 - z0)
		var x := sqrt(maxf(Rs * Rs - zm * zm, 0.0))
		if (z0 + z1) / 2 > -C / 2 and (z0 + z1) / 2 < C / 2:
			return less(-x, x, -C / 2, C / 2)
		return [[-x, x]])
	# Where the floor ends on one side, across the band from u0 to u1 (for the petals' strips): along x, the furthest
	# out of the rows the band crosses; along z, the furthest out row over that band of x.
	var edge := func(along_x: bool, u0: float, u1: float, side: float) -> float:
		var far := 0.0
		for r in rows:
			var x1: float = r.spans[-1][1] if side > 0 else -float(r.spans[0][0])
			if along_x:
				if r.z1 > u0 + 0.001 and r.z0 < u1 - 0.001:
					far = maxf(far, x1)
			else:
				# Any row reaching into the band of x.
				for sp in r.spans:
					if float(sp[1]) > u0 + 0.001 and float(sp[0]) < u1 - 0.001:
						far = maxf(far, r.z1 if side > 0 else -float(r.z0))
		return far
	# The ring of columns, each moved to the middle of the row it falls in, and every row cut either side of the
	# columns in it, so each column stands squarely under one piece of every deck and floor.
	var cols: Array = []
	for k in ncol:
		var t := turn0 + TAU * (k + 0.5) / ncol
		var c := Vector2(cos(t), sin(t)) * Rc
		for r in rows:
			if c.y >= r.z0 and c.y < r.z1:
				c.y = (r.z0 + r.z1) / 2
				# Inside the row's span, clear of its end.
				for sp in r.spans:
					if c.x > float(sp[0]) - 0.6 and c.x < float(sp[1]) + 0.6:
						c.x = clampf(c.x, float(sp[0]) + CW / 2 + 0.15, float(sp[1]) - CW / 2 - 0.15)
		var near := false
		for o: Vector2 in cols:
			if o.distance_to(c) < 1.6:
				near = true
		if not near:
			cols.append(c)
	for r in rows:
		var cuts: Array = []
		for c: Vector2 in cols:
			if c.y > r.z0 and c.y < r.z1:
				cuts.append_array([c.x - CW / 2 - 0.3, c.x + CW / 2 + 0.3])
		r["cuts"] = cuts
	# The spiral: how far round the turn a point is (0 to 1, starting at the ramp's foot), and so its deck's height.
	var round_of := func(p: Vector2) -> float:
		return fposmod(atan2(p.y, p.x) - turn0, TAU) / TAU
	var deck_y := func(level: int, p: Vector2) -> float:
		return G + (level - 1 + float(round_of.call(p))) * Lp
	var mid := func(q: Structure.Piece) -> Vector2: return Vector2(q.pos.x - b.origin.x, q.pos.z - b.origin.z)
	# The street storey's core, then a length of core for each turn of the spiral.
	core(b, -C / 2, -C / 2, C, C, 0.0, G, 0.3, true)
	for L in range(1, P + 1):
		core(b, -C / 2, -C / 2, C, C, G + (L - 1) * Lp, Lp, 0.3, true)
	var yF := G + P * Lp                       # the underside of the first flat floor, over the spiral's last turn
	# The parking decks: the plan's rows and the petals, each piece set at the spiral's height at its middle. The last
	# turn stops where it would come too close under the flat floor over it (the ramp runs out onto that floor).
	var gone := {}
	var first_deck := b.pieces.size()
	for L in range(1, P + 1):
		var made := row_slab(b, rows, 0.0, Tp, 2.0)
		for q: Structure.Piece in made:
			q.pos.y += float(deck_y.call(L, mid.call(q)))
			q.anchored = false
			if L == P and yF - (q.pos.y + Tp / 2) < 1.4:
				gone[q] = true
		var lvl := L
		# A petal's strip is cast at the height of the deck piece it runs out of.
		var height_at := func(p: Vector2) -> float:
			for q: Structure.Piece in made:
				var r := q.pos - b.origin
				if absf(p.x - r.x) <= q.size.x / 2 + 0.001 and absf(p.y - r.z) <= q.size.z / 2 + 0.001:
					return q.pos.y - Tp / 2
			return deck_y.call(lvl, p)
		for q: Structure.Piece in petals(b, centres, rp, R, edge, height_at, Tp, white):
			q.anchored = false
			if L == P and not q.trim and yF - (q.pos.y + Tp / 2) < 1.4:
				gone[q] = true
	# Each column of the ring stands under the same row piece on every turn (the turns repeat one plan, a turn's height
	# apart): from the street (or the deck under) up to that piece, and from the last deck it meets up to the flat floor.
	var over := func(c: Vector2, L: int) -> Structure.Piece:
		for k in range(first_deck, b.pieces.size()):
			var q := b.pieces[k]
			if q.trim or q.size.y > Tp + 0.01:
				continue
			var r := q.pos - b.origin
			if absf(c.x - r.x) < q.size.x / 2 - CW / 2 + 0.01 and absf(c.y - r.z) < q.size.z / 2 - CW / 2 + 0.01:
				var turn := roundi((r.y - Tp / 2 - G - float(round_of.call(Vector2(r.x, r.z))) * Lp) / Lp) + 1
				if turn == L:
					return q
		return null
	# Along the ramp's step (where one turn's deck ends a turn above the next one's start) the deck has no neighbour
	# to lean on, so each piece there gets a column of its own, as a real ramp has along its edge. Columns stand at
	# pieces' middles; the turns repeat one plan, so a column under a piece on one turn is under it on every turn.
	var props: Array = cols.duplicate()
	for q: Structure.Piece in b.pieces.slice(first_deck):
		if q.trim or q.size.y > Tp + 0.01 or q.role != "deck" or q.size.x < CW + 0.1 or q.size.z < CW + 0.1:
			continue
		var c: Vector2 = mid.call(q)
		var f: float = round_of.call(c)
		# And so does each piece of the decks' outer edge, outside the ring: an open deck's edge has its own columns.
		var outer := c.length() > Rc + 0.4
		var foot := Rect2(c.x - CW / 2, c.y - CW / 2, CW, CW)
		if (f > 0.12 and f < 0.88 and not outer) or foot.grow(0.05).intersects(solid) or c.length() > Rs:
			continue
		# Unless it has one under it already, or another stands too close to fit one.
		var clear := true
		for o: Vector2 in props:
			var r := q.pos - b.origin
			if (absf(o.x - r.x) < q.size.x / 2 and absf(o.y - r.z) < q.size.z / 2) or o.distance_to(c) < CW + 0.2:
				clear = false
		if clear:
			props.append(c)
	b.with_mat("concrete", func():
		for c: Vector2 in props:
			var below := 0.0
			var last: Structure.Piece = null
			for L in range(1, P + 1):
				var q: Structure.Piece = over.call(c, L)
				if q == null or gone.has(q):
					continue
				var under := q.pos.y - Tp / 2
				col(b, c.x, c.y, CW, below, under - below, 3 if below == 0.0 else 1)
				below = under + Tp
				last = q
			col(b, c.x, c.y, CW, below, yF - below, 1), true)
	# The flat storeys: an open storey of columns and plant over the podium, then the flats.
	var floors: Array = []
	var shapes: Array = []
	var y := yF
	for j in A + 1:
		var s_top := y + T                    # this storey's floor
		row_slab(b, rows, y, T, 2.0)
		petals(b, centres, rp, R, edge, func(p: Vector2) -> float: return y, T, white, j > 0)
		core(b, -C / 2, -C / 2, C, C, y, T + H, 0.3, true)
		if j < A:
			b.with_mat("concrete", func():
				for c: Vector2 in cols:
					col(b, c.x, c.y, CW, s_top, H, 1), true)
			if j > 0:
				glaze(b, envelope(rows, solid), s_top, H - 0.03, 0.05)
				floors.append({"y0": s_top, "h": H, "ground": false})
				shapes.append(disc_rects(Rs, C, 0.25))
			else:
				# The open storey: glass set well back behind the columns, plant round the core.
				var inner := rows_of(cut_lines(-Rs + 1.6, Rs - 1.6, [-C / 2, C / 2], 1.3), func(z0: float, z1: float) -> Array:
					var x := sqrt(maxf((Rs - 1.6) * (Rs - 1.6) - maxf(z0 * z0, z1 * z1), 0.0))
					if (z0 + z1) / 2 > -C / 2 and (z0 + z1) / 2 < C / 2:
						return less(-x, x, -C / 2, C / 2)
					return [[-x, x]])
				glaze(b, envelope(inner, solid), s_top, H - 0.03, 0.0)
		y += T + H
	var roof := y - H
	plant(b, -C / 2 + 0.3, -C / 2 + 0.3, C - 0.6, 1.8, roof, rng)
	Members.deck(b, -C / 2 + 0.3, -C / 2 + 0.3, C - 0.6, C - 0.6, roof - T, T, 1, 1)
	# Take out the last turn's pieces that ran out under the flat floor, and the upstands on them.
	var keep_all: Array[Structure.Piece] = []
	for p in b.pieces:
		if gone.has(p):
			continue
		if p.trim and p.paint == white:
			var on_gone := false
			for q in gone:
				var g: Structure.Piece = q
				if absf(p.pos.x - g.pos.x) < g.size.x / 2 and absf(p.pos.z - g.pos.z) < g.size.z / 2 and absf(p.pos.y - p.size.y / 2 - (g.pos.y + g.size.y / 2)) < 0.01:
					on_gone = true
					break
			if on_gone:
				continue
		keep_all.append(p)
	b.pieces = keep_all
	for k in b.pieces.size():
		b.pieces[k].id = b.id_base + k
	core_raft(b, -C / 2, -C / 2, C, C, 1.4, 0.0)
	var caps: Array = []
	for c: Vector2 in props:
		# A column too close to the core, or to another column, for a cap of its own stands on the street (the
		# piles under its neighbour's cap or the core's raft carry it).
		var q := Rect2(c.x - CW / 2 - 0.2, c.y - CW / 2 - 0.2, CW + 0.4, CW + 0.4)
		if q.intersects(solid) or caps.any(func(o: Rect2): return o.intersects(q)):
			continue
		caps.append(q)
		cap_under(b, c.x, c.y, CW, 0.2)
	fit(b, 2 * R, 2 * R, floors, shapes, Rect2(C / 2 + 0.05, -C / 2 + 0.2, 2.4, 2.6), CW)
	Buildings.fixtures(b, "panel", 3.2, 0.55, 160)
	return {"structure": b.finish(name, "Round tower of petals"), "size": Vector3(2 * R, roof + 2.2, 2 * R),
		"drop_y": G + 1.2, "kind": "petal", "storeys": 1 + P + A, "basement": 0, "frame": "concrete core and ring"}
