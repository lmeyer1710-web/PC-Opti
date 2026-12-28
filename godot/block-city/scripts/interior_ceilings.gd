class_name InteriorCeilings
extends RefCounted
## Suspended ceilings and the ductwork above them. See interiors.gd for the plan each builder hands over.
##
## Offices, the hotel, shops and flats get a ceiling on every storey: mineral-fibre tiles in a grid, hung on thin steel
## rods a little under the floor above (or under its beams, where it has any), with air-conditioning ducts run in the
## space between. The car park, the warehouse and the church keep their bare soffits and roof trusses.
##
## Each panel covers a whole bay of the column grid (or what is left of it round the columns and walls), so a storey
## costs a handful of pieces rather than a piece a tile: the painted texture draws the 600 mm tiles and their grid.
## Panels, rods and ducts hang: the solver holds each up from the piece above it and passes none of their few kilos
## on, so they never overload anything, and they come down the moment what they hang from goes. The lights are set
## into the ceiling afterwards (Buildings.fixtures), under the panels, and the hidden wiring reaches them through the
## rods and panels, so a ceiling that falls takes its lights out with it.
##
## Everything is placed only where nothing is built yet: a partition wall, core or column that reaches the slab cuts
## the ceiling round it, and a rod goes only where it drops straight from a slab or beam to its panel through nothing.

const KINDS := ["hotel", "office", "shops", "apartments"]
## Pieces for ceilings, rods and ducts together in one building, at most.
const BUDGET := 300
const PANEL := 0.04          ## m: how thick a panel is (the tile and the grid it lies in)
const BELOW_SLAB := 0.45     ## m: the ceiling's top is at least this far under the slab above
const BELOW_BEAM := 0.05     ## m: and at least this far under the lowest beam inside the building
const MIN_ROOM := 2.4        ## m: no ceiling where it would leave less headroom than this
const MAX_SIDE := 6.0        ## m: the longest side of one panel (about a bay; longer runs are split)
const STRIP := 0.3           ## m: the narrowest strip of ceiling worth a panel of its own (beside a column)
const BIG := 0.8             ## m: a panel at least this wide both ways is a main panel; narrower is a strip
const ROD := 0.04            ## m: the hangers' thickness
const MIN_ROD := 0.03        ## m: the shortest hanger (a panel touching a beam would hang on it without one)
const DUCT_DENSITY := 0.08   ## t per cubic metre of a duct's box: sheet metal round air, not solid metal
const MIN_DUCT := 1.5        ## m: the shortest run of duct worth putting in
const MAX_DUCT := 6.0        ## m: ducts come in sections no longer than this
const DUCT_PAINT := 0x9ea4a8 ## galvanised grey
const ROD_PAINT := 0x2a2a2a


static func add(b: Structure.Builder, plan: Dictionary) -> void:
	if not plan.kind in KINDS:
		return
	var storeys: Array = []
	for f in plan.floors:
		var s := _storey(b, plan, f)
		if not s.is_empty():
			storeys.append(s)
	if storeys.is_empty():
		return
	_allot(storeys)
	for s in storeys:
		_build(b, s)


## Works out one storey's ceiling: its height, its panels (each with where its rods can go) and the ducts that could
## run above it. Returns {} where the storey gets no ceiling. Everything here is in the building's own coordinates.
static func _storey(b: Structure.Builder, plan: Dictionary, f: Dictionary) -> Dictionary:
	var y0: float = f.y0
	var top: float = y0 + f.h
	var W: float = plan.W
	var D: float = plan.D
	var wall: float = plan.wall
	var inner := Rect2(-W / 2 + wall, -D / 2 + wall, W - 2 * wall, D - 2 * wall)
	# What is built in the top part of the storey, as boxes in the building's coordinates: the only pieces a ceiling,
	# a rod or a duct can run into or hang from.
	var band: Array = []
	for p in b.pieces:
		var lo := p.pos - p.size / 2 - b.origin
		var hi := p.pos + p.size / 2 - b.origin
		if hi.y > y0 + 1.5 and lo.y < top + 0.05:
			band.append({"lo": lo, "hi": hi, "p": p})
	# The ceiling sits under the slab, and under the lowest beam inside the building (lintels in the outer walls don't
	# count: the ceiling stops at the wall).
	var soffit := top
	for e in band:
		var p: Structure.Piece = e.p
		if p.kind != "beam" or p.trim or p.hangs or p.mat == "glass":
			continue
		var c := Vector2((e.lo.x + e.hi.x) / 2, (e.lo.z + e.hi.z) / 2)
		if inner.has_point(c) and e.lo.y > y0 + 1.8 and e.lo.y < top - 0.01:
			soffit = minf(soffit, e.lo.y)
	var ctop := minf(top - BELOW_SLAB, soffit - BELOW_BEAM)
	var cbot := ctop - PANEL
	if cbot - y0 < MIN_ROOM:
		return {}
	var s := {"top": top, "ctop": ctop, "cbot": cbot, "panels": [], "ducts": [], "use_ducts": 0}
	# The ducts first, so the rods can keep clear of them.
	var core: Rect2 = plan.core
	s.ducts = _ducts(band, inner, core, top, ctop)
	var duct_boxes: Array = []
	for line in s.ducts:
		duct_boxes.append_array(line)
	# The panels: one a bay of the column grid, less whatever stands in the ceiling's way.
	# What is in the way is cut out a hair short of its faces, so a wall or core that only touches a bay's edge
	# doesn't shave a sliver off it.
	var cuts: Array = []
	if core.has_area():
		cuts.append(core.grow(-0.005))
	for e in band:
		if e.hi.y > cbot + 0.005 and e.lo.y < ctop - 0.005:
			cuts.append(Rect2(e.lo.x, e.lo.z, e.hi.x - e.lo.x, e.hi.z - e.lo.z).grow(-0.005))
	var ux := _lines(plan.xs, inner.position.x, inner.end.x)
	var uz := _lines(plan.zs, inner.position.y, inner.end.y)
	var rects: Array = []
	for i in ux.size() - 1:
		for j in uz.size() - 1:
			var cell := Rect2(ux[i], uz[j], ux[i + 1] - ux[i], uz[j + 1] - uz[j])
			var here := cuts.filter(func(c): return c.intersects(cell))
			for r in Generator.subtract_all([cell], here):
				if minf(r.size.x, r.size.y) >= STRIP - 0.01 and r.get_area() >= 0.25:
					rects.append(r)
	for r in _merge(rects):
		# At street level, no narrow strip along the outside walls: there it hangs from the very edge of the first
		# floor, over the shop fronts, and when the front is cut those strips (tested on the hotel) tipped the falling
		# floors out over the street instead of letting them come down into the building's own footprint.
		if f.ground and minf(r.size.x, r.size.y) < BIG and not inner.grow(-0.6).encloses(r):
			continue
		var spots := _rod_spots(band, duct_boxes, r, ctop)
		if not spots.is_empty():
			s.panels.append({"r": r, "spots": spots, "rods": 1, "use": false})
	return s


## Joins pieces of ceiling that share a whole edge, where the join is still no bigger than a panel should be: the
## strips left either side of a row of columns become one strip between them, and a strip beside a bay joins it.
## Two whole bays seldom join: together they are nearly always longer than MAX_SIDE.
static func _merge(rects: Array) -> Array:
	var out := rects.duplicate()
	var again := true
	while again:
		again = false
		for a in out.size():
			for c in range(a + 1, out.size()):
				var m := _joined(out[a], out[c])
				if m.has_area() and maxf(m.size.x, m.size.y) <= MAX_SIDE + 0.01:
					out[a] = m
					out.remove_at(c)
					again = true
					break
			if again:
				break
	return out


## The rect two rects make together when they share a whole edge, or an empty one.
static func _joined(a: Rect2, c: Rect2) -> Rect2:
	const E := 0.01
	if absf(a.position.y - c.position.y) < E and absf(a.end.y - c.end.y) < E:
		if absf(a.end.x - c.position.x) < E or absf(c.end.x - a.position.x) < E:
			return a.merge(c)
	if absf(a.position.x - c.position.x) < E and absf(a.end.x - c.end.x) < E:
		if absf(a.end.y - c.position.y) < E or absf(c.end.y - a.position.y) < E:
			return a.merge(c)
	return Rect2()


## Where the ceiling's panels divide: the column lines inside the building, and the bays split where they are longer
## than one panel should be.
static func _lines(grid: Array, a: float, e: float) -> Array:
	var cuts: Array = [a]
	for g in grid:
		if g > a + 0.5 and g < e - 0.5:
			cuts.append(g)
	cuts.append(e)
	cuts.sort()
	var out: Array = [a]
	for k in range(1, cuts.size()):
		var u0: float = cuts[k - 1]
		var u1: float = cuts[k]
		var n := ceili((u1 - u0) / MAX_SIDE - 0.001)
		for m in range(1, n):
			out.append(u0 + m * (u1 - u0) / n)
		out.append(u1)
	return out


## Up to two rod positions for a panel ({x, z, y: the underside it hangs from}), best first: spread along the panel's
## long side, falling back to other points where something is in the way.
static func _rod_spots(band: Array, ducts: Array, r: Rect2, ctop: float) -> Array:
	var along_x := r.size.x >= r.size.y
	var tries: Array = []
	for a in [0.25, 0.75, 0.5, 0.1, 0.9]:
		for c in [0.5, 0.25, 0.75]:
			tries.append(Vector2(a, c) if along_x else Vector2(c, a))
	var spots: Array = []
	for t in tries:
		# Kept clear of the panel's edges, so the joint is a real one.
		var x := clampf(r.position.x + r.size.x * t.x, r.position.x + 0.1, r.end.x - 0.1)
		var z := clampf(r.position.y + r.size.y * t.y, r.position.y + 0.1, r.end.y - 0.1)
		if spots.any(func(s): return Vector2(s.x - x, s.z - z).length() < 1.0):
			continue
		var h := _hang_from(band, ducts, x, z, ctop)
		if h > 0.0:
			spots.append({"x": x, "z": z, "y": h})
			if spots.size() == 2:
				break
	return spots


## The underside of what a rod at (x, z) would hang from, or -1 where it can't hang there. The lowest thing over the
## spot must be a slab or beam (never glass, trim, a light, a duct or anything else that hangs) that covers the rod
## well, at least MIN_ROD above the ceiling, and nothing may come between it and the ceiling.
static func _hang_from(band: Array, ducts: Array, x: float, z: float, ctop: float) -> float:
	const M := 0.07
	var low := INF
	var holds := false
	for e in band:
		if e.hi.y <= ctop + 0.005:
			continue
		if x + ROD / 2 + 0.01 <= e.lo.x or x - ROD / 2 - 0.01 >= e.hi.x or z + ROD / 2 + 0.01 <= e.lo.z or z - ROD / 2 - 0.01 >= e.hi.z:
			continue
		if e.lo.y < ctop + MIN_ROD:
			return -1.0
		var p: Structure.Piece = e.p
		var good: bool = x - M > e.lo.x and x + M < e.hi.x and z - M > e.lo.z and z + M < e.hi.z \
			and not (p.trim or p.hangs or p.mat == "glass" or p.mat == "fixture")
		if e.lo.y < low - 0.001:
			low = e.lo.y
			holds = good
		elif e.lo.y < low + 0.001 and good:
			holds = true
	if not holds:
		return -1.0
	for d in ducts:
		var box: AABB = d
		if x + ROD / 2 + 0.01 > box.position.x and x - ROD / 2 - 0.01 < box.end.x and z + ROD / 2 + 0.01 > box.position.z and z - ROD / 2 - 0.01 < box.end.z:
			return -1.0
	return low


## Duct runs for one storey: up to two straight lines of rectangular duct fixed under the slab, along whichever axis
## and offset leaves the longest runs clear of beams, cores and walls. Each line is a list of AABB sections.
static func _ducts(band: Array, inner: Rect2, core: Rect2, top: float, ctop: float) -> Array:
	var sizes := [Vector2(0.6, 0.3), Vector2(0.45, 0.25)]
	var lines: Array = []
	for along_x in [true, false]:
		for k in [0.3, 0.7, 0.5]:
			lines.append([along_x, k])
	var chosen: Array = []
	var taken: Array = []
	for sz in sizes:
		var w: float = sz.x
		var h: float = sz.y
		if top - h < ctop + 0.05:
			continue
		# What a duct this deep would run into: anything reaching into the top h of the storey, the ducts already
		# chosen, and the core.
		var blockers: Array = []
		for e in band:
			if e.hi.y > top - h + 0.005 and e.lo.y < top - 0.005:
				blockers.append([e.lo, e.hi])
		for line in chosen:
			for box in line:
				blockers.append([box.position, box.end])
		if core.has_area():
			blockers.append([Vector3(core.position.x, 0, core.position.y), Vector3(core.end.x, 0, core.end.y)])
		var best: Array = []
		var best_score := 0.0
		var best_line: Array = []
		for line in lines:
			var along_x: bool = line[0]
			var c: float = (inner.position.y + inner.size.y * line[1]) if along_x else (inner.position.x + inner.size.x * line[1])
			if taken.any(func(t): return t[0] == along_x and absf(t[1] - c) < 1.6):
				continue
			var a0: float = inner.position.x if along_x else inner.position.y
			var a1: float = inner.end.x if along_x else inner.end.y
			var spans: Array = [Vector2(a0 + 0.1, a1 - 0.1)]
			for bl in blockers:
				var lo: Vector3 = bl[0]
				var hi: Vector3 = bl[1]
				var c0: float = lo.z if along_x else lo.x
				var c1: float = hi.z if along_x else hi.x
				if c1 <= c - w / 2 - 0.05 or c0 >= c + w / 2 + 0.05:
					continue
				var u0: float = (lo.x if along_x else lo.z) - 0.05
				var u1: float = (hi.x if along_x else hi.z) + 0.05
				var next: Array = []
				for sp in spans:
					if u1 <= sp.x or u0 >= sp.y:
						next.append(sp)
						continue
					if u0 > sp.x:
						next.append(Vector2(sp.x, u0))
					if u1 < sp.y:
						next.append(Vector2(u1, sp.y))
				spans = next
			var boxes: Array = []
			var score := 0.0
			for sp in spans:
				var length: float = sp.y - sp.x
				if length < MIN_DUCT:
					continue
				var n := ceili(length / MAX_DUCT - 0.001)
				for m in n:
					var u: float = sp.x + m * length / n
					var l: float = length / n
					var box := AABB(Vector3(u, top - h, c - w / 2), Vector3(l, h, w)) if along_x else AABB(Vector3(c - w / 2, top - h, u), Vector3(w, h, l))
					if _fixed_under(band, box, top):
						boxes.append(box)
						score += l - 1.2
			if score > best_score:
				best_score = score
				best = boxes
				best_line = [along_x, c]
		if not best.is_empty():
			chosen.append(best)
			taken.append(best_line)
	return chosen


## Whether a duct section along `box` has a slab or beam right over it to be fixed to (not only a hole in the floor).
static func _fixed_under(band: Array, box: AABB, top: float) -> bool:
	for e in band:
		var p: Structure.Piece = e.p
		if absf(e.lo.y - top) > 0.01 or p.trim or p.hangs or p.mat == "glass" or p.mat == "fixture":
			continue
		var ox := minf(box.end.x, e.hi.x) - maxf(box.position.x, e.lo.x)
		var oz := minf(box.end.z, e.hi.z) - maxf(box.position.z, e.lo.z)
		if ox > 0.1 and oz > 0.1:
			return true
	return false


## Shares the budget out over the storeys: every main panel on one rod first, then the main duct line, then the
## strips beside columns and walls (the largest first), then a second rod for the larger panels, then the second duct
## line. Whatever the budget can't cover is left out, strips and second lines first.
static func _allot(storeys: Array) -> void:
	var left := BUDGET
	for s in storeys:
		for p in s.panels:
			if minf(p.r.size.x, p.r.size.y) >= BIG and left >= 2:
				p.use = true
				left -= 2
	for s in storeys:
		if s.ducts.size() > 0 and left >= s.ducts[0].size():
			s.use_ducts = 1
			left -= s.ducts[0].size()
	var strips: Array = []
	for s in storeys:
		for p in s.panels:
			if not p.use:
				strips.append(p)
	strips.sort_custom(func(a, c): return a.r.get_area() > c.r.get_area())
	for p in strips:
		if left >= 2:
			p.use = true
			left -= 2
	for s in storeys:
		for p in s.panels:
			if p.use and p.spots.size() > 1 and p.r.get_area() > 3.0 and left >= 1:
				p.rods = 2
				left -= 1
	for s in storeys:
		if s.use_ducts == 1 and s.ducts.size() > 1 and left >= s.ducts[1].size():
			s.use_ducts = 2
			left -= s.ducts[1].size()


## Puts one storey's ducts, panels and rods in.
static func _build(b: Structure.Builder, s: Dictionary) -> void:
	b.with_mat("aluminium", func():
		for k in s.use_ducts:
			for d in s.ducts[k]:
				var box: AABB = d
				var p := b.box("beam", box.position.x, box.position.y, box.position.z, box.size.x, box.size.y, box.size.z, DUCT_DENSITY)
				p.hangs = true
				p.paint = DUCT_PAINT)
	for pn in s.panels:
		if not pn.use:
			continue
		var r: Rect2 = pn.r
		b.with_mat("ceiling_tile", func():
			b.box("board", r.position.x, s.cbot, r.position.y, r.size.x, PANEL, r.size.y).hangs = true)
		b.with_mat("steel", func():
			for k in pn.rods:
				var sp: Dictionary = pn.spots[k]
				var rod := b.box("post", sp.x - ROD / 2, s.ctop, sp.z - ROD / 2, ROD, sp.y - s.ctop, ROD)
				rod.hangs = true
				rod.paint = ROD_PAINT)
