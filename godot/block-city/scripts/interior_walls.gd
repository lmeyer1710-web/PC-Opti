class_name InteriorWalls
extends RefCounted
## Rooms: each storey laid out as the rooms a building of its kind has, then the partition walls, doors, stairs and
## lifts that make them. See interiors.gd for the plan each builder hands over.
##
## Every storey is planned first as a set of rooms, each a type ("guest_room", "bathroom", "corridor", "open_plan"...)
## and one or more rectangles that together tile the floor, and the links between them: a door, a pair of lift doors,
## or an open side (a kitchen area off a living room). The walls follow from the plan: a partition goes wherever two
## different rooms meet, except along an open side, and nowhere along the outer walls. The doors go in those
## partitions, slid along clear of any column. What was built is handed on in the plan (plan.rooms and plan.doors, and
## on the finished structure as Structure.rooms and Structure.doors), so the furniture, the checks and the floor plans
## all know the rooms: each room's id, type, storey, clear rectangles inside its walls, its doors and what the
## furniture put in it.
##
## The layouts by building: the hotel has a corridor across every upper storey from the stair and lift at one end,
## guest rooms either side, each with its own bathroom, and a linen room by the lift; at street level a lobby,
## a reception open to it with an office behind, and a manager's office. The office tower has its stair and lift inside
## its concrete core, opening through the core's front wall, toilets against one side of the core, a meeting room
## against the other, a kitchenette behind it and open plan round the rest. A seeded office has a core of its own in a
## back bay: stair, lift and toilets, with a kitchenette in a back corner and meeting rooms in the front corners. Brick
## buildings have a stair at the back and a landing on every storey off which the flats open: a gallery along the back
## where the building is shallow, a hall down the middle with flats either side where it is deep; each flat has a
## living room with a kitchen area, one or two bedrooms and a bathroom, and its own hall where the budget allows.
## Their street level is shops with stock rooms behind where the front is glass. The car park has a walled stair and a
## pay booth, the warehouse an office and a toilet, the church a vestry.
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
const NARROW_DOOR := 0.8      ## a door where a short wall has no room for a full one
const LEAF := 0.04            ## a door leaf's thickness
const STUDIO_W := 4.6        ## a flat narrower than this is a studio
const HALL := 1.3             ## the width of a flat's own hall, wall middle to wall middle
## A real flight is a sloped slab with space under it; these steps are solid down to the floor, so they are given
## about the weight of the real one.
const STAIR_DENSITY := 0.5
## The lift car is a hollow steel box.
const CAR_DENSITY := 0.3
## About the most pieces a building's partitions, doors and stairs should add. Brick buildings plan each storey's flats
## as fully as this allows: where a storey would take more than its share, its flats are planned again without their
## own halls (the front door opens into the kitchen and living room).
const BUDGET := 350
const CELL := 2.0             ## the lookup grid's cell (m)
const DOOR_PAINT := 0x6b4a33
const OFFICE_DOOR_PAINT := 0xcdb995
const LIFT_PAINT := 0x9aa0a6
## The office tower's core: the openings in its front wall (x from, to), left by buildings.gd when it builds the core,
## for the stair door and the lift doors; and the partition between the stair and the lift inside it.
const TOWER_STAIR_DOOR := Vector2(-1.3, -0.4)
const TOWER_LIFT_DOOR := Vector2(0.41, 1.31)
const TOWER_SPLIT := 0.3
## Room types a person washes in; each has a toilet and a basin, and a bathroom a shower or a bath too.
const WET := ["bathroom", "wc", "toilets"]


## What the builder is working with: the building, its plan, a grid of every piece's footprint (so a run can find what
## stands in its way without looking at every piece), and the rooms and doors made so far.
class Ctx:
	var b: Structure.Builder
	var plan: Dictionary
	var first := 0            ## pieces from here on are the interior pieces made here
	var org := Vector3.ZERO
	var cells := {}           ## Vector2i -> PackedInt32Array
	var X := 0.0              ## rooms reach to x = +-X and z = +-Z: the inner faces of the outer walls
	var Z := 0.0
	var next_id := 0
	var rooms: Array = []     ## the rooms built, as handed on (see _record)
	var doors: Array = []


## One storey being planned: its floor, and the rooms and links on it.
class Storey:
	var k := 0                ## which entry of plan.floors
	var y0 := 0.0
	var h := 0.0
	var ground := false
	var cap := 0.0            ## partitions no taller than this (0: up to the ceiling)
	var rooms: Array = []     ## {"id", "type", "rects": [Rect2 (x, z), wall middle to wall middle], "enclose", "unit"}
	var links: Array = []     ## {"a", "b" (room ids), "kind": "door", "lift" or "open", "into", and maybe "at", "line", "pos"}
	var through: Array = []   ## doors in openings the structure already has: {"a", "b", "kind", "ax", "p", "t", "o0", "o1", "into"}
	var stairs: Array = []    ## [Rect2, along_z, from_hi]: the steps to build
	var cars: Array = []      ## Rect2: lift cars to put in, at street level


static func add(b: Structure.Builder, plan: Dictionary) -> void:
	var c := Ctx.new()
	c.b = b
	c.plan = plan
	c.first = b.pieces.size()
	c.org = b.origin
	c.X = plan.W / 2 - plan.wall
	c.Z = plan.D / 2 - plan.wall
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
		"houses":
			_houses(c)
		"shaped":
			_shaped(c)
	plan.rooms = c.rooms
	plan.doors = c.doors
	plan.walls_made = made(c)
	b.rooms = c.rooms
	b.doors = c.doors


## How many pieces have been made here so far.
static func made(c: Ctx) -> int:
	return c.b.pieces.size() - c.first


# ------------------------------------------------------------------ finding room

static func _index(c: Ctx, i: int) -> void:
	for k in _keys(c, i):
		if not c.cells.has(k):
			c.cells[k] = PackedInt32Array()
		c.cells[k].append(i)


static func _keys(c: Ctx, i: int) -> Array:
	var p: Structure.Piece = c.b.pieces[i]
	var lo := p.pos - c.org - p.size / 2
	var hi := p.pos - c.org + p.size / 2
	var out := []
	for x in range(floori((lo.x - GAP) / CELL), floori((hi.x + GAP) / CELL) + 1):
		for z in range(floori((lo.z - GAP) / CELL), floori((hi.z + GAP) / CELL) + 1):
			out.append(Vector2i(x, z))
	return out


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


## Takes back every piece made since there were n, so a storey can be planned again another way.
static func _undo(c: Ctx, n: int) -> void:
	for i in range(c.b.pieces.size() - 1, n - 1, -1):
		for k in _keys(c, i):
			var cell: PackedInt32Array = c.cells[k]
			var at := cell.rfind(i)
			if at >= 0:
				cell.remove_at(at)
			c.cells[k] = cell
	c.b.pieces.resize(n)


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
## a door that does not fit whole in the wall that is left is dropped. Returns the doors built, each
## [from, to, the door's entry, its leaves' piece ids, its height].
static func _run(c: Ctx, ax: bool, p: float, a: float, e: float, y0: float, h: float, doors := [], cap := 0.0, mat := "plaster", t := T) -> Array:
	if e - a < 0.2:
		return []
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
		return []
	# The doors that fit whole in what is left.
	var openings := []
	for d in doors:
		var w: float = d.get("w", LIFT_DOOR if d.kind == "lift" else DOOR_W)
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
	var built := []
	for o in openings:
		built.append([o[0], o[1], o[2], _door(c, ax, p, o[0], o[1], y0, dh, o[2], t), dh])
	return built


## The leaf or leaves in a door opening o0..o1 of a run, dh tall, and their piece ids. A wooden door stands shut in its
## opening, or open into the room at right angles to the wall where there is room for it; a lift has a pair of steel
## doors, shut.
static func _door(c: Ctx, ax: bool, p: float, o0: float, o1: float, y0: float, dh: float, d: Dictionary, t: float) -> Array:
	if d.kind == "lift":
		var ids := []
		var w := (o1 - o0) / 2
		for k in 2:
			var lb := _span(ax, p, o0 + k * w + 0.01, o0 + (k + 1) * w - 0.01, y0, y0 + dh - 0.01, LEAF)
			var leaf := _put(c, "steel", "board", lb[0], lb[1])
			leaf.paint = LIFT_PAINT
			ids.append(leaf.id)
		return ids
	# A narrow doorway hard by a post may have no partition beside it to hang a leaf on: it is left open.
	if d.get("bare", false):
		return []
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
			var open := _put(c, "wood", "board", lo, size)
			open.paint = paint
			return [open.id]
	var sb := _span(ax, p, o0 + 0.01, o1 - 0.01, y0, y0 + dh - 0.01, LEAF)
	var shut := _put(c, "wood", "board", sb[0], sb[1])
	shut.paint = paint
	return [shut.id]


## A stair in rect r (x, z) for one storey, from the floor at y0 to the floor h above: two flights side by side
## climbing along z (along_z) or x, with a half landing across both at the far end; from_hi starts the first flight at
## the high end of r, on its low side across. Each step is a solid block down to the floor, and the last stops short of
## the slab above (concrete, or plan.stair_mat at plan.stair_density: a house's stair is timber, treads and strings
## round air, so it is given a fraction of a solid block's weight). Treads are at most 42 cm: in a longer rect the stair keeps to the end it starts from, and the floor
## behind the half landing is left clear. Nothing is built unless the whole of r is clear.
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
	var use := minf(L, k * 0.42 + land)
	var tread := (use - land) / k
	var steps := []    # [along from, along to, across from, across to, height]
	for i in k:
		steps.append([i * tread, (i + 1) * tread, 0.0, fw, (i + 1) * rise])
	steps.append([use - land, use, 0.0, across, (k + 1) * rise])
	for j in k:
		steps.append([use - land - (j + 1) * tread, use - land - j * tread, across - fw, across, (k + 2 + j) * rise])
	var a0 := r.position.y if along_z else r.position.x
	var w0 := r.position.x if along_z else r.position.y
	for s in steps:
		var u0: float = (a0 + L - s[1]) if from_hi else (a0 + s[0])
		var u1: float = (a0 + L - s[0]) if from_hi else (a0 + s[1])
		var v0: float = w0 + s[2]
		var v1: float = w0 + s[3]
		var lo := Vector3(v0, y0, u0) if along_z else Vector3(u0, y0, v0)
		var size := Vector3(v1 - v0, s[4], u1 - u0) if along_z else Vector3(u1 - u0, s[4], v1 - v0)
		_put(c, c.plan.get("stair_mat", "concrete"), "block", lo, size, c.plan.get("stair_density", STAIR_DENSITY))


## The lift car, waiting at the ground floor in shaft rect r.
static func _car(c: Ctx, r: Rect2, y0: float) -> void:
	var lo := Vector3(r.position.x + 0.05, y0, r.position.y + 0.05)
	var size := Vector3(r.size.x - 0.1, 2.3, r.size.y - 0.1)
	if size.x > 0.6 and size.z > 0.6 and _clear(c, lo, size):
		_put(c, "steel", "block", lo, size, CAR_DENSITY).paint = 0x8c9095


# ------------------------------------------------------------------ planning a storey

static func R(x0: float, z0: float, x1: float, z1: float) -> Rect2:
	return Rect2(x0, z0, x1 - x0, z1 - z0)


static func _storey(c: Ctx, k: int) -> Storey:
	var s := Storey.new()
	var f: Dictionary = c.plan.floors[k]
	s.k = k
	s.y0 = f.y0
	s.h = f.h
	s.ground = f.ground
	return s


## Adds a room of a type to the storey: rects (wall middle to wall middle, or to the inner face of an outer wall).
## extra: "enclose" (walled on every side, a little inside its rects, even along the outer walls: a stair in an open
## car park), "unit" (the flat, shop or guest room it belongs to).
static func _room(c: Ctx, s: Storey, type: String, rects: Array, extra := {}) -> Dictionary:
	var r := {"id": c.next_id, "type": type, "rects": rects.filter(func(q): return q.size.x > 0.05 and q.size.y > 0.05),
		"enclose": extra.get("enclose", false), "unit": extra.get("unit", -1)}
	c.next_id += 1
	s.rooms.append(r)
	return r


## Links two rooms: a "door" (opening into `into`, or into b), a pair of "lift" doors, or an "open" side with no wall.
## extra: "at" (where along the wall the door's middle is), "line" ([ax, p]: only on that wall line), "pos" ("lo",
## "mid" or "hi": where along the wall when no "at" is given), "into" (the room a door opens into).
static func _link(s: Storey, a: Dictionary, b: Dictionary, kind := "door", extra := {}) -> void:
	var into: Dictionary = extra.get("into", b)
	var l := {"a": a.id, "b": b.id, "kind": kind, "into": into.id}
	for k in ["at", "line", "pos", "paint"]:
		if extra.has(k):
			l[k] = extra[k]
	s.links.append(l)


## The rest of area once the rects in taken are cut out of it, in as few rects as share whole edges.
static func _rest(area: Rect2, taken: Array) -> Array:
	var out := Generator.subtract_all([area], taken).filter(func(q): return q.size.x > 0.05 and q.size.y > 0.05)
	var again := true
	while again:
		again = false
		for a in out.size():
			for k in range(a + 1, out.size()):
				var m := InteriorCeilings._joined(out[a], out[k])
				if m.has_area():
					out[a] = m
					out.remove_at(k)
					again = true
					break
			if again:
				break
	return out


## Where two rects meet edge to edge: [ax (the wall runs along x), p (its line), from, to], or [].
static func _shared(a: Rect2, b: Rect2) -> Array:
	const E := 0.01
	for q in [[a.end.x, b.position.x], [a.position.x, b.end.x]]:
		if absf(q[0] - q[1]) < E:
			var u0 := maxf(a.position.y, b.position.y)
			var u1 := minf(a.end.y, b.end.y)
			if u1 - u0 > 0.05:
				return [false, q[0], u0, u1]
	for q in [[a.end.y, b.position.y], [a.position.y, b.end.y]]:
		if absf(q[0] - q[1]) < E:
			var u0 := maxf(a.position.x, b.position.x)
			var u1 := minf(a.end.x, b.end.x)
			if u1 - u0 > 0.05:
				return [true, q[0], u0, u1]
	return []


static func _line_key(ax: bool, p: float) -> String:
	return "%s:%d" % ["x" if ax else "z", roundi(p * 1000)]


## Builds a planned storey: the steps and lift car first (a door left open must not stand where a step goes), then a
## partition along every line where two rooms meet (longest lines first, so the shorter ones are cut short against
## them), each with its doors, then the doors in the structure's own openings. Hands the rooms and doors on.
static func _build(c: Ctx, s: Storey) -> void:
	for st in s.stairs:
		_stair(c, st[0], st[1], st[2], s.y0, s.h)
	if s.ground:
		for r in s.cars:
			_car(c, r, s.y0)
	var links := {}
	for l in s.links:
		links["%d:%d" % [mini(l.a, l.b), maxi(l.a, l.b)]] = l
	# Where each pair of rooms meets, and so where the walls go.
	var lines := {}     # key -> {"ax", "p", "iv": [[from, to]], "doors": []}
	var segs := {}      # pair -> [[ax, p, from, to, rect of the lower id, rect of the higher]]
	var open := {}      # pair -> [[ax, p, from, to]]
	for i in s.rooms.size():
		for j in range(i + 1, s.rooms.size()):
			var A: Dictionary = s.rooms[i]
			var B: Dictionary = s.rooms[j]
			var key := "%d:%d" % [mini(A.id, B.id), maxi(A.id, B.id)]
			var l: Dictionary = links.get(key, {})
			for ra: Rect2 in A.rects:
				for rb: Rect2 in B.rects:
					var sh := _shared(ra, rb)
					if sh.is_empty():
						continue
					var ax: bool = sh[0]
					var p: float = sh[1]
					# An enclosed room has its own walls, just inside its rects.
					if A.enclose or B.enclose:
						var inner: Rect2 = ra if A.enclose else rb
						p += (T / 2 + GAP) * (1.0 if (inner.get_center().y if ax else inner.get_center().x) > p else -1.0)
					if l.get("kind", "") == "open" and (not l.has("line") or (l.line[0] == ax and absf(l.line[1] - p) < 0.01)):
						open[key] = open.get(key, []) + [[ax, p, sh[2], sh[3]]]
						continue
					var lk := _line_key(ax, p)
					if not lines.has(lk):
						lines[lk] = {"ax": ax, "p": p, "iv": [], "doors": []}
					lines[lk].iv.append([sh[2], sh[3]])
					var oa: Rect2 = ra if A.id < B.id else rb
					var ob: Rect2 = rb if A.id < B.id else ra
					segs[key] = segs.get(key, []) + [[ax, p, sh[2], sh[3], oa, ob]]
	for r in s.rooms:
		if not r.enclose:
			continue
		for q: Rect2 in r.rects:
			var m := T / 2 + GAP
			for e in [[true, q.position.y + m, q.position.x + m - T / 2, q.end.x - m + T / 2], [true, q.end.y - m, q.position.x + m - T / 2, q.end.x - m + T / 2],
					[false, q.position.x + m, q.position.y + m - T / 2, q.end.y - m + T / 2], [false, q.end.x - m, q.position.y + m - T / 2, q.end.y - m + T / 2]]:
				var lk := _line_key(e[0], e[1])
				if not lines.has(lk):
					lines[lk] = {"ax": e[0], "p": e[1], "iv": [], "doors": []}
				lines[lk].iv.append([e[2], e[3]])
	# The doors, each on the wall between its two rooms.
	var queue := links.keys()
	var by_id := {}
	for r in s.rooms:
		by_id[r.id] = r
	while not queue.is_empty():
		var key: String = queue.pop_front()
		var l: Dictionary = links[key]
		if l.kind == "open":
			continue
		var w: float = LIFT_DOOR if l.kind == "lift" else DOOR_W
		# Every stretch of wall the two rooms share, longest first: the door goes in the first where it fits.
		var cands := []
		for sg in segs.get(key, []):
			if l.has("line") and (l.line[0] != sg[0] or absf(l.line[1] - sg[1]) > 0.01):
				continue
			if l.has("at") and (l.at < sg[2] or l.at > sg[3]):
				continue
			cands.append(sg)
		if cands.is_empty():
			# A fixed line or place that can't be had: any wall the two rooms share will do.
			cands = segs.get(key, []).duplicate()
		cands.sort_custom(func(q, r): return q[3] - q[2] > r[3] - r[2])
		if cands.is_empty():
			push_warning("no wall for a door between rooms %s in a %s" % [key, c.plan.kind])
			continue
		var best := []
		var found := NAN
		var ax := false
		var p := 0.0
		# First a full door kept 12 cm from the corners; where no wall has room for that (a short wall with a post on
		# it), a narrower door hard by the corner or the post.
		var tries := [[w, 0.12]] if l.kind == "lift" else [[w, 0.12], [NARROW_DOOR, 0.02]]
		for tr in tries:
			if not is_nan(found):
				break
			w = float(tr[0])
			for sg in cands:
				ax = sg[0]
				p = sg[1]
				var u0: float = sg[2]
				var u1: float = sg[3]
				var m: float = T / 2 + tr[1] + w / 2
				var at: float = l.get("at", NAN)
				if is_nan(at) or at < u0 or at > u1:
					match l.get("pos", "mid"):
						"lo": at = u0 + m + 0.08
						"hi": at = u1 - m - 0.08
						_: at = (u0 + u1) / 2
				at = clampf(at, u0 + m, maxf(u0 + m, u1 - m))
				# Slid along the wall clear of any column, beam end or outer wall standing in the way.
				for step in 41:
					var off := 0.1 * ceili(step / 2.0) * (1 if step % 2 == 1 else -1)
					var cc := at + off
					if cc < u0 + m - 0.001 or cc > u1 - m + 0.001:
						continue
					var bx := _span(ax, p, cc - w / 2 - 0.03, cc + w / 2 + 0.03, s.y0 + 0.05, s.y0 + DOOR_H, T)
					if _hits(c, bx[0], bx[0] + bx[1], true).is_empty():
						found = cc
						break
				if not is_nan(found):
					best = sg
					break
		if is_nan(found):
			# No wall between the two has room for a door (a short wall with a post on it): the room opens instead
			# into another room beside it that is not a stair or a lift, by preference one already reached.
			var own: int = l.get("into", l.a) if l.get("into", l.a) in [l.a, l.b] else l.a
			var gone: int = l.b if own == l.a else l.a
			var alt := ""
			for k2 in segs:
				var ab: PackedStringArray = k2.split(":")
				var other := int(ab[1]) if int(ab[0]) == own else (int(ab[0]) if int(ab[1]) == own else -1)
				if other < 0 or other == gone or links.has(k2) or by_id[other].type in ["stair", "lift"] or l.has("sub"):
					continue
				if alt == "" or by_id[other].type in ["hall", "landing", "corridor", "bedroom"]:
					alt = k2
			if alt != "":
				var ab: PackedStringArray = alt.split(":")
				links[alt] = {"a": int(ab[0]), "b": int(ab[1]), "kind": "door", "into": own, "sub": true}
				queue.append(alt)
			else:
				push_warning("no room for a door between rooms %s in a %s" % [key, c.plan.kind])
			continue
		var into_rect: Rect2 = best[4] if l.into == mini(l.a, l.b) else best[5]
		var side := 1.0 if (into_rect.get_center().y if ax else into_rect.get_center().x) > p else -1.0
		var paint: int = l.get("paint", OFFICE_DOOR_PAINT if c.plan.kind == "office" else DOOR_PAINT)
		lines[_line_key(ax, p)].doors.append({"c": found, "w": w, "bare": w < DOOR_W - 0.01, "kind": l.kind, "into": side, "paint": paint, "link": l})
	# The walls, longest lines first, each stretch run on past its ends to the far face of the wall it meets.
	var order := lines.values()
	for ln in order:
		ln.iv.sort_custom(func(q, r): return q[0] < r[0])
		var merged := []
		for q in ln.iv:
			if not merged.is_empty() and q[0] <= merged[-1][1] + T + 0.01:
				merged[-1][1] = maxf(merged[-1][1], q[1])
			else:
				merged.append([q[0], q[1]])
		ln.iv = merged
		var total := 0.0
		for q in merged:
			total += q[1] - q[0]
		ln.len = total
	order.sort_custom(func(q, r): return q.len > r.len if absf(q.len - r.len) > 0.001 else (q.p < r.p if q.ax == r.ax else q.ax))
	var built := []
	for ln in order:
		for q in ln.iv:
			var here: Array = ln.doors.filter(func(d): return d.c >= q[0] - 0.01 and d.c <= q[1] + 0.01)
			for o in _run(c, ln.ax, ln.p, q[0] - T / 2, q[1] + T / 2, s.y0, s.h, here, s.cap):
				built.append({"ax": ln.ax, "p": ln.p, "t": T, "o0": o[0], "o1": o[1], "link": o[2].link, "leaves": o[3], "h": o[4]})
	for d in s.through:
		var e := {"c": (d.o0 + d.o1) / 2, "kind": d.kind, "into": d.into, "paint": OFFICE_DOOR_PAINT}
		# The leaves stop short of the concrete lintel, so they are not joined to it and carry none of the core.
		var ids := _door(c, d.ax, d.p, d.o0, d.o1, s.y0, DOOR_H - GAP, e, d.t)
		built.append({"ax": d.ax, "p": d.p, "t": d.t, "o0": d.o0, "o1": d.o1, "link": {"a": d.a, "b": d.b, "kind": d.kind, "into": d.a},
			"leaves": ids, "h": DOOR_H})
	for key in open:
		var l: Dictionary = links[key]
		for o in open[key]:
			built.append({"ax": o[0], "p": o[1], "t": T, "o0": o[2], "o1": o[3], "link": l, "leaves": [], "h": s.h})
	_record(c, s, built, lines)


## Hands on what was built on a storey. Each room: {"id", "type", "storey", "y0", "h", "rects": its clear rects
## inside the walls, "rect": the box round them, "doors": [{"door": id, "to": the room on the other side, "wall":
## "x0", "x1", "z0" or "z1" (the side of the room it is in), "at": Vector2}], "unit", "items": filled by the furniture}.
## Each door: {"id", "storey", "kind", "rooms": [a, b], "ax", "p", "t", "o0", "o1" (the wall's line, thickness and the
## opening along it; for an open side, the whole of it), "at": Vector2, "y0", "h", "into", "leaves": piece ids, "swing":
## [hinge (along the wall), which way from it the leaf lies (+1 or -1), which side it opens to (+1 or -1)], or []}.
## Positions are in the building's own coordinates (Structure.origin is where its 0, 0 is).
static func _record(c: Ctx, s: Storey, built: Array, lines: Dictionary) -> void:
	var out := {}
	for r in s.rooms:
		var clear := []
		for q: Rect2 in r.rects:
			var lo := q.position
			var hi := q.end
			if r.enclose:
				lo += Vector2.ONE * (T + GAP)
				hi -= Vector2.ONE * (T + GAP)
			else:
				if _walled(lines, false, q.position.x, q.position.y, q.end.y):
					lo.x += T / 2
				if _walled(lines, false, q.end.x, q.position.y, q.end.y):
					hi.x -= T / 2
				if _walled(lines, true, q.position.y, q.position.x, q.end.x):
					lo.y += T / 2
				if _walled(lines, true, q.end.y, q.position.x, q.end.x):
					hi.y -= T / 2
			# A sliver of floor narrower than the walls either side of it is left with no clear floor (never a
			# rect of negative size).
			clear.append(Rect2(lo, (hi - lo).max(Vector2.ZERO)))
		var box: Rect2 = clear[0]
		for q in clear:
			box = box.merge(q)
		var rec := {"id": r.id, "type": r.type, "storey": s.k, "y0": s.y0, "h": s.h, "rects": clear, "rect": box,
			"doors": [], "unit": r.unit, "items": []}
		out[r.id] = rec
		c.rooms.append(rec)
	for d in built:
		var l: Dictionary = d.link
		var mid: float = (d.o0 + d.o1) / 2
		var at := Vector2(mid, d.p) if d.ax else Vector2(d.p, mid)
		# Which way the leaf swings: a wooden door is hinged at its o0 end and opens into the room it opens into, its
		# edge sweeping a quarter circle as wide as the opening; a lift's doors slide and a bare doorway has none.
		var swing := []
		if l.kind == "door" and not d.leaves.is_empty():
			var side := -1.0
			var probe := Vector2(mid, d.p + d.t / 2 + 0.2) if d.ax else Vector2(d.p + d.t / 2 + 0.2, mid)
			for q: Rect2 in out[l.into].rects:
				if q.grow(0.01).has_point(probe):
					side = 1.0
			swing = [d.o0, 1.0, side]
		var rec := {"id": c.doors.size(), "storey": s.k, "kind": l.kind, "rooms": [l.a, l.b], "ax": d.ax, "p": d.p, "t": d.t,
			"o0": d.o0, "o1": d.o1, "at": at, "y0": s.y0, "h": d.h, "into": l.into, "leaves": d.leaves, "swing": swing}
		c.doors.append(rec)
		for pair in [[l.a, l.b], [l.b, l.a]]:
			var room: Dictionary = out[pair[0]]
			var cen: Vector2 = room.rect.get_center()
			var wall := ("z0" if cen.y > d.p else "z1") if d.ax else ("x0" if cen.x > d.p else "x1")
			room.doors.append({"door": rec.id, "to": pair[1], "wall": wall, "at": at})


static func _walled(lines: Dictionary, ax: bool, p: float, u0: float, u1: float) -> bool:
	var ln: Dictionary = lines.get(_line_key(ax, p), {})
	for q in ln.get("iv", []):
		if minf(q[1], u1) - maxf(q[0], u0) > 0.05:
			return true
	return false


## The stair rect for a room rect r (x, z) that has walls on its inner sides: inside them and clear of the structure on
## every floor.
static func _stair_rect(c: Ctx, r: Rect2) -> Rect2:
	var lo := r.position
	var hi := r.end
	var m := T / 2 + GAP
	if lo.x > -c.X + 0.01:
		lo.x += m
	if hi.x < c.X - 0.01:
		hi.x -= m
	if lo.y > -c.Z + 0.01:
		lo.y += m
	if hi.y < c.Z - 0.01:
		hi.y -= m
	return _fit(c, Rect2(lo, hi - lo), c.plan.floors)


# ------------------------------------------------------------------ hotel

## Upper storeys: a corridor across the building, just off the middle line of columns (they stand against its back
## wall), with the stair behind it at the left end and the lift and a linen room in front of it. Two guest rooms behind
## the corridor and two in front, each a bay and a half wide with its bathroom along the wall it shares with the next
## room, so the two bathrooms stand back to back; the bathrooms behind stop short of the windows. At street level the
## same stair, lift and store, a lobby across the front, a reception open to it with an office behind, and a manager's
## office.
static func _hotel(c: Ctx) -> void:
	var P := c.plan
	var X := c.X
	var Z := c.Z
	var xs: Array = P.xs
	const BZ := -0.56       # the corridor's back wall: clear of the columns on the middle line
	const FZ := 1.38        # and its front wall
	var x1: float = xs[1]
	var mid: float = (xs[2] + xs[3]) / 2.0   # between the two rooms on each side, on a window's middle mullion
	var lx := -X + LIFT + T / 2
	var lz := FZ + LIFT + T
	var stair_r := _stair_rect(c, R(-X, -Z, x1, BZ))
	var shaft := Rect2(-X, FZ + T / 2, LIFT, LIFT)
	for k in P.floors.size():
		var s := _storey(c, k)
		s.stairs.append([stair_r, true, true])
		s.cars.append(shaft)
		var stair := _room(c, s, "stair", [R(-X, -Z, x1, BZ)])
		var lift := _room(c, s, "lift", [R(-X, FZ, lx, lz)])
		var linen := _room(c, s, "store" if s.ground else "linen", [R(lx, FZ, x1, Z), R(-X, lz, lx, Z)])
		var hall: Dictionary
		if s.ground:
			hall = _room(c, s, "lobby", [R(x1, BZ, X, Z), R(-X, BZ, x1, FZ)])
			var reception := _room(c, s, "reception", [R(x1, -Z, 0.0, BZ)])
			var office := _room(c, s, "office", [R(0.0, -Z, xs[3], BZ)])
			var manager := _room(c, s, "office", [R(xs[3], -Z, X, BZ)])
			_link(s, reception, hall, "open")
			_link(s, office, reception, "door", {"into": office})
			_link(s, manager, hall, "door", {"into": manager})
		else:
			hall = _room(c, s, "corridor", [R(-X, BZ, X, FZ)])
			for back in [true, false]:
				var z0: float = -Z if back else FZ
				var z1: float = BZ if back else Z
				# The back bathrooms are 3 m deep, leaving the strip by the window to the bedroom; the front ones run to
				# the window.
				var bz0: float = (BZ - 3.0) if back else FZ
				var bz1: float = BZ if back else Z
				for left in [true, false]:
					var ra: float = x1 if left else mid
					var rb: float = mid if left else X
					var ba: float = (mid - 1.6) if left else mid
					var bb: float = mid if left else mid + 1.6
					var bed_rects := [R(ra if left else bb, z0, ba if left else rb, z1)]
					if back:
						bed_rects.append(R(ba, z0, bb, bz0))
					var unit := c.next_id
					var room := _room(c, s, "guest_room", bed_rects, {"unit": unit})
					var bath := _room(c, s, "bathroom", [R(ba, bz0, bb, bz1)], {"unit": unit})
					_link(s, room, hall, "door", {"into": room, "pos": "hi" if left else "lo"})
					_link(s, bath, room, "door", {"into": bath, "pos": "hi" if back else "lo"})
		_link(s, stair, hall, "door", {"at": stair_r.position.x + 0.65, "into": stair})
		_link(s, lift, hall, "lift")
		_link(s, linen, hall, "door", {"into": linen, "line": [true, FZ]})
		_build(c, s)


# ------------------------------------------------------------------ offices

## The classic tower: its concrete core already stands in the middle, with openings in its front wall. Inside the
## core the stair and, beside it behind a partition, the lift, opening through the core's front wall. On every storey
## two toilets against the core's left side; above the street a meeting room against its right side, a kitchenette
## open to the office behind it, and open plan round the rest; at street level a lobby round the core.
static func _office_core(c: Ctx) -> void:
	var P := c.plan
	var X := c.X
	var Z := c.Z
	var core: Rect2 = P.core
	var ci := core.grow(-0.4)
	var sp := TOWER_SPLIT
	var stair_r := _fit(c, R(ci.position.x, ci.position.y, sp - T / 2 - GAP, ci.end.y), P.floors)
	var shaft := R(sp + T / 2 + GAP, ci.end.y - 1.5, ci.end.x - GAP, ci.end.y - GAP)
	var tx := core.position.x - 2.1
	var kz := core.position.y - 1.5
	var cm := core.get_center().y
	var area := R(-X, -Z, X, Z)
	for k in P.floors.size():
		var s := _storey(c, k)
		s.stairs.append([stair_r, true, true])
		s.cars.append(shaft)
		var stair := _room(c, s, "stair", [R(ci.position.x, ci.position.y, sp, ci.end.y)])
		var lift := _room(c, s, "lift", [R(sp, ci.position.y, ci.end.x, ci.end.y)])
		var wc1 := _room(c, s, "wc", [R(tx, core.position.y, core.position.x, cm)])
		var wc2 := _room(c, s, "wc", [R(tx, cm, core.position.x, core.end.y)])
		var taken := [core, wc1.rects[0], wc2.rects[0]]
		var hall: Dictionary
		if s.ground:
			hall = _room(c, s, "lobby", _rest(area, taken))
		else:
			var meeting := _room(c, s, "meeting", [R(core.end.x, core.position.y, X, core.end.y)])
			var kitchen := _room(c, s, "kitchenette", [R(core.position.x, kz, core.end.x, core.position.y)])
			taken.append_array([meeting.rects[0], kitchen.rects[0]])
			hall = _room(c, s, "open_plan", _rest(area, taken))
			_link(s, meeting, hall, "door", {"into": meeting, "line": [true, core.end.y]})
			_link(s, kitchen, hall, "open", {"line": [true, kz]})
		_link(s, wc1, hall, "door", {"into": wc1, "line": [false, tx]})
		_link(s, wc2, hall, "door", {"into": wc2, "line": [false, tx]})
		var zf := core.end.y - 0.2
		s.through.append({"a": stair.id, "b": hall.id, "kind": "door", "ax": true, "p": zf, "t": 0.4,
			"o0": TOWER_STAIR_DOOR.x, "o1": TOWER_STAIR_DOOR.y, "into": -1.0})
		s.through.append({"a": lift.id, "b": hall.id, "kind": "lift", "ax": true, "p": zf, "t": 0.4,
			"o0": TOWER_LIFT_DOOR.x, "o1": TOWER_LIFT_DOOR.y, "into": -1.0})
		_build(c, s)


## A seeded office: a core of its own in a bay at the back: the stair, and where the building is four storeys or more
## the lift beside it opening to the front, with the toilets behind the lift. Above the street a kitchenette open to
## the office in a back corner, a meeting room in the front right corner and, on every other storey of a wide building,
## another in the front left; the rest is open plan. At street level the core and a lobby.
static func _office(c: Ctx) -> void:
	var P := c.plan
	var floors: Array = P.floors
	var xs: Array = P.xs
	var zs: Array = P.zs
	var X := c.X
	var Z := c.Z
	var nx := xs.size() - 1
	var i := int((nx - 1) / 2.0)
	var xa := maxf(xs[i], -X)
	var xb := minf(xs[i + 1], X)
	var zc: float = zs[1] - P.col / 2 - GAP - T / 2     # the core's front wall, just clear of the columns
	var lift := floors.size() >= 4
	var sw := clampf(xb - xa - (LIFT + T) - 1.2, 1.9, 2.6) if lift else clampf((xb - xa) * 0.55, 1.9, 2.6)
	var stair_r := _stair_rect(c, R(xa, -Z, xa + sw, zc))
	var ls := xa + sw                                  # the lift's left wall
	var le := ls + LIFT + T                            # and its right
	var lb := zc - LIFT - T                            # and its back
	var shaft := R(ls + T / 2, lb + T / 2, le - T / 2, zc - T / 2)
	var beside := xb - le                              # the strip beside the lift
	var kx0 := (X - 2.6) if nx == 2 else -X
	var kitchen_r := R(kx0, -Z, kx0 + 2.6, -Z + 2.0)
	var mw := minf(3.8, X - (float(xs[nx - 1]) if nx > 2 else 0.0) - 0.3)
	var meet_r := R(X - mw, Z - 3.2, X, Z)
	var meet2_r := R(-X, Z - 3.0, -X + 3.4, Z)
	var area := R(-X, -Z, X, Z)
	for k in floors.size():
		var s := _storey(c, k)
		s.stairs.append([stair_r, true, true])
		var stair := _room(c, s, "stair", [R(xa, -Z, xa + sw, zc)])
		var toilet_rects := []
		var lroom := {}
		if lift:
			s.cars.append(shaft)
			lroom = _room(c, s, "lift", [R(ls, lb, le, zc)])
			toilet_rects.append(R(ls, -Z, xb, lb))
			if beside > 0.2:
				toilet_rects.append(R(le, lb, xb, zc))
		else:
			toilet_rects.append(R(ls, -Z, xb, zc))
		var toilets := _room(c, s, "toilets", toilet_rects)
		var taken := [R(xa, -Z, xb, zc)]
		var rooms := []
		if not s.ground:
			rooms.append(["kitchenette", kitchen_r])
			if mw >= 2.6:
				rooms.append(["meeting", meet_r])
			if nx >= 3 and k % 2 == 0:
				rooms.append(["meeting", meet2_r])
		var made_rooms := []
		for q in rooms:
			taken.append(q[1])
			made_rooms.append(_room(c, s, q[0], [q[1]]))
		var hall := _room(c, s, "lobby" if s.ground else "open_plan", _rest(area, taken))
		_link(s, stair, hall, "door", {"at": stair_r.position.x + 0.65, "into": stair, "line": [true, zc]})
		if lift:
			_link(s, lroom, hall, "lift", {"line": [true, zc]})
		if not lift or beside >= DOOR_W + T + 0.3:
			_link(s, toilets, hall, "door", {"into": toilets, "line": [true, zc]})
		else:
			_link(s, toilets, hall, "door", {"into": toilets, "line": [false, xb], "pos": "lo"})
		for r in made_rooms:
			var q: Rect2 = r.rects[0]
			if r.type == "kitchenette":
				_link(s, r, hall, "open", {"line": [true, q.end.y]})
			else:
				_link(s, r, hall, "door", {"into": r, "line": [true, q.position.y], "pos": "lo" if q.position.x > 0 else "hi"})
		_build(c, s)


# ------------------------------------------------------------------ brick buildings: flats and shops

## A brick building on a concrete frame. Where it is shallow (two bays deep) a landing runs along the back wall, the
## stair at its left end climbing along it and the lift (five storeys and up) at its right end; the flats lie in front
## of it, the full depth of the building to the street. Where it is deep a hall runs down the middle, the stair behind
## it at the left end, the lift at its right end, and flats either side. Flats are two bays wide, or three where a bay
## is left over (the widest have two bedrooms). Each storey is planned as fully as the budget allows (see BUDGET). A
## street level with shop windows has shops with a stock room behind each, opening off the corridor at the back.
static func _masonry(c: Ctx) -> void:
	var P := c.plan
	var floors: Array = P.floors
	var xs: Array = P.xs
	var X := c.X
	var Z := c.Z
	var lift := floors.size() >= 5
	var deep := 2 * Z >= 10.5
	var hd := (LIFT + T) if lift else 1.6           # the landing's depth
	var lw := LIFT + T / 2                          # the lift's width, from the side wall's face
	var shop: bool = P.kind == "shops" or _shopfront(c)
	const LST := 3.4                                # the shallow building's stair, along the back wall
	const SW := 2.3
	const DST := 2.6                                # the deep building's stair, across the back
	var stair_rect: Rect2
	var along_z: bool
	var land_rects: Array
	var lift_rect: Rect2
	var shaft: Rect2
	var rows := []                                  # [rect of the row's units, entrance edge ("z0" or "z1"), units]
	if deep:
		stair_rect = R(-X, -Z, -X + DST, -hd / 2)
		along_z = true
		land_rects = [R(-X, -hd / 2, X - (lw if lift else 0.0), hd / 2)]
		lift_rect = R(X - lw, -hd / 2, X, hd / 2)
		shaft = Rect2(X - LIFT, -hd / 2 + T / 2, LIFT, LIFT)
		rows.append([R(-X + DST, -Z, X, -hd / 2), "z1", _units(xs, -X + DST, X, 5.9)])
		rows.append([R(-X, hd / 2, X, Z), "z0", _units(xs, -X, X, 5.9)])
	else:
		stair_rect = R(-X, -Z, -X + LST, -Z + SW)
		along_z = false
		var units := _units(xs, -X, X, 5.9)
		land_rects = [R(-X + LST, -Z, X - (lw if lift else 0.0), -Z + hd), R(-X + LST, -Z + hd, units[0][1], -Z + SW)]
		lift_rect = R(X - lw, -Z, X, -Z + hd)
		shaft = Rect2(X - LIFT, -Z, LIFT, LIFT)
		rows.append([R(-X, -Z + hd, X, Z), "z0", units])
	var stair_r := _stair_rect(c, stair_rect)
	for k in floors.size():
		var share := (BUDGET - made(c)) / float(floors.size() - k)
		var n0 := c.b.pieces.size()
		var r0 := c.rooms.size()
		var d0 := c.doors.size()
		var id0 := c.next_id
		for level in ["full", "compact"]:
			var s := _storey(c, k)
			s.stairs.append([stair_r, along_z, true])
			if lift:
				s.cars.append(shaft)
			var stair := _room(c, s, "stair", [stair_rect])
			var land := _room(c, s, "corridor" if s.ground and shop else "landing", land_rects)
			if along_z:
				_link(s, stair, land, "door", {"at": stair_r.position.x + 0.65, "into": stair, "line": [true, stair_rect.end.y]})
			else:
				_link(s, stair, land, "door", {"at": stair_r.position.y + 0.65, "into": stair, "line": [false, stair_rect.end.x]})
			if lift:
				var lroom := _room(c, s, "lift", [lift_rect])
				_link(s, lroom, land, "lift", {"line": [false, lift_rect.position.x]})
			for row in rows:
				var rr: Rect2 = row[0]
				var edge: String = row[1]
				var units: Array = row[2]
				for u in units.size():
					var x0: float = units[u][0]
					var x1: float = units[u][1]
					var z0 := rr.position.y
					var e0 := x0
					# The first unit of a shallow building starts in front of the stair, and opens off the landing
					# beside it.
					if not deep and u == 0:
						z0 = -Z + SW
						e0 = -X + LST
					var ur := R(x0, z0, x1, rr.end.y)
					if s.ground and shop and edge == "z0":
						_shop(c, s, ur, e0, x1, land)
					else:
						_flat(c, s, ur, edge, e0, x1, land, level)
			_build(c, s)
			if level == "compact" or c.b.pieces.size() - n0 <= share * 1.1:
				break
			_undo(c, n0)
			c.rooms.resize(r0)
			c.doors.resize(d0)
			c.next_id = id0


## Splits from a to e into units at grid lines, each at least min_w wide: two bays, or three where one is left over.
static func _units(xs: Array, a: float, e: float, min_w: float) -> Array:
	var out := []
	var at := a
	for x in xs:
		if x - at >= min_w - 0.001 and e - x >= min_w - 0.001:
			out.append([at, x])
			at = x
	out.append([at, e])
	return out


## A flat in rect r, its front door on edge ("z0": its back, "z1": its front) somewhere from e0 to e1 along x, off
## the landing or hall `land`. Windows are on the far side. Along the far wall a bedroom and the living room (and a
## second bedroom in the widest); along the door's side the bathroom and the kitchen, open to the living room. "full":
## the flat's own hall runs from the front door to the far wall between them, and every room opens off it (the living
## room of a two-bedroom flat through the kitchen). "compact": no hall; the front door opens into the kitchen, the
## bathroom opens off the kitchen and the bedrooms off the living room.
static func _flat(c: Ctx, s: Storey, r: Rect2, edge: String, e0: float, e1: float, land: Dictionary, level: String) -> void:
	var Uw := r.size.x
	var Dv := r.size.y
	var two := Uw >= 10.8
	var full := level == "full" and Uw >= 7.2
	var hw := HALL if full else 0.0
	var a := clampf(Uw * 0.36, 2.7, 3.5)
	const B2 := 2.9
	# The front door: into the hall, or into the kitchen; the flat is turned end for end where that puts it off the
	# landing.
	var flip := false
	var lo := e0 - r.position.x
	var hi := e1 - r.position.x
	var need := DOOR_W + T + 0.3
	var d0 := a
	var d1 := (a + hw) if full else Uw
	if minf(d1, hi) - maxf(d0, lo) < need:
		if minf(d1, Uw - lo) - maxf(d0, Uw - hi) >= need:
			flip = true
		elif full:
			a = clampf(lo + 0.1, 2.4, Uw - hw - 2.3)
	var db := clampf(4.2 / a, 1.5, 2.0)
	# A narrow bathroom is made deeper, so a shower tray still fits beside the space kept in front of its door.
	if a < 2.8:
		db = maxf(db, 1.85)
	var dk := clampf(Dv * 0.38, 2.0, 2.8)
	# A local rect (u across from the left, v in from the door's edge) as one in the building's coordinates.
	var at := func(u0: float, v0: float, u1: float, v1: float) -> Rect2:
		var x0 := (r.end.x - u1) if flip else (r.position.x + u0)
		var x1 := (r.end.x - u0) if flip else (r.position.x + u1)
		var z0 := (r.position.y + v0) if edge == "z0" else (r.end.y - v1)
		var z1 := (r.position.y + v1) if edge == "z0" else (r.end.y - v0)
		return R(x0, z0, x1, z1)
	var unit := c.next_id
	var ex := {"unit": unit}
	if Uw < STUDIO_W:
		# Too narrow for a flat of separate rooms: a studio, one room with the bed and the kitchen in it, and a
		# bathroom beside the front door.
		var bw := clampf(Uw - 1.4, 1.4, 2.4)
		var sb := _room(c, s, "bathroom", [at.call(0.0, 0.0, bw, db)], ex)
		var strip: Rect2 = at.call(bw, 0.0, Uw, db)
		var st := _room(c, s, "studio", [strip, at.call(0.0, db, Uw, Dv)], ex)
		var dz := r.position.y if edge == "z0" else r.end.y
		_link(s, st, land, "door", {"into": st, "line": [true, dz], "at": clampf(strip.get_center().x, e0, maxf(e0, e1))})
		_link(s, sb, st, "door", {"into": sb})
		return
	var bath := _room(c, s, "bathroom", [at.call(0.0, 0.0, a, db)], ex)
	var bed := _room(c, s, "bedroom", [at.call(0.0, db, a, Dv)], ex)
	var kitchen := _room(c, s, "kitchen", [at.call(a + hw, 0.0, Uw, dk)], ex)
	var bed2 := {}
	var living: Dictionary
	if two and full:
		bed2 = _room(c, s, "bedroom", [at.call(a + hw, dk, a + hw + B2, Dv)], ex)
		living = _room(c, s, "living", [at.call(a + hw + B2, dk, Uw, Dv)], ex)
	elif two:
		living = _room(c, s, "living", [at.call(a, dk, Uw - B2, Dv)], ex)
		bed2 = _room(c, s, "bedroom", [at.call(Uw - B2, dk, Uw, Dv)], ex)
	else:
		living = _room(c, s, "living", [at.call(a + hw, dk, Uw, Dv)], ex)
	var dl := r.position.y if edge == "z0" else r.end.y
	var kz: float = (r.position.y + dk) if edge == "z0" else (r.end.y - dk)
	_link(s, kitchen, living, "open", {"line": [true, kz]})
	if full:
		var hr: Rect2 = at.call(a, 0.0, a + hw, Dv)
		var hall := _room(c, s, "hall", [hr], ex)
		_link(s, hall, land, "door", {"into": hall, "line": [true, dl], "at": hr.get_center().x})
		for q in [bath, bed, kitchen]:
			_link(s, q, hall, "door", {"into": q})
		_link(s, bed2 if two else living, hall, "door", {"into": bed2 if two else living})
	else:
		var kr: Rect2 = at.call(a, 0.0, Uw, dk)
		var x0 := maxf(kr.position.x, e0)
		var x1 := minf(kr.end.x, e1)
		_link(s, kitchen, land, "door", {"into": kitchen, "line": [true, dl], "at": clampf(x0 + 0.8, x0, maxf(x0, x1))})
		_link(s, bath, kitchen, "door", {"into": bath})
		_link(s, bed, living, "door", {"into": bed})
		if two:
			_link(s, bed2, living, "door", {"into": bed2})


## A shop in rect r: the shop floor at the front and a stock room 2.2 m deep behind it, through a door, with a door
## from the stock room to the corridor at the back somewhere from e0 to e1 along x.
static func _shop(c: Ctx, s: Storey, r: Rect2, e0: float, e1: float, land: Dictionary) -> void:
	var unit := c.next_id
	var stock := _room(c, s, "stock", [R(r.position.x, r.position.y, r.end.x, r.position.y + 2.2)], {"unit": unit})
	var floor := _room(c, s, "shop", [R(r.position.x, r.position.y + 2.2, r.end.x, r.end.y)], {"unit": unit})
	_link(s, stock, land, "door", {"into": stock, "line": [true, r.position.y], "at": clampf(e0 + 0.8, e0, e1)})
	_link(s, floor, stock, "door", {"into": stock})


## Whether the ground floor has shop windows along the front.
static func _shopfront(c: Ctx) -> bool:
	for i in c.first:
		var p: Structure.Piece = c.b.pieces[i]
		if p.mat == "glass" and p.pos.y - p.size.y / 2 < 0.05 and p.pos.z - c.org.z > c.plan.D / 2 - 0.7 and p.size.y > 2.5:
			return true
	return false


# ------------------------------------------------------------------ car park, warehouse, church

## A car park: a walled stair in the back corner bay on every deck, and at street level a pay booth by the way in at
## the front; the rest of each deck is the parking.
static func _car_park(c: Ctx) -> void:
	var P := c.plan
	var floors: Array = P.floors
	var xs: Array = P.xs
	var zs: Array = P.zs
	var X := c.X - GAP
	var Z := c.Z - GAP
	var S := _fit(c, R(-X, -Z, xs[1], zs[1]), floors)
	var g: Dictionary = floors[0]
	var n := xs.size() - 1
	var bx0: float = xs[n - 1]
	var bz0: float = zs[zs.size() - 2]
	var B := _fit(c, R(bx0, bz0, X, Z), [g])
	var booth := R(B.end.x - 2.2, B.end.y - 2.0, B.end.x, B.end.y) if B.size.x >= 2.4 and B.size.y >= 2.4 else Rect2()
	var m := T + GAP
	var stair_r := Rect2(S.position + Vector2(m, m), S.size - Vector2(2 * m, 2 * m))
	var area := R(-c.X, -c.Z, c.X, c.Z)
	for k in floors.size():
		var s := _storey(c, k)
		var taken := []
		var stair := {}
		if S.size.x >= 2.6 and S.size.y >= 2.8:
			s.stairs.append([stair_r, true, true])
			stair = _room(c, s, "stair", [S], {"enclose": true})
			taken.append(S)
		var bo := {}
		if s.ground and booth.has_area():
			bo = _room(c, s, "pay_booth", [booth], {"enclose": true})
			taken.append(booth)
		var deck := _room(c, s, "parking", _rest(area, taken))
		if not stair.is_empty():
			_link(s, stair, deck, "door", {"into": stair, "line": [true, S.end.y - T / 2 - GAP], "at": stair_r.position.x + 0.65})
		if not bo.is_empty():
			_link(s, bo, deck, "door", {"into": bo, "line": [false, booth.position.x + T / 2 + GAP], "pos": "lo"})
		_build(c, s)


## A warehouse: an office and a toilet walled off in the back corner, their walls well short of the roof.
static func _warehouse(c: Ctx) -> void:
	var X := c.X
	var Z := c.Z
	var s := _storey(c, 0)
	s.cap = 2.7
	var office := _room(c, s, "office", [R(-X, -Z, -X + 2.5, -Z + 2.8)])
	var toilet := _room(c, s, "wc", [R(-X + 2.5, -Z, -X + 3.8, -Z + 2.8)])
	var floor := _room(c, s, "warehouse_floor", _rest(R(-X, -Z, X, Z), [R(-X, -Z, -X + 3.8, -Z + 2.8)]))
	_link(s, office, floor, "door", {"into": office, "line": [true, -Z + 2.8]})
	_link(s, toilet, floor, "door", {"into": toilet, "line": [true, -Z + 2.8]})
	_build(c, s)


## A church: a vestry walled off in the back corner of the nave, beside the end window.
static func _church(c: Ctx) -> void:
	var X := c.X
	var Z := c.Z
	var s := _storey(c, 0)
	s.cap = 2.8
	var v := R(X - 2.8, Z - 3.6, X, Z)
	var vestry := _room(c, s, "vestry", [v])
	var nave := _room(c, s, "nave", _rest(R(-X, -Z, X, Z), [v]))
	_link(s, vestry, nave, "door", {"into": vestry, "line": [true, v.position.y], "pos": "lo"})
	_build(c, s)


# ------------------------------------------------------------------ houses

## Houses side by side (a terrace) or one on its own (more_buildings.gd), each from plan.houses[k].x0 to x1 inside its
## walls. Every house has its own stair in the back corner on its left. At street level: a hall from the front door
## past the stair, a living room across the front opening off it (with a study beside it in a wide house), and the
## kitchen behind, open to the living room, with a store beside it where the back is wide. Upstairs: a landing in front
## of the stair, a bathroom behind it (and a linen store where there is room), and two or three bedrooms across the
## front, each opening off the landing. Every room of a house carries the house's number as its unit.
static func _houses(c: Ctx) -> void:
	var P := c.plan
	var Z := c.Z
	const SW := 2.3           # the stair's width, from the house's left wall
	const SD := 3.4           # and its depth from the back wall
	const HALL := 1.5
	const LAND := 1.5         # the landing's depth, in front of the bathroom
	var sb := -Z + SD         # the line in front of the stair
	for k in P.floors.size():
		var s := _storey(c, k)
		for u in P.houses.size():
			var XL: float = P.houses[u].x0
			var XR: float = P.houses[u].x1
			var w := XR - XL
			var unit := {"unit": u}
			var S := R(XL, -Z, XL + SW, sb)
			s.stairs.append([_stair_rect(c, S), false, true])
			var stair := _room(c, s, "stair", [S], unit)
			var back := XR - (XL + SW)              # the width behind, right of the stair
			if s.ground:
				var hall := _room(c, s, "hall", [R(XL, sb, XL + HALL, Z)], unit)
				_link(s, stair, hall, "door", {"into": stair, "pos": "mid"})
				var wide := w >= 8.0
				var mx := XL + HALL + (XR - XL - HALL) * 0.6 if wide else XR
				var living := _room(c, s, "living", [R(XL + HALL, sb, mx, Z)], unit)
				_link(s, hall, living, "door", {"into": living})
				if wide:
					var study := _room(c, s, "office", [R(mx, sb, XR, Z)], unit)
					_link(s, living, study, "door", {"into": study})
				var kw := back if back <= 4.4 else minf(4.2, back - 1.3)
				var kitchen := _room(c, s, "kitchen", [R(XL + SW, -Z, XL + SW + kw, sb)], unit)
				_link(s, kitchen, living, "open", {"line": [true, sb]})
				if kw < back - 0.05:
					var store := _room(c, s, "store", [R(XL + SW + kw, -Z, XR, sb)], unit)
					_link(s, store, kitchen, "door", {"into": store})
			else:
				var lz := sb - LAND
				var landing := _room(c, s, "landing", [R(XL + SW, lz, XR, sb)], unit)
				_link(s, stair, landing, "door", {"into": stair, "pos": "mid"})
				# The bathroom takes the whole width behind the landing where that is no more than a bathroom needs;
				# past that it keeps 2.5 to 2.8 m and leaves at least 0.9 m for a linen cupboard (room for its door).
				var bw := back if back <= 3.4 else minf(2.8, back - 0.9)
				var bath := _room(c, s, "bathroom", [R(XL + SW, -Z, XL + SW + bw, lz)], unit)
				# Its door opens out onto the landing, leaving the small room its floor for the fittings.
				_link(s, landing, bath, "door", {"into": landing})
				if bw < back - 0.05:
					var linen := _room(c, s, "linen", [R(XL + SW + bw, -Z, XR, lz)], unit)
					_link(s, landing, linen, "door", {"into": linen})
				# Bedrooms across the front, each wide enough to share at least 1.2 m with the landing.
				var cuts: Array = [XL]
				var first_end := XL + SW + (1.2 if w >= 6.2 else 1.0)
				if w >= 8.0:
					cuts.append(first_end)
					cuts.append(first_end + (XR - first_end) / 2)
				elif w >= 5.0:
					cuts.append(first_end)
				cuts.append(XR)
				for q in cuts.size() - 1:
					var bed := _room(c, s, "bedroom", [R(cuts[q], sb, cuts[q + 1], Z)], unit)
					_link(s, landing, bed, "door", {"into": bed, "line": [true, sb]})
		_build(c, s)


# ------------------------------------------------------------------ shaped frame buildings

## A frame building whose storeys are not plain rectangles (more_buildings.gd's L, U and T shapes and stepped towers):
## plan.shapes[k] holds storey k's floor as rects (x, z) inside its outer walls, plan.stair the stair's rect (the same
## on every storey, inside every storey's floor). Each storey: the stair, toilets beside it, a kitchenette where there
## is room, a meeting room in the far end of the longest wing, and open plan through the rest, its wings open to each
## other.
static func _shaped(c: Ctx) -> void:
	var P := c.plan
	var S: Rect2 = P.stair
	var stair_r := _fit(c, S.grow(-(T / 2 + GAP)), P.floors)
	for k in P.floors.size():
		var s := _storey(c, k)
		var floor: Array = P.shapes[k]
		var taken: Array = []
		if stair_r.size.x >= 2.2 and stair_r.size.y >= 2.6:
			s.stairs.append([stair_r, stair_r.size.y > stair_r.size.x, true])
		var stair := _room(c, s, "stair", [S], {"enclose": false})
		taken.append(S)
		# Toilets beside the stair, along its longer side, in whichever floor rect holds them.
		var wc := Rect2()
		var cand: Array = []
		if S.size.x >= S.size.y:
			cand = [R(S.position.x, S.end.y, S.position.x + 2.2, S.end.y + 2.0), R(S.position.x, S.position.y - 2.0, S.position.x + 2.2, S.position.y)]
		else:
			cand = [R(S.end.x, S.position.y, S.end.x + 2.0, S.position.y + 2.2), R(S.position.x - 2.0, S.position.y, S.position.x, S.position.y + 2.2)]
		cand.append_array([R(S.end.x, S.position.y, S.end.x + 2.0, S.position.y + 2.4), R(S.position.x, S.end.y, S.position.x + 2.2, S.end.y + 2.0)])
		for q: Rect2 in cand:
			if _covered(q, floor):
				wc = q
				break
		var toilets := {}
		if wc.has_area():
			toilets = _room(c, s, "toilets", [wc])
			taken.append(wc)
		# A meeting room in the corner farthest from the stair, of the bay farthest from it, where that bay is big
		# enough and the room keeps clear of the stair and the toilets.
		var far: Rect2 = floor[0]
		var sc := S.get_center()
		for f: Rect2 in floor:
			if f.get_center().distance_to(sc) > far.get_center().distance_to(sc):
				far = f
		var meet := Rect2()
		if far.size.x >= 3.8 and far.size.y >= 3.8:
			var w := minf(4.2, far.size.x * 0.62)
			var d := minf(3.6, far.size.y * 0.75)
			var x0 := far.position.x if absf(far.position.x - sc.x) > absf(far.end.x - sc.x) else far.end.x - w
			var z0 := far.position.y if absf(far.position.y - sc.y) > absf(far.end.y - sc.y) else far.end.y - d
			meet = Rect2(x0, z0, w, d)
			if meet.intersects(S.grow(0.5)) or (wc.has_area() and meet.intersects(wc.grow(0.5))):
				meet = Rect2()
		var meeting := {}
		# Too small a room to meet in (a narrow bay of a large variation, variants.gd) stays open plan.
		if meet.has_area() and meet.get_area() >= 7.8:
			meeting = _room(c, s, "meeting", [meet])
			taken.append(meet)
		var rest: Array = []
		for f: Rect2 in floor:
			rest.append_array(_rest(f, taken))
		var open := _room(c, s, "open_plan", rest)
		_link(s, stair, open, "door", {"into": stair})
		if not toilets.is_empty():
			_link(s, toilets, open, "door", {"into": toilets})
		if not meeting.is_empty():
			_link(s, meeting, open, "door", {"into": meeting})
		_build(c, s)


## True when rect q lies within the union of the rects in floor (which don't overlap).
static func _covered(q: Rect2, floor: Array) -> bool:
	var a := 0.0
	for f: Rect2 in floor:
		a += q.intersection(f).get_area()
	return a >= q.get_area() - 0.01

