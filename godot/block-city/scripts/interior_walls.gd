class_name InteriorWalls
extends RefCounted
## Partition walls and doors between rooms, and stair and lift cores. See interiors.gd for the plan each builder hands over.
##
## Each storey is divided into rooms the way a building of its kind is: a hotel has a corridor down the middle with
## guest rooms either side; flats open off a hall on each floor, two bays to a flat, each divided in two where the
## budget allows; offices are open plan round a core of stair, lift and toilets, with a meeting room; shops have a shop
## floor on the street and stock rooms behind; a car park, a warehouse and a church have little more than a stair, an
## office or a vestry. A building of several storeys has a stair on every storey, one above the other, and the taller
## ones a lift.
##
## Partitions are plaster on studs (their own material, "plaster"): light and weak, and never load-bearing. Each one
## stands on its floor and stops a few centimetres short of everything that was built before it (the slab or the beams
## over it, columns, outer walls, glass), so no joint ties it to the structure: it can't hold a floor up once the
## columns under that floor are cut, and it falls with the floor it stands on. Partitions do meet one another, and the
## wall over each door stands on the wall beside it. Stairs are solid concrete steps, three to six to a flight, two
## flights and a half landing to a storey, standing on the floor and stopping short of the slab above like the
## partitions (there is no opening cut in the slab). Every piece goes only where nothing is built yet: a run is cut
## short round anything in its way.

## Partition thickness (m): board on both faces of a light stud. Even a partition centred on the seam between two floor
## slabs reaches 6 cm onto each, more than the 5 cm two pieces must share to be joined, so it always stands on one.
const T := 0.12
const GAP := 0.04             ## clearance to the structure: more than the 3 cm within which two pieces touch
const MAXLEN := 3.8           ## the longest single piece of partition; longer runs are cut into equal lengths
const DOOR_W := 0.9
const DOOR_H := 2.1
const LIFT := 1.7             ## the inside of a lift shaft, square
const LIFT_DOOR := 1.0
const LEAF := 0.04            ## a door leaf's thickness
## A real flight is a sloped slab with space under it; these steps are solid down to the floor, so they are given
## about the weight of the real one.
const STAIR_DENSITY := 0.5
## The lift car is a hollow steel box.
const CAR_DENSITY := 0.3
## The most pieces a building's partitions, doors and stairs may add. Essentials (cores, corridors, halls, the walls
## between flats and shops) always go in; extras (rooms within flats, meeting rooms) only while there is room under it.
const BUDGET := 340
const CELL := 2.0             ## the lookup grid's cell (m)
const DOOR_PAINT := 0x6b4a33
const OFFICE_DOOR_PAINT := 0xcdb995
const LIFT_PAINT := 0x9aa0a6


## What the builder is working with: the building, its plan, and a grid of every piece's footprint, so a run can find
## what stands in its way without looking at every piece.
class Ctx:
	var b: Structure.Builder
	var plan: Dictionary
	var first := 0            ## pieces from here on are the interior pieces made here
	var org := Vector3.ZERO
	var cells := {}           ## Vector2i -> PackedInt32Array


static func add(b: Structure.Builder, plan: Dictionary) -> void:
	var c := Ctx.new()
	c.b = b
	c.plan = plan
	c.first = b.pieces.size()
	c.org = b.origin
	for i in b.pieces.size():
		_index(c, i)
	match plan.kind:
		"hotel":
			_hotel(c)
		"office":
			if plan.core.size.x > 0.0:
				_office_core(c)
			else:
				_office(c)
		"apartments", "shops":
			_masonry(c)
		"car_park":
			_car_park(c)
		"warehouse":
			_warehouse(c)
		"church":
			_church(c)


## How many pieces have been made here so far.
static func made(c: Ctx) -> int:
	return c.b.pieces.size() - c.first


# ------------------------------------------------------------------ finding room

static func _index(c: Ctx, i: int) -> void:
	var p: Structure.Piece = c.b.pieces[i]
	var lo := p.pos - c.org - p.size / 2
	var hi := p.pos - c.org + p.size / 2
	for x in range(floori((lo.x - GAP) / CELL), floori((hi.x + GAP) / CELL) + 1):
		for z in range(floori((lo.z - GAP) / CELL), floori((hi.z + GAP) / CELL) + 1):
			var k := Vector2i(x, z)
			if not c.cells.has(k):
				c.cells[k] = PackedInt32Array()
			c.cells[k].append(i)


## The pieces overlapping the box lo..hi (building coordinates). Pieces of the structure count as GAP larger round
## their sides, so what is placed clear of them stays clear of touching them too; interior pieces count as they are,
## so partitions can meet. With structure_only, interior pieces are left out; with margin 0, the structure counts as
## it is too (for what is meant to be fixed to it).
static func _hits(c: Ctx, lo: Vector3, hi: Vector3, structure_only := false, margin := GAP) -> PackedInt32Array:
	var out := PackedInt32Array()
	var seen := {}
	for x in range(floori(lo.x / CELL), floori(hi.x / CELL) + 1):
		for z in range(floori(lo.z / CELL), floori(hi.z / CELL) + 1):
			var k := Vector2i(x, z)
			if not c.cells.has(k):
				continue
			for i in c.cells[k]:
				if seen.has(i):
					continue
				seen[i] = true
				var own: bool = i >= c.first
				if own and structure_only:
					continue
				var p: Structure.Piece = c.b.pieces[i]
				var m := 0.0 if own else margin
				var plo := p.pos - c.org - p.size / 2 - Vector3(m, 0, m)
				var phi := p.pos - c.org + p.size / 2 + Vector3(m, 0, m)
				if minf(hi.x, phi.x) - maxf(lo.x, plo.x) > 0.005 and minf(hi.y, phi.y) - maxf(lo.y, plo.y) > 0.005 \
						and minf(hi.z, phi.z) - maxf(lo.z, plo.z) > 0.005:
					out.append(i)
	return out


## The largest part of rect r (x, z) that is clear of the structure on every one of the floors, from each floor up to
## its ceiling: anything in the way is cut off on whichever side of r loses least.
static func _fit(c: Ctx, r: Rect2, floors: Array) -> Rect2:
	for it in 60:
		if r.size.x < 0.5 or r.size.y < 0.5:
			return Rect2()
		var hit := -1
		for f in floors:
			var hs := _hits(c, Vector3(r.position.x, f.y0, r.position.y), Vector3(r.end.x, f.y0 + f.h, r.end.y), true)
			if hs.size() > 0:
				hit = hs[0]
				break
		if hit < 0:
			return r
		var q: Structure.Piece = c.b.pieces[hit]
		var qlo := q.pos - c.org - q.size / 2 - Vector3(GAP, 0, GAP)
		var qhi := q.pos - c.org + q.size / 2 + Vector3(GAP, 0, GAP)
		var best := Rect2()
		for k: Rect2 in [Rect2(qhi.x, r.position.y, r.end.x - qhi.x, r.size.y), Rect2(r.position.x, r.position.y, qlo.x - r.position.x, r.size.y),
				Rect2(r.position.x, qhi.z, r.size.x, r.end.y - qhi.z), Rect2(r.position.x, r.position.y, r.size.x, qlo.z - r.position.y)]:
			if k.size.x > 0.0 and k.size.y > 0.0 and k.get_area() > best.get_area():
				best = k
		r = best
	return Rect2()


## Makes one interior piece (never load-bearing) of material m, its lowest corner at lo, and adds it to the lookup grid.
## The builder's material is set and put back directly rather than through with_mat, so the piece can be handed back.
static func _put(c: Ctx, m: String, kind: String, lo: Vector3, size: Vector3, density := -1.0) -> Structure.Piece:
	var old_m := c.b.mat
	var old_b := c.b.bearing
	c.b.mat = m
	c.b.bearing = false
	var p := c.b.box(kind, lo.x, lo.y, lo.z, size.x, size.y, size.z, density)
	c.b.mat = old_m
	c.b.bearing = old_b
	_index(c, c.b.pieces.size() - 1)
	return p


static func _clear(c: Ctx, lo: Vector3, size: Vector3, margin := GAP) -> bool:
	return _hits(c, lo, lo + size, false, margin).is_empty()


## Whether a box with its lowest corner at lo would stand on something it is joined to (or on the ground). A door
## leaf a few centimetres thick standing over the seam between two floor slabs touches neither of them.
static func _stands(c: Ctx, lo: Vector3, size: Vector3) -> bool:
	if lo.y < c.b.ground + 0.001:
		return true
	var mid := lo + size / 2
	for i in _hits(c, lo - Vector3(0, 0.02, 0), lo + Vector3(size.x, 0.01, size.z)):
		var q: Structure.Piece = c.b.pieces[i]
		var d := (q.pos - c.org - mid).abs()
		var g := (q.size + size) / 2 - d
		if absf(q.pos.y - c.org.y + q.size.y / 2 - lo.y) < 0.03 and g.x > 0.05 and g.z > 0.05:
			return true
	return false


# ------------------------------------------------------------------ walls, doors, stairs

## A box along a run, as [lowest corner, size]: along x (ax) or z from u0 to u1, its middle at p across, t thick, from
## y0 to y1.
static func _span(ax: bool, p: float, u0: float, u1: float, y0: float, y1: float, t: float) -> Array:
	if ax:
		return [Vector3(u0, y0, p - t / 2), Vector3(u1 - u0, y1 - y0, t)]
	return [Vector3(p - t / 2, y0, u0), Vector3(t, y1 - y0, u1 - u0)]


## A partition along x (ax) or z, its middle at p across, from a to e along, on the floor at y0 with the ceiling h above
## it, at most cap tall (0: up to the ceiling). It rises to a few centimetres under whatever is over it (the slab, or
## a beam it crosses), and is cut short round anything standing across it. doors: one entry a door, {"c": where along
## the run its middle is, "kind": "door" or "lift", "into": +1 or -1 (the side it opens into), "paint": its colour};
## a door that does not fit whole in the wall that is left is dropped.
static func _run(c: Ctx, ax: bool, p: float, a: float, e: float, y0: float, h: float, doors := [], cap := 0.0, mat := "plaster", t := T) -> void:
	if e - a < 0.2:
		return
	var top := y0 + h - GAP
	if cap > 0.0:
		top = minf(top, y0 + cap)
	# What stands on the floor across the run (anything starting less than 1.2 m up: a column, an outer wall, glass,
	# another partition) cuts it short. What hangs into it from above, over what is left of it (a beam under the floor
	# over it), brings its top down.
	var box := _span(ax, p, a, e, y0, top + GAP, t)
	var gaps := []
	var high := []
	for i in _hits(c, box[0], box[0] + box[1]):
		var q: Structure.Piece = c.b.pieces[i]
		var m := 0.0 if i >= c.first else GAP
		var u := (q.pos.x - c.org.x) if ax else (q.pos.z - c.org.z)
		var s := (q.size.x if ax else q.size.z) / 2 + m
		var qlo := q.pos.y - c.org.y - q.size.y / 2
		if qlo > y0 + 1.2:
			high.append([u - s, u + s, qlo])
		else:
			gaps.append([u - s, u + s])
	var parts := Buildings.cut_gaps(a, e, gaps).filter(func(q): return q[1] - q[0] > 0.15)
	for g in high:
		for q in parts:
			if minf(g[1], q[1]) - maxf(g[0], q[0]) > 0.01:
				top = minf(top, g[2] - GAP)
				break
	if top - y0 < 1.2:
		return
	# The doors that fit whole in what is left.
	var openings := []
	for d in doors:
		var w: float = LIFT_DOOR if d.kind == "lift" else DOOR_W
		var o0: float = d.c - w / 2
		var o1: float = d.c + w / 2
		for q in parts:
			if q[0] <= o0 + 0.001 and q[1] >= o1 - 0.001:
				openings.append([o0, o1, d])
				break
	var walls := []
	for q in parts:
		walls.append_array(Buildings.cut_gaps(q[0], q[1], openings).filter(func(r): return r[1] - r[0] > 0.15))
	var runs := []      # the pieces, [from, to] along the run
	for q in walls:
		var n := ceili((q[1] - q[0]) / MAXLEN)
		var l: float = (q[1] - q[0]) / n
		for k in n:
			runs.append([q[0] + k * l, q[0] + (k + 1) * l])
	# The wall over each door is one board with the wall beside it, standing squarely on that piece cut at the door's
	# head, so it needs no reach to stay up. Each opening takes the piece on its left where that is long enough to
	# carry the board's middle, or else the one on its right; a piece between two doors may carry both.
	var dh := minf(DOOR_H, top - y0 - 0.12)
	var over := {}      # piece -> [from, to] of the board it carries
	if top - (y0 + dh) >= 0.06:
		for o in openings:
			var need: float = o[1] - o[0] - 0.48
			var take := -1
			for k in runs.size():
				if absf(runs[k][1] - o[0]) < 0.001 and runs[k][1] - runs[k][0] >= need:
					take = k
			if take < 0:
				for k in runs.size():
					if absf(runs[k][0] - o[1]) < 0.001 and runs[k][1] - runs[k][0] >= need:
						take = k
			if take >= 0:
				var span: Array = over.get(take, runs[take].duplicate())
				over[take] = [minf(span[0], o[0]), maxf(span[1], o[1])]
	for k in runs.size():
		var q: Array = runs[k]
		var y1 := (y0 + dh) if over.has(k) else top
		var bx := _span(ax, p, q[0], q[1], y0, y1, t)
		_put(c, mat, "block", bx[0], bx[1])
		if over.has(k):
			var hb := _span(ax, p, over[k][0], over[k][1], y0 + dh, top, t)
			_put(c, mat, "block", hb[0], hb[1])
	for o in openings:
		_door(c, ax, p, o[0], o[1], y0, dh, o[2], t)


## The leaf or leaves in a door opening o0..o1 of a run, dh tall. A wooden door stands shut in its opening, or open
## into the room at right angles to the wall where there is room for it; a lift has a pair of steel doors, shut.
static func _door(c: Ctx, ax: bool, p: float, o0: float, o1: float, y0: float, dh: float, d: Dictionary, t: float) -> void:
	if d.kind == "lift":
		var w := (o1 - o0) / 2
		for k in 2:
			var lb := _span(ax, p, o0 + k * w + 0.01, o0 + (k + 1) * w - 0.01, y0, y0 + dh - 0.01, LEAF)
			_put(c, "steel", "board", lb[0], lb[1]).paint = LIFT_PAINT
		return
	var paint: int = d.get("paint", DOOR_PAINT)
	var into: float = d.get("into", 1.0)
	# About one door in three stands open: hinged at the o0 end and swung into the room.
	if hash(Vector3i(roundi(o0 * 10), roundi(y0 * 10), roundi(p * 10))) % 3 == 0:
		var w := o1 - o0 - 0.04
		var near := p + into * t / 2
		var lo: Vector3
		var size: Vector3
		if ax:
			lo = Vector3(o0 + 0.01, y0, near if into > 0 else near - w)
			size = Vector3(LEAF, dh - 0.01, w)
		else:
			lo = Vector3(near if into > 0 else near - w, y0, o0 + 0.01)
			size = Vector3(w, dh - 0.01, LEAF)
		if _clear(c, lo, size) and _stands(c, lo, size):
			_put(c, "wood", "board", lo, size).paint = paint
			return
	var sb := _span(ax, p, o0 + 0.01, o1 - 0.01, y0, y0 + dh - 0.01, LEAF)
	_put(c, "wood", "board", sb[0], sb[1]).paint = paint


## A stair in rect r (x, z) for one storey, from the floor at y0 to the floor h above: two flights side by side
## climbing along z (along_z) or x, with a half landing across both at the far end; from_hi starts the first flight at
## the high end of r. Each step is a solid block down to the floor, and the last stops short of the slab above.
## Nothing is built unless the whole of r is clear.
static func _stair(c: Ctx, r: Rect2, along_z: bool, from_hi: bool, y0: float, h: float) -> void:
	var L := r.size.y if along_z else r.size.x
	var across := r.size.x if along_z else r.size.y
	if across < 1.5 or L < 2.0:
		return
	if not _clear(c, Vector3(r.position.x, y0, r.position.y), Vector3(r.size.x, h, r.size.y)):
		return
	var k := clampi(roundi(h / 0.76), 3, 6)
	var rise := (h - GAP) / (2 * k + 1)
	var fw := (across - 0.06) / 2
	var land := minf(clampf(fw, 0.8, 1.2), L - k * 0.25)
	var tread := (L - land) / k
	var steps := []    # [along from, along to, across from, across to, height]
	for i in k:
		steps.append([i * tread, (i + 1) * tread, 0.0, fw, (i + 1) * rise])
	steps.append([L - land, L, 0.0, across, (k + 1) * rise])
	for j in k:
		steps.append([L - land - (j + 1) * tread, L - land - j * tread, across - fw, across, (k + 2 + j) * rise])
	var a0 := r.position.y if along_z else r.position.x
	var w0 := r.position.x if along_z else r.position.y
	for s in steps:
		var u0: float = (a0 + L - s[1]) if from_hi else (a0 + s[0])
		var u1: float = (a0 + L - s[0]) if from_hi else (a0 + s[1])
		var v0: float = w0 + s[2]
		var v1: float = w0 + s[3]
		var lo := Vector3(v0, y0, u0) if along_z else Vector3(u0, y0, v0)
		var size := Vector3(v1 - v0, s[4], u1 - u0) if along_z else Vector3(u1 - u0, s[4], v1 - v0)
		_put(c, "concrete", "block", lo, size, STAIR_DENSITY)


## The lift car, waiting at the ground floor in shaft rect r.
static func _car(c: Ctx, r: Rect2, y0: float) -> void:
	var lo := Vector3(r.position.x + 0.05, y0, r.position.y + 0.05)
	var size := Vector3(r.size.x - 0.1, 2.3, r.size.y - 0.1)
	if size.x > 0.6 and size.z > 0.6 and _clear(c, lo, size):
		_put(c, "steel", "block", lo, size, CAR_DENSITY).paint = 0x8c9095


## How far out from the middle partitions may run along x and z: to just inside the outer walls (from the plan).
static func _xi(c: Ctx) -> float:
	return c.plan.W / 2 - c.plan.wall - GAP


static func _zi(c: Ctx) -> float:
	return c.plan.D / 2 - c.plan.wall - GAP


# ------------------------------------------------------------------ hotel

## Guest rooms off a corridor down the middle of every upper storey, one room to a bay on each side, the corridor along
## the middle line of columns. The first bay holds the stair at the back and the lift at the front, with a linen room
## beside it. On the ground floor the stair and lift are walled off the same way, the lobby is left open, and offices
## sit behind it at the back.
static func _hotel(c: Ctx) -> void:
	var P := c.plan
	var xi := _xi(c)
	var zi := _zi(c)
	var xs: Array = P.xs
	var floors: Array = P.floors
	const CZ := 0.8         # the corridor walls' middle lines, either side of the centre line
	const OZ := -2.4        # the ground-floor offices' front wall
	var x1: float = xs[1]
	var stair := _fit(c, Rect2(-xi, -zi, (x1 - T / 2 - GAP) + xi, (-CZ - T / 2 - GAP) + zi), floors)
	var px := -xi + LIFT + T / 2          # the lift shaft's side wall
	var pz := CZ + T / 2 + LIFT + T / 2   # and its back wall
	var linen := ((px + T / 2) + (x1 - T / 2)) / 2
	for f in floors:
		var y0: float = f.y0
		var h: float = f.h
		var ground: bool = f.ground
		_stair(c, stair, true, true, y0, h)
		var last := 1 if ground else xs.size() - 2
		var back := [{"c": stair.position.x + 0.65, "kind": "door", "into": -1.0}]
		var front := [{"c": (-xi + px - T / 2) / 2, "kind": "lift"}]
		if linen - DOOR_W / 2 > px + T / 2 + 0.05:
			front.append({"c": linen, "kind": "door", "into": 1.0})
		for i in range(1, last + 1):
			var cx: float = xs[i] + T / 2 + 0.25 + DOOR_W / 2
			back.append({"c": cx, "kind": "door", "into": -1.0})
			front.append({"c": cx, "kind": "door", "into": 1.0})
		var end: float = (x1 + T / 2) if ground else xi
		_run(c, true, -CZ, -xi, end, y0, h, back)
		_run(c, true, CZ, -xi, end, y0, h, front)
		for i in range(1, last + 1):
			_run(c, false, xs[i], -zi, -CZ - T / 2, y0, h)
			_run(c, false, xs[i], CZ + T / 2, zi, y0, h)
		_run(c, false, px, CZ + T / 2, pz + T / 2, y0, h)
		_run(c, true, pz, -xi, px - T / 2, y0, h)
		if ground:
			_car(c, Rect2(-xi, CZ + T / 2, px - T / 2 + xi, pz - T / 2 - CZ - T / 2), y0)
			# Offices behind the lobby, in the last two bays at the back.
			var x2: float = xs[xs.size() - 3]
			var doors := []
			for i in range(xs.size() - 3, xs.size() - 1):
				doors.append({"c": (xs[i] + xs[i + 1]) / 2, "kind": "door", "into": -1.0})
			_run(c, true, OZ, x2 - T / 2, xi, y0, h, doors)
			_run(c, false, x2, -zi, OZ - T / 2, y0, h)
			_run(c, false, xs[xs.size() - 2], -zi, OZ - T / 2, y0, h)


# ------------------------------------------------------------------ offices

## The classic tower: its concrete core already stands in the middle. Inside the core, the stair and, beside it behind
## a partition, the lift; their doors on the core's front face. On every storey the toilets against one side of the
## core and a meeting room against the other; the rest is open plan.
static func _office_core(c: Ctx) -> void:
	var P := c.plan
	var floors: Array = P.floors
	var core: Rect2 = P.core
	var r := _fit(c, core, floors)
	if r.size.x < 2.4:
		return
	var pd := r.end.x - 0.95 - T / 2      # the partition between the stair and the lift
	var stair := Rect2(r.position.x, r.position.y, pd - T / 2 - GAP - r.position.x, r.size.y)
	var lift_x := (pd + r.end.x) / 2
	var zf := core.end.y                  # the core's front face
	var zb := core.position.y - T / 2     # the back walls of the rooms either side, just behind the core
	var zn := core.end.y + T / 2          # and their front walls, just in front of it
	var zm := core.get_center().y
	for f in floors:
		var y0: float = f.y0
		var h: float = f.h
		_run(c, false, pd, r.position.y, r.end.y, y0, h)
		_stair(c, stair, true, true, y0, h)
		if f.ground:
			_car(c, Rect2(pd + T / 2 + GAP, r.position.y, r.end.x - pd - T / 2 - GAP, minf(r.size.y, 1.5)), y0)
		# The doors on the core's front face: fixed to it, holding nothing.
		var at := Vector3(stair.position.x + 0.15, y0, zf)
		if _clear(c, at, Vector3(0.86, DOOR_H, LEAF), 0.0):
			var dl := _put(c, "wood", "board", at, Vector3(0.86, DOOR_H, LEAF))
			dl.trim = true
			dl.paint = OFFICE_DOOR_PAINT
		for k in 2:
			var la := Vector3(lift_x - 0.49 + k * 0.5, y0, zf)
			if _clear(c, la, Vector3(0.48, DOOR_H, LEAF), 0.0):
				var ll := _put(c, "steel", "board", la, Vector3(0.48, DOOR_H, LEAF))
				ll.trim = true
				ll.paint = LIFT_PAINT
		# The toilets against the core's left side: two rooms, a door each into the office.
		var tx := core.position.x - 2.1
		_run(c, false, tx, zb - T / 2, zn + T / 2, y0, h, [{"c": (zb + zm) / 2, "kind": "door", "into": 1.0, "paint": OFFICE_DOOR_PAINT},
			{"c": (zm + zn) / 2, "kind": "door", "into": 1.0, "paint": OFFICE_DOOR_PAINT}])
		_run(c, true, zb, tx + T / 2, core.position.x, y0, h)
		_run(c, true, zn, tx + T / 2, core.position.x, y0, h)
		_run(c, true, zm, tx + T / 2, core.position.x, y0, h)
		# A meeting room against its right side.
		var mx := core.end.x + 2.4
		_run(c, false, mx, zb - T / 2, zn + T / 2, y0, h, [{"c": zm, "kind": "door", "into": -1.0, "paint": OFFICE_DOOR_PAINT}])
		_run(c, true, zb, core.end.x, mx - T / 2, y0, h)
		_run(c, true, zn, core.end.x, mx - T / 2, y0, h)


## A seeded office: a core of its own in a bay at the back, clear of the beams, walled off from the open plan: the
## stair, and where the bay is wide enough the lift beside it opening to the front and the toilets behind the lift.
## On the upper storeys, while the budget lasts, a meeting room in a front corner bay.
static func _office(c: Ctx) -> void:
	var P := c.plan
	var floors: Array = P.floors
	var xs: Array = P.xs
	var zs: Array = P.zs
	var xi := _xi(c)
	var zi := _zi(c)
	var nx := xs.size() - 1
	var i := int((nx - 1) / 2.0)
	var x0 := maxf(xs[i], -xi)
	var x1 := minf(xs[i + 1], xi)
	var R := _fit(c, Rect2(x0, -zi, x1 - x0, zs[1] + zi), floors)
	if R.size.x >= 2.0 and R.size.y >= 2.6:
		var walled_left := R.position.x > -xi + 0.3
		var walled_right := R.end.x < xi - 0.3
		var ix0 := R.position.x + (T if walled_left else 0.0)
		var ix1 := R.end.x - (T if walled_right else 0.0)
		var zf := R.end.y - T / 2                     # the core's front wall
		var fb := zf - T / 2                          # its back face
		var lift := ix1 - ix0 >= 1.8 + T + 1.5
		var sw := minf(2.4, ix1 - ix0 - (T + LIFT if lift else 0.0))
		var pd := ix0 + sw + T / 2                    # the wall between the stair and the lift
		var lift_w := minf(LIFT, ix1 - pd - T / 2)
		var pl := fb - LIFT - T / 2                   # the wall between the lift and the toilets
		var stair := Rect2(ix0 + GAP, R.position.y, sw - 2 * GAP, fb - GAP - R.position.y)
		var toilet := pl - T / 2 - R.position.y
		for f in floors:
			var y0: float = f.y0
			var h: float = f.h
			_stair(c, stair, true, true, y0, h)
			var doors := [{"c": stair.position.x + 0.65, "kind": "door", "into": -1.0}]
			if lift:
				doors.append({"c": pd + T / 2 + lift_w / 2, "kind": "lift"})
			_run(c, true, zf, R.position.x, R.end.x, y0, h, doors)
			if walled_left:
				_run(c, false, R.position.x + T / 2, R.position.y, fb, y0, h)
			if walled_right:
				var td := [{"c": (R.position.y + pl - T / 2) / 2, "kind": "door", "into": 1.0, "paint": OFFICE_DOOR_PAINT}] if lift and toilet >= 1.2 else []
				_run(c, false, R.end.x - T / 2, R.position.y, fb, y0, h, td)
			if lift:
				_run(c, false, pd, R.position.y, fb, y0, h)
				_run(c, true, pl, pd + T / 2, ix1, y0, h)
				if f.ground:
					_car(c, Rect2(pd + T / 2, pl + T / 2, ix1 - pd - T / 2, fb - pl - T / 2), y0)
	# Meeting rooms, from the first floor up, while the budget lasts.
	var nz := zs.size() - 1
	var mx := maxf(xs[nx - 1], -xi)
	var mz := maxf(zs[nz - 1], -zi)
	var M := _fit(c, Rect2(mx, mz, xi - mx, zi - mz), floors)
	if M.size.x < 2.4 or M.size.y < 2.4:
		return
	for f in floors:
		if f.ground or made(c) > BUDGET - 6:
			continue
		_run(c, true, M.position.y + T / 2, M.position.x, M.end.x, f.y0, f.h, [{"c": M.position.x + T + 0.3 + DOOR_W / 2, "kind": "door", "into": 1.0, "paint": OFFICE_DOOR_PAINT}])
		_run(c, false, M.position.x + T / 2, M.position.y + T, M.end.y, f.y0, f.h)


# ------------------------------------------------------------------ brick buildings: flats and shops

## A brick building on a concrete frame. The stair is walled off in the first bay at the back, with the lift (five
## storeys and up) beside it. Every storey of flats has a hall along the middle line of columns: the stair and the lift
## open off it, and so does a door to each flat. The flats are two bays wide (one where a bay is left over), with walls
## between them on the column lines; while the budget lasts, each two-bay flat is divided in two by a wall with a door
## on the column line through its middle. A ground floor of shops has units two bays wide, each with a stock room at
## the back, behind a wall with the stair's door in it.
static func _masonry(c: Ctx) -> void:
	var P := c.plan
	var floors: Array = P.floors
	var xs: Array = P.xs
	var zs: Array = P.zs
	var xi := _xi(c)
	var zi := _zi(c)
	var nx := xs.size() - 1
	var R := _fit(c, Rect2(-xi, -zi, xs[1] + xi, zs[1] + zi), floors)
	var core := R.size.x >= 1.9 and R.size.y >= 2.4
	var zb: float = (R.end.y - T / 2) if core else zs[1] - 0.5     # the hall's back wall
	var zf: float = zs[1] + 0.7                                      # and its front wall
	var lift := core and floors.size() >= 5
	var shaft := Rect2(R.end.x, zb - T / 2 - LIFT, LIFT, LIFT)
	var shop: bool = P.kind == "shops" or _shopfront(c)
	# The bays of each row of flats or shops, two at a time ([first bay, last bay + 1]). The core takes the first bay
	# at the back.
	var back := _pairs(1 if core else 0, nx)
	var front := _pairs(0, nx)
	for f in floors:
		var y0: float = f.y0
		var h: float = f.h
		if core:
			_stair(c, Rect2(R.position.x, R.position.y, R.size.x - T - GAP, zb - T / 2 - GAP - R.position.y), true, true, y0, h)
			_run(c, false, R.end.x - T / 2, -zi, zb - T / 2, y0, h)
		if lift:
			_run(c, false, shaft.end.x + T / 2, shaft.position.y - T, zb - T / 2, y0, h)
			_run(c, true, shaft.position.y - T / 2, shaft.position.x, shaft.end.x, y0, h)
			if f.ground:
				_car(c, shaft, y0)
		var bdoors := [{"c": R.position.x + 0.65, "kind": "door", "into": -1.0}] if core else []
		if lift:
			bdoors.append({"c": shaft.get_center().x, "kind": "lift"})
		if f.ground and shop:
			# Shop units the depth of the building, their party walls on the column lines, a stock room at the back of
			# each through a door in the wall across.
			for g in front.slice(1):
				_run(c, false, xs[g[0]], -zi, zi, y0, h)
			for g in front:
				var a: float = maxf(xs[g[0]] + T / 2, -xi)
				if core and g[0] == 0:
					a = (shaft.end.x + T) if lift else R.end.x
				bdoors.append({"c": a + 0.25 + DOOR_W / 2, "kind": "door", "into": -1.0})
			_run(c, true, zb, -xi, xi, y0, h, bdoors)
		else:
			for g in back:
				var a: float = xs[g[0]] + T / 2
				if lift and g[0] == 1:
					a = shaft.end.x + T
				bdoors.append({"c": a + 0.2 + DOOR_W / 2, "kind": "door", "into": -1.0})
			var fdoors := []
			for g in front:
				fdoors.append({"c": maxf(xs[g[0]] + T / 2, -xi) + 0.2 + DOOR_W / 2, "kind": "door", "into": 1.0})
			_run(c, true, zb, -xi, xi, y0, h, bdoors)
			_run(c, true, zf, -xi, xi, y0, h, fdoors)
			for g in back.slice(1):
				_run(c, false, xs[g[0]], -zi, zb - T / 2, y0, h)
			for g in front.slice(1):
				_run(c, false, xs[g[0]], zf + T / 2, zi, y0, h)
	# Rooms within the flats, while the budget lasts.
	for f in floors:
		if f.ground and shop:
			continue
		for row in [[back, -zi, zb - T / 2], [front, zf + T / 2, zi]]:
			for g in row[0]:
				if g[1] - g[0] < 2 or made(c) > BUDGET - 4:
					continue
				_run(c, false, xs[g[0] + 1], row[1], row[2], f.y0, f.h, [{"c": (row[1] + row[2]) / 2, "kind": "door", "into": 1.0}])


## The bays from `from` to n (exclusive) in twos: [[from, from + 2], ...], the last one bay if one is left over.
static func _pairs(from: int, n: int) -> Array:
	var out := []
	var k := from
	while k < n:
		out.append([k, mini(k + 2, n)])
		k += 2
	return out


## Whether the ground floor has shop windows along the front.
static func _shopfront(c: Ctx) -> bool:
	for i in c.first:
		var p: Structure.Piece = c.b.pieces[i]
		if p.mat == "glass" and p.pos.y - p.size.y / 2 < 0.05 and p.pos.z - c.org.z > c.plan.D / 2 - 0.7 and p.size.y > 2.5:
			return true
	return false


# ------------------------------------------------------------------ car park, warehouse, church

## A car park: a walled stair in the back corner bay on every deck, and a pay booth by the way in at the front.
static func _car_park(c: Ctx) -> void:
	var P := c.plan
	var floors: Array = P.floors
	var xs: Array = P.xs
	var zs: Array = P.zs
	var xi := _xi(c)
	var zi := _zi(c)
	var R := _fit(c, Rect2(-xi, -zi, xs[1] + xi, zs[1] + zi), floors)
	if R.size.x >= 2.6 and R.size.y >= 2.8:
		var x0 := R.position.x
		var x1 := R.end.x
		var z0 := R.position.y
		var z1 := R.end.y
		for f in floors:
			var y0: float = f.y0
			var h: float = f.h
			_stair(c, Rect2(x0 + T + GAP, z0 + T + GAP, x1 - x0 - 2 * T - 2 * GAP, z1 - z0 - 2 * T - 2 * GAP), true, true, y0, h)
			_run(c, true, z1 - T / 2, x0, x1, y0, h, [{"c": x0 + T + 0.65, "kind": "door", "into": -1.0}])
			_run(c, false, x0 + T / 2, z0, z1 - T, y0, h)
			_run(c, false, x1 - T / 2, z0, z1 - T, y0, h)
			_run(c, true, z0 + T / 2, x0 + T, x1 - T, y0, h)
	var g: Dictionary = floors[0]
	var n := xs.size() - 1
	var bx0: float = xs[n - 1]
	var bz0: float = zs[zs.size() - 2]
	var B := _fit(c, Rect2(bx0, bz0, xi - bx0, zi - bz0), [g])
	if B.size.x >= 2.4 and B.size.y >= 2.4:
		var bx := B.end.x - 2.2
		var bz := B.end.y - 2.0
		_run(c, true, bz + T / 2, bx, B.end.x, g.y0, g.h)
		_run(c, false, bx + T / 2, bz + T, B.end.y, g.y0, g.h, [{"c": bz + T + 0.15 + DOOR_W / 2, "kind": "door", "into": 1.0}])


## A warehouse: an office and a toilet walled off in the back corner, their walls well short of the roof.
static func _warehouse(c: Ctx) -> void:
	var g: Dictionary = c.plan.floors[0]
	var xi := _xi(c)
	var zi := _zi(c)
	const CAP := 2.7
	var x1 := -xi + 3.8
	var z1 := -zi + 2.8
	var xd := -xi + 2.5
	_run(c, true, z1 - T / 2, -xi, x1, g.y0, g.h, [{"c": (-xi + xd) / 2, "kind": "door", "into": -1.0},
		{"c": (xd + x1) / 2, "kind": "door", "into": -1.0}], CAP)
	_run(c, false, x1 - T / 2, -zi, z1 - T, g.y0, g.h, [], CAP)
	_run(c, false, xd, -zi, z1 - T, g.y0, g.h, [], CAP)


## A church: a vestry walled off in the back corner of the nave, beside the end window.
static func _church(c: Ctx) -> void:
	var g: Dictionary = c.plan.floors[0]
	var xi := _xi(c)
	var zi := _zi(c)
	const CAP := 2.8
	var x0 := xi - 2.8
	var z0 := zi - 3.6
	_run(c, true, z0 + T / 2, x0, xi, g.y0, g.h, [{"c": x0 + T + 0.3 + DOOR_W / 2, "kind": "door", "into": 1.0}], CAP)
	_run(c, false, x0 + T / 2, z0 + T, zi, g.y0, g.h, [], CAP)
