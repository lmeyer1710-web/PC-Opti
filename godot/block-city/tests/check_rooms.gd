extends SceneTree
## Checks the room layouts (InteriorWalls) and what is in the rooms (Furniture), for the classic block and the seeded
## maps that check_seeds.gd builds: on every storey every room can be reached from the stair (or, in a building of one
## storey, from its main room; in a terrace, from a stair) through doors and open sides; no two rooms overlap; every door opening is clear (no
## wall, furniture or anything else in it but the door's own leaves) and so is the floor for 60 cm either side of it;
## no wall stands across an open side; every bathroom, WC and toilet has a toilet and a basin, and every bathroom a
## shower or a bath; every flat has a living room, a kitchen, a bedroom and a bathroom; and rooms are of a sensible
## size for their type. Prints the size range of each type. Exits with an error code if anything fails.

const SEEDS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 42, 1234, 99991, 271828]
## The further kinds (more_buildings.gd), each built on every lot for these seeds as check_kinds.gd builds them.
const KINDS := ["terrace", "house", "factory", "car_park", "shaped", "stepped", "petal", "bays", "diagrid", "tapered", "leaning",
	"slab_block", "podium_tower", "courtyard", "braced_tower", "flats_block", "mixed_use", "timber_tower", "mill"]
const KIND_SEEDS := [1, 2, 3, 5]
## Clear floor area (m^2) a room of each type may have; a guest room counts with its bathroom.
const SIZES := {"bathroom": [1.6, 6.5], "wc": [1.5, 6.0], "bedroom": [6.5, 22.0], "guest_room": [14.0, 28.0],
	"kitchen": [3.5, 16.0], "living": [6.5, 40.0], "meeting": [7.0, 30.0]}

var bad := 0
var rooms_seen := 0
var doors_seen := 0
var sizes := {}


func _init() -> void:
	for s in Buildings.layout(1):
		_check(s, "block")
	for seed in SEEDS:
		var m := Generator.map(seed, 1)
		for s in m.structures:
			_check(s, "seed %d" % seed)
	# Each of the further kinds on every lot, as check_kinds.gd builds them.
	for kind in KINDS:
		for seed in KIND_SEEDS:
			for lot in Generator.LOTS.size():
				var rng := RandomNumberGenerator.new()
				rng.seed = hash([seed, kind, lot])
				var made := Generator.build(kind, Generator.LOTS[lot], Generator.LOT_SIZE[lot], 1, 20000, rng, kind)
				_check(made.structure, "%s seed %d lot %d" % [kind, seed, lot])
	var types := sizes.keys()
	types.sort()
	for t in types:
		var v: Array = sizes[t]
		print("  %-16s %4d rooms, %5.1f to %5.1f m2" % [t, v[2], v[0], v[1]])
	print("rooms: %d, doors: %d, problems: %d" % [rooms_seen, doors_seen, bad])
	quit(1 if bad > 0 else 0)


func _fail(where: String, msg: String) -> void:
	bad += 1
	if bad <= 400:
		print("  FAILED %s: %s" % [where, msg])


func _area(r: Dictionary) -> float:
	var a := 0.0
	for q: Rect2 in r.rects:
		a += q.get_area()
	return a


func _check(s: Structure, map: String) -> void:
	if s.rooms.is_empty():
		return
	var where := "%s %s" % [map, s.name]
	var by_id := {}
	var storeys := {}
	for r in s.rooms:
		by_id[r.id] = r
		storeys[r.storey] = storeys.get(r.storey, []) + [r]
		rooms_seen += 1
	var adj := {}
	for d in s.doors:
		doors_seen += 1
		for pair in [[d.rooms[0], d.rooms[1]], [d.rooms[1], d.rooms[0]]]:
			adj[pair[0]] = adj.get(pair[0], []) + [pair[1]]
	# Reachable from the stair, or from the biggest room where there is none; no overlaps.
	for k in storeys:
		var list: Array = storeys[k]
		# Every stair is a way in (a terrace has one in each house), or the biggest room where there is none.
		var roots: Array = list.filter(func(r): return r.type == "stair")
		if roots.is_empty():
			var big: Dictionary = list[0]
			for r in list:
				if _area(r) > _area(big):
					big = r
			roots = [big]
		var root: Dictionary = roots[0]
		var seen := {}
		var todo := []
		for r in roots:
			seen[r.id] = true
			todo.append(r.id)
		while not todo.is_empty():
			var at: int = todo.pop_back()
			for n in adj.get(at, []):
				if not seen.has(n):
					seen[n] = true
					todo.append(n)
		for r in list:
			if not seen.has(r.id):
				_fail(where, "storey %d: %s %d can't be reached from the %s" % [k, r.type, r.id, root.type])
		for i in list.size():
			for j in range(i + 1, list.size()):
				for a: Rect2 in list[i].rects:
					for b: Rect2 in list[j].rects:
						var o := a.intersection(b)
						if o.size.x > 0.01 and o.size.y > 0.01:
							_fail(where, "storey %d: %s %d overlaps %s %d" % [k, list[i].type, list[i].id, list[j].type, list[j].id])
	# The pieces, in a grid of 2 m cells.
	var grid := {}
	var by_piece := {}
	for i in s.pieces.size():
		var p: Structure.Piece = s.pieces[i]
		by_piece[p.id] = p
		var lo := ((p.pos - p.size / 2) / 2.0).floor()
		var hi := ((p.pos + p.size / 2) / 2.0).floor()
		for x in range(int(lo.x), int(hi.x) + 1):
			for y in range(int(lo.y), int(hi.y) + 1):
				for z in range(int(lo.z), int(hi.z) + 1):
					var key := Vector3i(x, y, z)
					if not grid.has(key):
						grid[key] = []
					grid[key].append(p)
	var o := s.origin
	for d in s.doors:
		var a: float = d.o0
		var e: float = d.o1
		var p: float = d.p
		var t: float = d.t
		var y0: float = d.y0
		if d.kind == "open":
			for q in _in_box(grid, d.ax, o, p - 0.3, p + 0.3, a + 0.1, e - 0.1, y0 + 0.05, y0 + 2.0):
				if q.mat == "plaster" or q.part == "furniture":
					_fail(where, "storey %d: a %s %s stands across the open side between %s and %s" % [d.storey, q.mat, q.kind, _name(by_id, d.rooms[0]), _name(by_id, d.rooms[1])])
					break
			continue
		for q in _in_box(grid, d.ax, o, p - t / 2 + 0.01, p + t / 2 - 0.01, a + 0.02, e - 0.02, y0 + 0.05, y0 + d.h - 0.05):
			if not q.id in d.leaves:
				_fail(where, "storey %d: a %s %s stands in the door between %s and %s" % [d.storey, q.mat, q.kind, _name(by_id, d.rooms[0]), _name(by_id, d.rooms[1])])
				break
		for side in [-1.0, 1.0]:
			var n0: float = p + side * t / 2
			var n1: float = p + side * (t / 2 + 0.6)
			for q in _in_box(grid, d.ax, o, minf(n0, n1), maxf(n0, n1), a + 0.02, e - 0.02, y0 + 0.05, y0 + 1.8):
				if q.part == "furniture":
					_fail(where, "storey %d: %s furniture in front of the door between %s and %s" % [d.storey, q.mat, _name(by_id, d.rooms[0]), _name(by_id, d.rooms[1])])
					break
	# Fittings in the washrooms, the rooms of each flat, and sizes.
	var units := {}
	for r in s.rooms:
		var kinds := {}
		for it in r.items:
			kinds[it.kind] = true
			for id in it.ids:
				var q: Structure.Piece = by_piece.get(id)
				if q == null:
					_fail(where, "a %s in %s %d is not among the pieces" % [it.kind, r.type, r.id])
				elif not r.rect.grow(0.05).has_point(Vector2(q.pos.x - o.x, q.pos.z - o.z)):
					_fail(where, "a %s listed in %s %d stands outside it" % [it.kind, r.type, r.id])
		if r.type in InteriorWalls.WET:
			if not (kinds.has("toilet") and kinds.has("basin")):
				_fail(where, "storey %d: %s %d has no toilet or no basin (%s)" % [r.storey, r.type, r.id, kinds.keys()])
			if r.type == "bathroom" and not (kinds.has("shower") or kinds.has("bath")):
				_fail(where, "storey %d: bathroom %d has no shower or bath" % [r.storey, r.id])
		if r.unit >= 0:
			if not units.has(r.unit):
				units[r.unit] = []
			units[r.unit].append(r)
		var area := _area(r)
		if r.type == "guest_room":
			for q in s.rooms:
				if q.unit == r.unit and q.type == "bathroom":
					area += _area(q)
		var v: Array = sizes.get(r.type, [INF, -INF, 0])
		sizes[r.type] = [minf(v[0], area), maxf(v[1], area), v[2] + 1]
		if SIZES.has(r.type) and (area < SIZES[r.type][0] or area > SIZES[r.type][1]):
			_fail(where, "storey %d: %s %d is %.1f m2" % [r.storey, r.type, r.id, area])
	for u in units:
		var types := {}
		for r in units[u]:
			types[r.type] = true
		if types.has("living") or types.has("kitchen"):
			for need in ["living", "kitchen", "bedroom", "bathroom"]:
				if not types.has(need):
					_fail(where, "flat %d has no %s" % [u, need])


func _name(by_id: Dictionary, id: int) -> String:
	return "%s %d" % [by_id[id].type, id] if by_id.has(id) else "room %d" % id


## The pieces overlapping a box given across a wall line (c0..c1), along it (u0..u1) and in height, in the building's
## coordinates; ax: the wall runs along x.
func _in_box(grid: Dictionary, ax: bool, o: Vector3, c0: float, c1: float, u0: float, u1: float, y0: float, y1: float) -> Array:
	var lo := Vector3(u0, y0, c0) if ax else Vector3(c0, y0, u0)
	var hi := Vector3(u1, y1, c1) if ax else Vector3(c1, y1, u1)
	lo += o
	hi += o
	var out := []
	var seen := {}
	var g0 := (lo / 2.0).floor()
	var g1 := (hi / 2.0).floor()
	for x in range(int(g0.x), int(g1.x) + 1):
		for y in range(int(g0.y), int(g1.y) + 1):
			for z in range(int(g0.z), int(g1.z) + 1):
				for q in grid.get(Vector3i(x, y, z), []):
					if seen.has(q.id):
						continue
					seen[q.id] = true
					var a: Vector3 = q.pos - q.size / 2
					var b: Vector3 = q.pos + q.size / 2
					if minf(hi.x, b.x) - maxf(lo.x, a.x) > 0.005 and minf(hi.y, b.y) - maxf(lo.y, a.y) > 0.005 and minf(hi.z, b.z) - maxf(lo.z, a.z) > 0.005:
						out.append(q)
	return out
