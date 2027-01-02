class_name Generator
extends RefCounted
## Maps made from a seed. Seed 0 is the classic block. Any other seed lays out one to three buildings on the lots
## round the square, each one built for that seed: its kind (a brick building on a concrete frame, or an office on a
## steel frame behind glass), its size, its storeys, its materials and colours, and how its front is dressed
## (balconies, awnings over the shops, bands, sills and window frames, a cornice). The same seed always gives the same
## map.
##
## Every building is built as a real one would be, so it stands and comes down the same way the classic ones do:
## concrete footings under every column and wall, columns on a grid, beams under every floor between the columns and
## out to the walls, floor slabs on the beams, and walls of piers, sill walls and lintels round the windows. Dressing
## (bands, sills, frames, awnings, railings) is trim: held up by what it is fixed to, holding nothing up. Each storey
## has its ceiling lights, on the building's wiring (wiring.gd), and a power pole in front with a service drop.

## How often a seeded building is one of the further kinds rather than a brick building or an office, and how the
## further kinds are weighted against each other.
const NEW_KINDS_SHARE := 0.55
const NEW_KINDS := {"terrace": 3.0, "house": 2.0, "factory": 2.5, "car_park": 2.0, "shaped": 3.0, "stepped": 2.0}
## How often a seeded map's last building is one of the towers (towers.gd) instead, and how they are weighted. Only
## the last one, drawn from a generator of its own, so the buildings before it on the map are as they always were.
const TOWER_SHARE := 0.25
const TOWER_KINDS := {"petal": 1.0, "bays": 1.0, "diagrid": 1.0, "tapered": 1.0, "leaning": 1.0}
## How often a seeded map's last building is one of the large variations instead (variants.gd: slabs, podium towers,
## courtyard blocks, braced towers, flats, shops with flats, timber towers, mills). Only the last one, drawn from a
## generator of its own (as the towers are, which still take the last lot when they roll), so the buildings before it
## are as they always were.
const VARIANT_SHARE := 0.5

## Lots round the square: the centre of each, and the largest footprint it takes.
const LOTS := [Vector2(-20, -15), Vector2(6, -22), Vector2(26, -1), Vector2(-26, 14)]
const LOT_SIZE := [Vector2(16, 13), Vector2(16, 12), Vector2(14, 12), Vector2(15, 11)]
## Paint for rendered fronts, window frames and the awnings' canvas.
const RENDER := [0xe8dcc0, 0xcfc6b5, 0xb86b4b, 0x9aa59b, 0xd9c49a, 0x8794a3]
const FRAMES := [0xdcd5c4, 0x2b2b2b, 0x23382f, 0x6b2f2a, 0x34495e, 0xf2efe6]
const CANVAS := [0xb3352a, 0x1f4e79, 0x2e6b3a, 0x3a3a3a, 0xc08a2b, 0x7a2f4f]
const SPANDREL := [0x2f3437, 0x5b6166, 0x3a4a3f, 0x6e5a44]


## The classic block, in the same form as a seeded map.
static func classic(detail: int) -> Dictionary:
	var lots: Array = []
	var S: Dictionary = Buildings.SITES
	for e in [[S.hotel, 14.4, 10.0], [S.glass, 10.8, 10.8], [S.garage, 16.0, 12.0], [S.warehouse, 15.0, 9.0]]:
		lots.append(Rect2(e[0].x - e[1] / 2 - 3, e[0].y - e[2] / 2 - 3, e[1] + 6, e[2] + 6))
	lots.append(Rect2(-11, -5, 26, 22))
	lots.append(Rect2(S.church.x - 8.25, S.church.y - 2.25 - 14.25, 16.5, 28.5))
	return {
		"seed": 0,
		"structures": Buildings.layout(detail),
		"power": {},
		"lots": lots,
		"pits": [],
		"focus": {"name": "hotel", "at": S.hotel, "size": Vector3(14.4, 27.0, 10.0)},
		"buildings": [],
		"ground": Ground.CLASSIC,
	}


## A map for the seed: its structures, its poles and service drops (for cables.gd), the paved lots, and the building
## the camera and the scripted demolition look at first (the tallest).
## only: build just these kinds, one building each, in that order (for tools and checks: --kind in main.gd), in place
## of the seed's own choice of kinds and count.
## variants: false leaves the large variations out (tests whose seed names a building from before they were added).
static func map(seed: int, detail: int, only: Array = [], variants := true) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# The ground under the map, from a generator of its own: the foundations are built for it (Foundations).
	var ground := Ground.pick(seed)
	Foundations.site = ground
	var count := rng.randi_range(1, 3)
	if not only.is_empty():
		count = mini(only.size(), LOTS.size())
	var lots := range(LOTS.size())
	# Shuffle the lots with the map's own generator (shuffle() would use the global one).
	for k in range(lots.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var t: int = lots[k]
		lots[k] = lots[j]
		lots[j] = t
	var out: Array[Structure] = []
	var info: Array = []
	# The further kinds (more_buildings.gd) are picked with a generator of their own, so a map whose buildings are all
	# of the first two kinds is the same as it was before they were added.
	var pick := RandomNumberGenerator.new()
	pick.seed = hash([seed, "kinds"])
	for n in count:
		var lot: int = lots[n]
		var kind := ""
		if not only.is_empty():
			kind = only[n]
		elif pick.randf() < NEW_KINDS_SHARE:
			kind = _weighted(pick, NEW_KINDS)
		else:
			kind = "office" if rng.randf() < 0.4 else "masonry"
		var use := rng
		if only.is_empty() and variants and n == count - 1:
			var vr := RandomNumberGenerator.new()
			vr.seed = hash([seed, "variants", lot])
			if vr.randf() < VARIANT_SHARE:
				kind = _weighted(vr, Variants.KINDS)
				use = vr
		if only.is_empty() and n == count - 1:
			var roll := RandomNumberGenerator.new()
			roll.seed = hash([seed, "towers"])
			if roll.randf() < TOWER_SHARE:
				var tower := RandomNumberGenerator.new()
				tower.seed = hash([seed, "tower kind", lot])
				kind = _weighted(tower, TOWER_KINDS)
				use = tower
		var made := build(kind, LOTS[lot], LOT_SIZE[lot], detail, 20000 + n * 10000, use, "building %d" % (n + 1))
		Foundations.adapt(made.structure, int(made.get("storeys", 3)), int(made.get("basement", 0)), TOWER_KINDS.has(kind))
		out.append(made.structure)
		made.at = LOTS[lot]
		info.append(made)
	# A pole in front of each building, by its right-hand corner, with a service drop to the first floor. The poles
	# are strung together from left to right; the first carries the transformer.
	var order := range(info.size())
	order.sort_custom(func(a, b): return info[a].at.x < info[b].at.x)
	var poles: Array[Vector2] = []
	var drops: Array = []
	for k in order:
		var m: Dictionary = info[k]
		var at: Vector2 = m.at
		var P := Vector2(at.x + m.size.x / 2 + 1.6, at.y + m.size.z / 2 + 2.6)
		poles.append(P)
		drops.append({"pole": poles.size() - 1, "at": Vector3(at.x + m.size.x / 2 - 0.4, m.drop_y, at.y + m.size.z / 2 + 0.02)})
	var spans: Array = []
	for k in range(poles.size() - 1):
		spans.append([k, k + 1])
	for k in poles.size():
		out.append(Buildings.pole(poles[k], detail, 70000 + k * 100, k == 0))
	var paved: Array = []
	var pits: Array = []
	for m in info:
		paved.append(Rect2(m.at.x - m.size.x / 2 - 3, m.at.y - m.size.z / 2 - 3, m.size.x + 6, m.size.z + 6))
		if m.basement > 0:
			pits.append(Rect2(m.at.x - m.size.x / 2, m.at.y - m.size.z / 2, m.size.x, m.size.z))
	var tallest: Dictionary = info[0]
	for m in info:
		if m.size.y > tallest.size.y:
			tallest = m
	Foundations.site = Ground.CLASSIC
	return {
		"seed": seed,
		"ground": ground,
		"structures": out,
		"power": {"poles": poles, "spans": spans, "drops": drops, "transformer": 0},
		"lots": paved,
		"pits": pits,
		"focus": {"name": tallest.structure.name, "at": tallest.at, "size": tallest.size},
		"buildings": info.map(func(m): return {"name": m.structure.name, "label": m.structure.label, "kind": m.kind, "storeys": m.storeys, "size": m.size, "basement": m.basement,
			"frame": Members.describe(m.structure) if m.structure.system != "" else m.get("frame", "steel frame" if m.kind == "office" else "concrete frame"),
			"system": m.structure.system, "redundancy": m.structure.redundancy, "foundation": m.structure.foundation}),
	}


## What is left of rect r with `cut` taken out of it: up to four rects.
static func subtract(r: Rect2, cut: Rect2) -> Array:
	var c := r.intersection(cut)
	if c.size.x <= 0.0 or c.size.y <= 0.0:
		return [r]
	var out: Array = []
	if c.position.y > r.position.y:
		out.append(Rect2(r.position.x, r.position.y, r.size.x, c.position.y - r.position.y))
	if c.end.y < r.end.y:
		out.append(Rect2(r.position.x, c.end.y, r.size.x, r.end.y - c.end.y))
	if c.position.x > r.position.x:
		out.append(Rect2(r.position.x, c.position.y, c.position.x - r.position.x, c.size.y))
	if c.end.x < r.end.x:
		out.append(Rect2(c.end.x, c.position.y, r.end.x - c.end.x, c.size.y))
	return out


static func subtract_all(rects: Array, cuts: Array) -> Array:
	var out := rects.duplicate()
	for cut in cuts:
		var next: Array = []
		for r in out:
			next.append_array(subtract(r, cut))
		out = next
	return out


## One building of a kind on a lot (centre at, largest footprint lot): see masonry(), office() and more_buildings.gd.
static func build(kind: String, at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	match kind:
		"office":
			return office(at, lot, detail, id_base, rng, name)
		"terrace":
			return MoreBuildings.terrace(at, lot, detail, id_base, rng, name)
		"house":
			return MoreBuildings.house(at, lot, detail, id_base, rng, name)
		"factory":
			return MoreBuildings.factory(at, lot, detail, id_base, rng, name)
		"car_park":
			return MoreBuildings.car_park(at, lot, detail, id_base, rng, name)
		"shaped":
			return MoreBuildings.shaped(at, lot, detail, id_base, rng, name, "")
		"stepped":
			return MoreBuildings.shaped(at, lot, detail, id_base, rng, name, "stepped")
		"petal":
			return Towers.petal(at, lot, detail, id_base, rng, name)
		"bays":
			return Towers.bays(at, lot, detail, id_base, rng, name)
		"diagrid":
			return Towers.diagrid(at, lot, detail, id_base, rng, name)
		"tapered":
			return Towers.tapered(at, lot, detail, id_base, rng, name)
		"leaning":
			return Towers.leaning(at, lot, detail, id_base, rng, name)
	if Variants.KINDS.has(kind):
		return Variants.build(kind, at, lot, detail, id_base, rng, name)
	return masonry(at, lot, detail, id_base, rng, name)


static func _weighted(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var total := 0.0
	for k in weights:
		total += weights[k]
	var r := rng.randf() * total
	for k in weights:
		r -= weights[k]
		if r <= 0.0:
			return k
	return weights.keys()[-1]


static func _pick(rng: RandomNumberGenerator, list: Array):
	return list[rng.randi_range(0, list.size() - 1)]


# ------------------------------------------------------------------ basements

const LEVEL := 3.3            # m from one basement floor to the next
const RAFT := 0.6             # thickness of the raft the lowest floor stands on

## How many basement levels a building of this many storeys gets (0 for a low one): taller buildings stand on a pit.
static func basement_levels(storeys: int, rng: RandomNumberGenerator) -> int:
	var roll := rng.randf()
	if storeys >= 9:
		return 2 if roll < 0.6 else 1
	if storeys >= 6:
		return 1 if roll < 0.75 else 0
	return 0


## A basement under a building: dug out as a pit the size of its footprint, `levels` storeys deep. A raft of
## concrete bearing on the ground or carried on piles, as the site calls for (Foundations.basement), retaining walls
## round the sides holding the earth back (fixed: the ground holds them; Soil weighs the earth's push on them), inner
## columns on the grid, beams under each floor out to the walls, and the floors themselves, the top one at street level. The building above stands on that floor; when it comes down hard enough, the floor gives
## way and the rubble drops into the pit. Columns stand at cxs by czs (centre lines), CW square; only the inner ones go
## down into the basement (the walls take the edges). beam_depth: how deep the beams under each basement floor are
## (deeper under a heavy concrete frame, whose edge columns put part of their load on the beams' ends).
static func basement(b: Structure.Builder, W: float, D: float, levels: int, cxs: Array, czs: Array, above: float, T: float, n: int, beam_depth := 0.9, storeys := 8) -> void:
	const WALL := 0.4
	# Below ground the columns (and the floor cells over them) are stouter than above: they carry the whole building.
	var CW := maxf(above, 0.9)
	var bottom := -levels * LEVEL
	b.ground = bottom - RAFT
	var inner_x: Array = cxs.slice(1, cxs.size() - 1)
	var inner_z: Array = czs.slice(1, czs.size() - 1)
	# The raft, on the ground or on piles as the site calls for (Foundations.basement).
	Foundations.basement(b, W, D, bottom, RAFT, cxs, czs, levels, storeys)
	for k in levels:
		var floor_y := -(k + 1) * LEVEL
		var slab_top := -k * LEVEL
		var h := slab_top - T - floor_y
		b.with_mat("concrete", func():
			# Retaining walls, a bay long each: front and back the full width, the sides between them.
			var along := maxi(1, roundi(W / 4.0))
			var across := maxi(1, roundi((D - 2 * WALL) / 4.0))
			Members.member(b, "retaining_wall", func():
				for i in along:
					b.box("block", -W / 2 + i * W / along, floor_y, D / 2 - WALL, W / along, h, WALL, -1.0, true)
					b.box("block", -W / 2 + i * W / along, floor_y, -D / 2, W / along, h, WALL, -1.0, true)
				for j in across:
					var z0 := -D / 2 + WALL + j * (D - 2 * WALL) / across
					b.box("block", -W / 2, floor_y, z0, WALL, h, (D - 2 * WALL) / across, -1.0, true)
					b.box("block", W / 2 - WALL, floor_y, z0, WALL, h, (D - 2 * WALL) / across, -1.0, true))
			for x in inner_x:
				for z in inner_z:
					Members.member(b, "column", func(): b.box("post", x - CW / 2, floor_y, z - CW / 2, CW, h, CW))
			# Beams under the floor above, deep ones (a floor over a basement carries the street-level loads): along the
			# inner grid lines, from wall to column to column to wall.
			var stops_x: Array = [-W / 2 + WALL]
			for x in inner_x:
				stops_x.append(x - CW / 2)
				stops_x.append(x + CW / 2)
			stops_x.append(W / 2 - WALL)
			var stops_z: Array = [-D / 2 + WALL]
			for z in inner_z:
				stops_z.append(z - CW / 2)
				stops_z.append(z + CW / 2)
			stops_z.append(D / 2 - WALL)
			for z in inner_z:
				for m in range(0, stops_x.size(), 2):
					Buildings.beam_x(b, stops_x[m], stops_x[m + 1], z, slab_top - T, beam_depth, 0.5)
			for x in inner_x:
				for m in range(0, stops_z.size(), 2):
					Buildings.beam_z(b, stops_z[m], stops_z[m + 1], x, slab_top - T, beam_depth, 0.5), true)
		_slab_grid(b, W, D, slab_top - T, T, cxs, czs, CW, n)


# ------------------------------------------------------------------ brick on a concrete frame

## A brick (or stone, or rendered) building on a concrete frame, two to eight storeys: a ground floor of concrete
## columns with shop fronts or a solid wall, upper storeys of piers, sill walls, steel lintels and windows round
## inner concrete columns, and a parapet. The front faces +z.
static func masonry(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base)
	var bay_x := snappedf(rng.randf_range(3.3, 4.4), 0.1)
	var bay_z := snappedf(rng.randf_range(4.0, 5.0), 0.1)
	var nx := rng.randi_range(2, 5)
	var nz := rng.randi_range(2, 3)
	while nx > 2 and nx * bay_x > lot.x:
		nx -= 1
	while nz > 2 and nz * bay_z > lot.y:
		nz -= 1
	var W := nx * bay_x
	var D := nz * bay_z
	var N := rng.randi_range(2, 7)
	var G := snappedf(rng.randf_range(3.8, 4.6), 0.1)
	var H := snappedf(rng.randf_range(3.0, 3.5), 0.1)
	const T := 0.4
	const WALL := 0.5
	const CW := 0.8
	const PIER := 0.9
	var walls: String = _pick(rng, ["brick", "brick", "brick_buff", "brick_dark", "stone", "sandstone", "concrete", "precast"])
	# The further materials of the registry (MaterialLib), drawn from a generator of their own so the seed's other
	# choices stay as they were: pale sand-lime brick in place of some red, glazed brick in place of some engineering
	# brick, and marble or terracotta dressing now and then.
	var mrng := Members.own_rng(rng, "masonry materials")
	var m_roll := mrng.randf()
	if walls == "brick" and m_roll < 0.3:
		walls = "calcium_silicate"
	elif walls == "brick_dark" and m_roll < 0.35:
		walls = "glazed_tile"
	# How it stands above the shops: brick or stone piers are load-bearing masonry; cast or precast ones are the
	# columns of a concrete frame. Either way the walls under and over each window only fill the bay (infill).
	var pier_role := "column" if walls in ["concrete", "precast"] else "bearing_wall"
	Members.design(b, "rc_frame_masonry" if pier_role == "bearing_wall" else "rc_frame", Members.pick_redundancy(rng, "masonry"), "pads")
	var render: int = _pick(rng, RENDER) if walls == "concrete" else -1
	# The dressing's own materials: cast or precast bands and cornice (they need concrete's reach), stone of one kind
	# or another for the sills, bases, parapet and coping, and sometimes a granite ground floor.
	var band_mat: String = _pick(rng, ["concrete", "precast"])
	var dress: String = _pick(rng, ["stone", "sandstone", "granite"])
	var d_roll := mrng.randf()
	if d_roll < 0.15:
		dress = "marble"
	elif d_roll < 0.3:
		dress = "terracotta"
	var ground_mat: String = "granite" if rng.randf() < 0.25 else walls
	var frame_paint: int = _pick(rng, FRAMES)
	var shops := rng.randf() < 0.7
	var awnings := shops and rng.randf() < 0.6
	var bands := rng.randf() < 0.65
	var balconies: String = _pick(rng, ["none", "none", "all", "alternate", "middle"])
	var window := rng.randf_range(0.55, 1.0)      # how much of each bay between the piers is window
	var canvas: int = _pick(rng, CANVAS)
	var canvas2: int = _pick(rng, CANVAS)
	var xs: Array = []
	for i in nx + 1:
		xs.append(-W / 2 + i * bay_x)
	var zs: Array = []
	for j in nz + 1:
		zs.append(-D / 2 + j * bay_z)
	var n := Buildings.chunks(detail)
	var col_at := func(c: float, size: float) -> float: return minf(W / 2 - size, maxf(-W / 2, c - size / 2))
	var col_at_z := func(c: float, size: float) -> float: return minf(D / 2 - size, maxf(-D / 2, c - size / 2))
	var inner_x: Array = xs.slice(1, nx)
	var inner_z: Array = zs.slice(1, nz)
	var levels := basement_levels(N + 1, rng)
	if levels > 0:
		basement(b, W, D, levels, xs.map(func(x): return col_at.call(x, CW) + CW / 2), zs.map(func(z): return col_at_z.call(z, CW) + CW / 2), CW, T, n, 0.9, N + 1)
	var balcony_at := func(i: int) -> bool:
		match balconies:
			"all": return true
			"alternate": return i % 2 == 0
			"middle": return i == nx / 2 or (nx % 2 == 0 and i == nx / 2 - 1)
		return false

	# Ground floor: columns on the whole grid.
	b.with_mat("concrete", func():
		for x in xs:
			for z in zs:
				Buildings.column(b, col_at.call(x, CW), 0, col_at_z.call(z, CW), CW, G, CW, 3), true)
	# The front: shop windows in every bay, or a solid wall with a window in each bay.
	for i in nx:
		var x0: float = col_at.call(xs[i], CW) + CW
		var x1: float = col_at.call(xs[i + 1], CW)
		if shops:
			b.with_mat("glass", func(): b.box("board", x0, 0, D / 2 - 0.5, x1 - x0, G, 0.12))
		else:
			_ground_wall(b, ground_mat, x0, x1, D / 2 - WALL - 0.15, G, WALL, true, false)
	# The sides and the back: solid walls with windows; the back has none.
	for j in nz:
		var z0: float = col_at_z.call(zs[j], CW) + CW
		var z1: float = col_at_z.call(zs[j + 1], CW)
		_ground_wall(b, ground_mat, z0, z1, -W / 2 + 0.15, G, WALL, false, true)
		_ground_wall(b, ground_mat, z0, z1, W / 2 - WALL - 0.15, G, WALL, false, true)
	for i in nx:
		var x0: float = col_at.call(xs[i], CW) + CW
		var x1: float = col_at.call(xs[i + 1], CW)
		_ground_wall(b, ground_mat, x0, x1, -D / 2 + 0.15, G, WALL, true, false, false)
	Buildings.slab(b, -W / 2, -D / 2, W, D, G, T, nx * n, nz * n)

	for s in N:
		var y0 := G + T + s * (H + T)
		# Inner columns where the grid lines cross inside the building.
		b.with_mat("concrete", func():
			for x in inner_x:
				for z in inner_z:
					Members.column(b, x - 0.3, y0, z - 0.3, 0.6, H, 0.6, 1), true)
		# Front and back: piers on the grid lines, and a window in each bay.
		for front in [true, false]:
			var z: float = D / 2 - WALL if front else -D / 2
			for x in xs:
				Members.masonry(b, pier_role, walls, true, z, col_at.call(x, PIER), col_at.call(x, PIER) + PIER, y0, H, WALL, 4, 1)
			for i in nx:
				var x0: float = col_at.call(xs[i], PIER) + PIER
				var x1: float = col_at.call(xs[i + 1], PIER)
				_bay(b, walls, true, z, x0, x1, y0, H, WALL, window, front, pier_role)
		# The sides: piers on the inner grid lines, a window in each bay between.
		for x in [-W / 2, W / 2 - WALL]:
			var stops: Array = [-D / 2 + WALL]
			for z in inner_z:
				stops.append(z - PIER / 2)
				stops.append(z + PIER / 2)
			stops.append(D / 2 - WALL)
			for z in inner_z:
				Members.masonry(b, pier_role, walls, false, x, z - PIER / 2, z + PIER / 2, y0, H, WALL, 4, 1)
			for k in range(0, stops.size(), 2):
				_bay(b, walls, false, x, stops[k], stops[k + 1], y0, H, WALL, window, x > 0, pier_role)
		Buildings.slab(b, -W / 2, -D / 2, W, D, y0 + H, T, nx * n, nz * n)
	var roof := G + T + N * (H + T)
	# A parapet round the roof.
	var parapet: String = dress if walls.begins_with("brick") == false or rng.randf() < 0.5 else walls
	b.with_mat(parapet, func():
		for i in nx * 2:
			b.box("block", -W / 2 + i * W / (nx * 2), roof, D / 2 - 0.6, W / (nx * 2), 0.9, 0.6)
			b.box("block", -W / 2 + i * W / (nx * 2), roof, -D / 2, W / (nx * 2), 0.9, 0.6)
		for j in nz * 2:
			var z0 := -D / 2 + 0.6 + j * (D - 1.2) / (nz * 2)
			b.box("block", -W / 2, roof, z0, 0.6, 0.9, (D - 1.2) / (nz * 2))
			b.box("block", W / 2 - 0.6, roof, z0, 0.6, 0.9, (D - 1.2) / (nz * 2)))

	# The hidden structure: footings (or the basement under it all), and beams under every floor.
	for x in (xs if levels == 0 else []):
		for z in zs:
			Buildings.footing(b, col_at.call(x, CW) - 0.4, col_at_z.call(z, CW) - 0.4, CW + 0.8, CW + 0.8)
	for i in (nx if levels == 0 else 0):
		var x0: float = col_at.call(xs[i], CW) + CW + 0.4
		var x1: float = col_at.call(xs[i + 1], CW) - 0.4
		Buildings.footing(b, x0, -D / 2 - 0.15, x1 - x0, 0.8, 0.6)
		if not shops:
			Buildings.footing(b, x0, D / 2 - WALL - 0.3, x1 - x0, 0.8, 0.6)
	for j in (nz if levels == 0 else 0):
		var z0: float = col_at_z.call(zs[j], CW) + CW + 0.4
		var z1: float = col_at_z.call(zs[j + 1], CW) - 0.4
		Buildings.footing(b, -W / 2 - 0.15, z0, 0.8, z1 - z0, 0.6)
		Buildings.footing(b, W / 2 - 0.65, z0, 0.8, z1 - z0, 0.6)
	# Grade beams tie the column pads together along the lines that have no strip footing (the inner lines, and the
	# front where the shop windows leave it open).
	if levels == 0:
		var pxs: Array = xs.map(func(x): return col_at.call(x, CW) + CW / 2)
		var pzs: Array = zs.map(func(z): return col_at_z.call(z, CW) + CW / 2)
		Members.grade_beams(b, pxs, pzs, CW + 0.8, [pzs[0]] + ([] if shops else [pzs[-1]]), [pxs[0], pxs[-1]])
	b.with_mat("concrete", func():
		for z in inner_z:
			for i in nx:
				Buildings.beam_x(b, col_at.call(xs[i], CW) + CW, col_at.call(xs[i + 1], CW), z, G, 0.5)
		for x in inner_x:
			for j in nz:
				Buildings.beam_z(b, col_at_z.call(zs[j], CW) + CW, col_at_z.call(zs[j + 1], CW), x, G, 0.5)
		for s in N:
			var top := G + T + s * (H + T) + H
			var stops_x: Array = [-W / 2 + WALL]
			for x in inner_x:
				stops_x.append(x - 0.3)
				stops_x.append(x + 0.3)
			stops_x.append(W / 2 - WALL)
			var stops_z: Array = [-D / 2 + WALL]
			for z in inner_z:
				stops_z.append(z - 0.3)
				stops_z.append(z + 0.3)
			stops_z.append(D / 2 - WALL)
			for z in inner_z:
				for k in range(0, stops_x.size(), 2):
					Buildings.beam_x(b, stops_x[k], stops_x[k + 1], z, top, 0.4)
			for x in inner_x:
				for k in range(0, stops_z.size(), 2):
					Buildings.beam_z(b, stops_z[k], stops_z[k + 1], x, top, 0.4))

	# Dressing.
	var first := b.pieces.size()
	b.with_mat(dress, func():
		for x in xs:
			var cx: float = col_at.call(x, CW)
			Buildings.trim(b, "+z", D / 2, cx, cx + CW, 0, 0.75, 0.1))
	b.with_mat(band_mat, func():
		for s in N + 1:
			var top := s == N
			if s == 0 or (not top and not bands):
				continue
			var yf := G + s * (H + T)
			var h := T + (0.25 if top else 0.0)
			var y := yf - (0.25 if top else 0.0)
			var out := 0.35 if top else 0.1
			for i in nx:
				var a0: float = xs[i] - (out if i == 0 else 0.0)
				var a1: float = xs[i + 1] + (out if i == nx - 1 else 0.0)
				# No band across a balcony: the balcony slab is there.
				if not (s < N and balcony_at.call(i)):
					Buildings.trim(b, "+z", D / 2, a0, a1, y, h, out)
				Buildings.trim(b, "-z", -D / 2, a0, a1, y, h, out)
			for j in nz:
				Buildings.trim(b, "-x", -W / 2, zs[j], zs[j + 1], y, h, out)
				Buildings.trim(b, "+x", W / 2, zs[j], zs[j + 1], y, h, out))
	b.with_mat(dress, func():
		for i in nx * 2:
			b.box("board", -W / 2 + i * W / (nx * 2), roof + 0.9, D / 2 - 0.6, W / (nx * 2), 0.12, 0.72).trim = true
			b.box("board", -W / 2 + i * W / (nx * 2), roof + 0.9, -D / 2 - 0.12, W / (nx * 2), 0.12, 0.72).trim = true)
	for s in N:
		var y0 := G + T + s * (H + T)
		for i in nx:
			var x0: float = col_at.call(xs[i], PIER) + PIER
			var x1: float = col_at.call(xs[i + 1], PIER)
			var jamb := _jamb(x1 - x0, window)
			var g0 := x0 + jamb
			var g1 := x1 - jamb
			b.with_mat(dress, func():
				Buildings.trim(b, "+z", D / 2, g0 - 0.08, g1 + 0.08, y0 + 0.86, 0.14, 0.12)
				Buildings.trim(b, "-z", -D / 2, g0 - 0.08, g1 + 0.08, y0 + 0.86, 0.14, 0.12))
			b.with_mat("wood", func():
				var gz := D / 2 - WALL + 0.22
				for fx in [g0, (g0 + g1) / 2 - 0.04, g1 - 0.08]:
					b.box("board", fx, y0 + 1.0, gz, 0.08, H - 1.62, 0.08).trim = true)
			if s >= 1 and balcony_at.call(i):
				_balcony(b, g0 - 0.3, g1 + 0.3, D / 2, y0)
	for p in b.pieces.slice(first):
		if p.mat == "wood":
			p.paint = frame_paint
	if shops:
		b.with_mat("wood", func():
			for i in nx:
				var a: float = col_at.call(xs[i], CW) + CW
				var e: float = col_at.call(xs[i + 1], CW)
				Buildings.trim(b, "+z", D / 2, a, e, G - 0.55, 0.55 + T, 0.14).paint = frame_paint)
	if awnings:
		# Canvas awnings over the shops, one a bay, from column to column (fixed to the columns' faces).
		b.with_mat("wood", func():
			for i in nx:
				var c0: float = col_at.call(xs[i], CW) + CW / 2
				var c1: float = col_at.call(xs[i + 1], CW) + CW / 2
				var a := Buildings.trim(b, "+z", D / 2, c0, c1, G - 0.72, 0.12, 1.3)
				a.paint = canvas if i % 2 == 0 else canvas2)
	# On the roof: a stair house and a few air-conditioning units.
	b.with_mat(walls, func():
		b.box("block", -W / 2 + 1.0, roof, -D / 2 + 1.0, 2.2, 2.6, 0.3)
		b.box("block", -W / 2 + 1.0, roof, -D / 2 + 3.0, 2.2, 2.6, 0.3)
		b.box("block", -W / 2 + 1.0, roof, -D / 2 + 1.3, 0.3, 2.6, 1.7)
		b.box("block", -W / 2 + 2.9, roof, -D / 2 + 1.3, 0.3, 2.6, 1.7))
	b.with_mat("concrete", func(): b.box("board", -W / 2 + 0.9, roof + 2.6, -D / 2 + 0.9, 2.4, 0.2, 2.6))
	b.with_mat("steel", func():
		var units := rng.randi_range(1, 3)
		for k in units:
			var ux := W / 2 - 2.4 - k * 1.6
			if ux > -W / 2 + 3.6:
				b.box("block", ux, roof, -D / 2 + 1.4, 1.2, 0.85, 0.9))
	if render >= 0:
		for p in b.pieces:
			if p.mat == "concrete" and p.pos.y > 0.0 and not p.trim and p.kind == "block":
				p.paint = render
	var floors: Array = [{"y0": 0.0, "h": G, "ground": true}]
	for s in N:
		floors.append({"y0": G + T + s * (H + T), "h": H, "ground": false})
	Interiors.fit_out(b, {"kind": "apartments" if balconies != "none" or not shops else "shops", "W": W, "D": D, "wall": WALL,
		"xs": xs, "zs": zs, "col": 0.6, "floors": floors, "beam": 0.4, "core": Rect2(), "front": "+z"})
	Buildings.fixtures(b, "panel")
	var WALL_NAMES := {"brick": "Red brick", "brick_buff": "Yellow brick", "brick_dark": "Dark brick", "stone": "Limestone", "sandstone": "Sandstone", "concrete": "Rendered", "precast": "Precast",
		"calcium_silicate": "Sand-lime brick", "glazed_tile": "Glazed brick"}
	var label: String = WALL_NAMES[walls] + (" apartments" if balconies != "none" else (" shops and flats" if shops else " building"))
	return {"structure": b.finish(name, label), "size": Vector3(W, roof + 0.9, D), "drop_y": G + T + 1.6,
		"kind": "masonry", "storeys": N + 1, "basement": levels}


## A solid ground-floor wall between two columns, from u0 to u1 along x (along_x) or z, at `plane` (its inner or outer
## face, whichever is lower), with a window in the middle when `windows`.
static func _ground_wall(b: Structure.Builder, walls: String, u0: float, u1: float, plane: float, G: float, WALL: float, along_x: bool, windows: bool, has_windows := true) -> void:
	var w := u1 - u0
	var cols := maxi(2, roundi(w / 0.95))
	var put := func(a: float, y: float, len: float, h: float):
		if along_x:
			b.box("block", a, y, plane, len, h, WALL)
		else:
			b.box("block", plane, y, a, WALL, h, len)
	# The ground floor walls stand between the columns and carry the edge of the floor over them with the columns:
	# load-bearing masonry, or a cast concrete shear wall.
	var role := "shear_wall" if walls in ["concrete", "precast"] else "bearing_wall"
	Members.member(b, role, func(): b.with_mat(walls, func():
		if windows and has_windows and w > 2.4:
			# Sill wall, two piers, a lintel and the wall above; glass between.
			var g0 := u0 + w * 0.3
			var g1 := u1 - w * 0.3
			for r in 5:
				put.call(u0, r * G / 5, g0 - u0, G / 5)
				put.call(g1, r * G / 5, u1 - g1, G / 5)
			put.call(g0, 0, g1 - g0, 1.0)
			put.call(g0, G - 0.6, g1 - g0, 0.6)
		else:
			for r in 5:
				for c in cols:
					put.call(u0 + c * w / cols, r * G / 5, w / cols, G / 5)), "mortar" if role == "bearing_wall" else "cast")
	if windows and has_windows and w > 2.4:
		var g0 := u0 + w * 0.3
		var g1 := u1 - w * 0.3
		# A steel lintel over the window, bearing on the wall either side.
		b.with_mat("steel", func(): Members.member(b, "beam", func():
			if along_x:
				b.box("beam", g0, G - 0.75, plane, g1 - g0, 0.15, WALL)
			else:
				b.box("beam", plane, G - 0.75, g0, WALL, 0.15, g1 - g0)))
		b.with_mat("glass", func():
			if along_x:
				b.box("board", g0, 1.0, plane + 0.2, g1 - g0, G - 1.75, 0.12)
			else:
				b.box("board", plane + 0.2, 1.0, g0, 0.12, G - 1.75, g1 - g0))


## How wide the brick jambs narrowing a window are, in a bay w wide with `window` of it glazed: none rather than a
## sliver too thin to carry the lintel over it.
static func _jamb(w: float, window: float) -> float:
	var j := w * (1.0 - window) / 2
	return j if j >= 0.25 else 0.0


## One window bay of an upper storey between two piers (u0 to u1 along x, or along z on a side): a sill wall, brick
## jambs narrowing the window to `window` of the bay, a steel lintel carrying the wall above, and two panes.
static func _bay(b: Structure.Builder, walls: String, along_x: bool, plane: float, u0: float, u1: float, y0: float, H: float, WALL: float, window: float, outer: bool, top_role := "bearing_wall") -> void:
	var w := u1 - u0
	if w < 0.3:
		return
	var jamb := _jamb(w, window)
	var g0 := u0 + jamb
	var g1 := u1 - jamb
	var put := func(a: float, y: float, len: float, h: float):
		if along_x:
			b.box("block", a, y, plane, len, h, WALL)
		else:
			b.box("block", plane, y, a, WALL, h, len)
	# The sill wall and the jambs fill the bay between the piers (infill: they hold up none of the frame). The steel
	# lintel spans pier to pier and carries the courses over it, and those carry the floor's edge: part of the bearing
	# wall where the piers are masonry, the spandrel beam of the frame where they are concrete columns.
	Members.member(b, "bearing_wall" if top_role == "bearing_wall" else "beam", func(): b.with_mat(walls, func():
		for c in 3:
			put.call(u0 + c * w / 3, y0 + H - 0.4, w / 3, 0.4), true), "mortar" if top_role == "bearing_wall" else "")
	Members.member(b, "infill", func(): b.with_mat(walls, func():
		for c in 3:
			put.call(u0 + c * w / 3, y0, w / 3, 1.0)
		if jamb > 0.0:
			for r in 2:
				put.call(u0, y0 + 1.0 + r * (H - 1.55) / 2, jamb, (H - 1.55) / 2)
				put.call(g1, y0 + 1.0 + r * (H - 1.55) / 2, jamb, (H - 1.55) / 2)), "mortar")
	b.with_mat("steel", func(): Members.member(b, "lintel", func():
		if along_x:
			b.box("beam", u0, y0 + H - 0.55, plane, w, 0.15, WALL)
		else:
			b.box("beam", plane, y0 + H - 0.55, u0, WALL, 0.15, w)))
	# The glass sits nearer the outside on the front and right, nearer the inside at the back and left (as the
	# hotel's does), so the frames in front of it stay within the wall.
	var inset := 0.1 if outer else 0.28
	b.with_mat("glass", func():
		for c in 2:
			var a := g0 + c * (g1 - g0) / 2
			if along_x:
				b.box("board", a, y0 + 1.0, plane + inset, (g1 - g0) / 2, H - 1.55, 0.12)
			else:
				b.box("board", plane + (WALL - inset - 0.12 if outer else inset), y0 + 1.0, a, 0.12, H - 1.55, (g1 - g0) / 2))


## A balcony on the front at floor level y0 (from x0 to x1): a concrete slab standing out 1.2 m from the floor's edge,
## with a steel railing: posts standing on the slab, set in from its edges, and rails resting on the posts.
static func _balcony(b: Structure.Builder, x0: float, x1: float, face: float, y0: float) -> void:
	const OUT := 1.2
	const T := 0.4
	const P := 0.06
	b.with_mat("concrete", func(): b.box("board", x0, y0 - T, face, x1 - x0, T, OUT))
	var front := face + OUT - 0.14
	var left := x0 + 0.06
	var right := x1 - 0.06 - P
	b.with_mat("steel", func():
		var posts: Array = [left, right]
		var k := 1
		while (right - left) / k > 1.3:
			k += 1
		for m in range(1, k):
			posts.append(left + m * (right - left) / k)
		for px in posts:
			b.box("post", px, y0, front, P, 1.0, P).paint = 0x2a2a2a
		for z in [face + 0.35, face + 0.75]:
			for px in [left, right]:
				b.box("post", px, y0, z, P, 1.0, P).paint = 0x2a2a2a
		var r := b.box("board", x0 + 0.03, y0 + 1.0, front - 0.01, x1 - x0 - 0.06, 0.06, 0.08)
		r.trim = true
		r.paint = 0x2a2a2a
		for px in [left, right]:
			var sr := b.box("board", px, y0 + 1.0, face + 0.3, P, 0.06, front - 0.01 - face - 0.3)
			sr.trim = true
			sr.paint = 0x2a2a2a)


# ------------------------------------------------------------------ steel frame behind glass

## An office on a steel frame, five to eleven storeys: steel columns on a grid, steel beams under every floor between
## them, concrete floors on the beams, glass between the columns on every face with steel mullions, a band over each
## floor's edge, and on some, fins up the front. The front faces +z.
static func office(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base)
	var bay := snappedf(rng.randf_range(4.4, 6.0), 0.1)
	var nx := rng.randi_range(2, 3)
	var nz := 2
	while nx > 2 and nx * bay > lot.x:
		nx -= 1
	if nx * bay > lot.x or nz * bay > lot.y:
		bay = snappedf(minf(lot.x / nx, lot.y / nz), 0.1)
	var W := nx * bay
	var D := nz * bay
	var N := rng.randi_range(4, 10)
	var G := snappedf(rng.randf_range(4.2, 5.0), 0.1)
	var H := snappedf(rng.randf_range(3.4, 3.8), 0.1)
	const T := 0.3
	const CW := 0.5
	const BD := 0.45          # beam depth
	var spandrel: int = _pick(rng, SPANDREL)
	# Bands, fins and canopy in painted steel or bare aluminium; the roof upstand cast or precast.
	var clad: String = _pick(rng, ["steel", "aluminium"])
	var upstand: String = _pick(rng, ["concrete", "precast"])
	# The registry's further materials, from their own generator: stainless bands and fins on some, and the columns of
	# a taller office in higher-strength S355 steel.
	var orng := Members.own_rng(rng, "office materials")
	if clad == "aluminium" and orng.randf() < 0.35:
		clad = "stainless"
	var fins := rng.randf() < 0.5
	var panes := rng.randi_range(2, 3)
	# How it keeps square, drawn from its own generator so the seed's other choices stay as they were: a moment frame
	# (girders welded to the columns), or simple bolted connections with X or chevron braces in an end bay of each face.
	var sys_roll := Members.own_rng(rng, "office system").randf()
	var system := "steel_moment" if sys_roll < 0.4 else ("steel_braced_x" if sys_roll < 0.72 else "steel_braced_chevron")
	var braced := system != "steel_moment"
	Members.design(b, system, Members.pick_redundancy(rng, "office"), "pads")
	var xs: Array = []
	for i in nx + 1:
		xs.append(-W / 2 + i * bay)
	var zs: Array = []
	for j in nz + 1:
		zs.append(-D / 2 + j * bay)
	var n := Buildings.chunks(detail)
	var col_at := func(c: float, size: float) -> float: return minf(W / 2 - size, maxf(-W / 2, c - size / 2))
	var col_at_z := func(c: float, size: float) -> float: return minf(D / 2 - size, maxf(-D / 2, c - size / 2))
	var cxs: Array = xs.map(func(x): return col_at.call(x, CW) + CW / 2)
	var czs: Array = zs.map(func(z): return col_at_z.call(z, CW) + CW / 2)
	var levels := basement_levels(N + 1, rng)
	if levels > 0:
		basement(b, W, D, levels, cxs, czs, CW, T, n, 0.9, N + 1)
	var storey := func(s: int) -> float: return 0.0 if s == 0 else G + T + (s - 1) * (H + T)
	var height := func(s: int) -> float: return G if s == 0 else H
	for s in N + 1:
		var y0: float = storey.call(s)
		var h: float = height.call(s)
		var top := y0 + h
		b.with_mat("steel", func():
			b.with_mat("steel_s355" if N >= 7 else "steel", func():
				for x in xs:
					for z in zs:
						Buildings.column(b, col_at.call(x, CW), y0, col_at_z.call(z, CW), CW, h, CW, 3 if s == 0 else 1))
			# The frame under the floor above. Girders along x on every grid line, welded to the columns (with no
			# core or bracing, the welded frame is what keeps it square); beams along z on the column lines, bolted
			# to the columns; and a lighter beam across the middle of each bay framing into the girders either side
			# (a bolted shear tab on each girder's web), so the deck spans half a bay between them.
			for j in zs.size():
				for i in nx:
					Members.girder(b, true, cxs[i] + CW / 2, cxs[i + 1] - CW / 2, czs[j], top, BD, 0.3, "bolted" if braced else "welded")
			for i in xs.size():
				for j in nz:
					Members.beam(b, false, czs[j] + CW / 2, czs[j + 1] - CW / 2, cxs[i], top, BD, 0.3)
			for i in nx:
				for j in nz:
					Members.beam(b, false, czs[j] + 0.15, czs[j + 1] - 0.15, (cxs[i] + cxs[i + 1]) / 2, top, BD - 0.1, 0.22), true)
		# Glass between the columns on every face, standing on the floor and stopping under the beams, with mullions.
		var gh := h - BD - 0.03
		for j in [0, nz]:
			for i in nx:
				_curtain(b, true, czs[j] - 0.05, cxs[i] + CW / 2, cxs[i + 1] - CW / 2, y0, gh, panes)
		for i in [0, nx]:
			for j in nz:
				_curtain(b, false, cxs[i] - 0.05, czs[j] + CW / 2, czs[j + 1] - CW / 2, y0, gh, panes)
		_slab_grid(b, W, D, top, T, cxs, czs, CW, n)
		if braced:
			# Heavier braces low in a tall office, where they hold the most storeys above them.
			_office_braces(b, system, cxs, czs, CW, y0, top - BD, N - s >= 6)
	var roof: float = storey.call(N + 1)
	# A low concrete upstand round the roof, and the plant on it.
	b.with_mat(upstand, func():
		for i in nx * 2:
			b.box("block", -W / 2 + i * W / (nx * 2), roof, D / 2 - 0.3, W / (nx * 2), 0.7, 0.3)
			b.box("block", -W / 2 + i * W / (nx * 2), roof, -D / 2, W / (nx * 2), 0.7, 0.3)
		for j in nz * 2:
			var z0 := -D / 2 + 0.3 + j * (D - 0.6) / (nz * 2)
			b.box("block", -W / 2, roof, z0, 0.3, 0.7, (D - 0.6) / (nz * 2))
			b.box("block", W / 2 - 0.3, roof, z0, 0.3, 0.7, (D - 0.6) / (nz * 2))
		b.box("block", -1.4, roof, -1.4, 2.8, 2.4, 2.8))
	b.with_mat("steel", func():
		for k in rng.randi_range(2, 4):
			b.box("block", -W / 2 + 1.2 + k * 1.7, roof, D / 2 - 2.4, 1.3, 0.9, 1.0))
	# Footings under every column, tied by grade beams (or the basement under it all).
	for x in (xs if levels == 0 else []):
		for z in zs:
			Buildings.footing(b, col_at.call(x, CW) - 0.4, col_at_z.call(z, CW) - 0.4, CW + 0.8, CW + 0.8)
	if levels == 0:
		Members.grade_beams(b, cxs, czs, CW + 0.8)
	# The bands over each floor's edge and beam, all round; fins up the front on the column lines.
	var first := b.pieces.size()
	b.with_mat(clad, func():
		for s in range(1, N + 2):
			var yb: float = storey.call(s) - T - BD
			Buildings.trim(b, "+z", D / 2, -W / 2, W / 2, yb, BD + T, 0.06)
			Buildings.trim(b, "-z", -D / 2, -W / 2, W / 2, yb, BD + T, 0.06)
			Buildings.trim(b, "-x", -W / 2, -D / 2 - 0.06, D / 2 + 0.06, yb, BD + T, 0.06)
			Buildings.trim(b, "+x", W / 2, -D / 2 - 0.06, D / 2 + 0.06, yb, BD + T, 0.06)
		if fins:
			for s in range(1, N + 1):
				var y0: float = storey.call(s)
				var h: float = height.call(s)
				for i in xs.size():
					Buildings.trim(b, "+z", D / 2, cxs[i] - 0.06, cxs[i] + 0.06, y0, h - BD, 0.45))
	if clad == "steel":
		for p in b.pieces.slice(first):
			p.paint = spandrel
	# A canopy over the entrance, fixed to the two middle columns' faces.
	var mid := nx / 2
	b.with_mat(clad, func():
		var c := Buildings.trim(b, "+z", D / 2, cxs[mid] - CW / 2 - (bay - CW) / 2, cxs[mid] + CW / 2, 3.3, 0.18, 2.2)
		if clad == "steel":
			c.paint = spandrel)
	var office_floors: Array = []
	for s in N + 1:
		office_floors.append({"y0": storey.call(s), "h": height.call(s), "ground": s == 0})
	Interiors.fit_out(b, {"kind": "office", "W": W, "D": D, "wall": CW, "xs": cxs, "zs": czs, "col": CW, "floors": office_floors,
		"beam": BD, "core": Rect2(), "front": "+z"})
	Buildings.fixtures(b, "panel")
	return {"structure": b.finish(name, ("Aluminium-clad" if clad == "aluminium" else "Steel and glass") + " offices"), "size": Vector3(W, roof + 0.7, D), "drop_y": G + T + 1.2,
		"kind": "office", "storeys": N + 1, "basement": levels}


## An office's bracing for one storey: in one bay of each face, set just inside the glass between two columns, from the
## floor (y0) up under the beam or girder over that bay (y1). X braces cross the whole bay; chevrons rise from its
## bottom corners to meet under the middle of the girder. The +x and -z faces brace their first bay, the -x and +z
## faces their last, so the four sit round the building like a pinwheel and resist a push from any side.
## heavy: the heavier sections (Members.BRACE_SECTIONS), for the storeys low in a tall office.
static func _office_braces(b: Structure.Builder, system: String, cxs: Array, czs: Array, CW: float, y0: float, y1: float, heavy := false) -> void:
	const IN := 0.12      # from the column line to the first diagonal's centre, inside the glass and its mullions
	const SEC := 0.09
	var nx := cxs.size() - 1
	var nz := czs.size() - 1
	# [along x, plane, which way is inside, bay start, bay end]
	var bays := [
		[true, czs[0], 1.0, cxs[0], cxs[1]],
		[true, czs[nz], -1.0, cxs[nx - 1], cxs[nx]],
		[false, cxs[0], 1.0, czs[nz - 1], czs[nz]],
		[false, cxs[nx], -1.0, czs[0], czs[1]],
	]
	for bay in bays:
		var along: bool = bay[0]
		var side: float = bay[2]
		var plane: float = bay[1] + side * IN
		var u0: float = bay[3] + CW / 2 + 0.04
		var u1: float = bay[4] - CW / 2 - 0.04
		if system == "steel_braced_x":
			Members.x_brace(b, along, plane, u0, u1, y0, y1, SEC, side, "RHS 250x150x12.5" if heavy else "RHS 200x100x10")
		else:
			Members.chevron(b, along, plane, u0, u1, y0, y1, SEC, "SHS 200x200x12.5" if heavy else "SHS 150x150x10")


## A floor slab cut so that a cell lies exactly over each column: the column above stands squarely on it and it stands
## squarely on the column below, so the columns' load goes straight down (as through a real column running up past
## the floors), and only the floor's own weight bends the cells between.
static func _slab_grid(b: Structure.Builder, W: float, D: float, y: float, T: float, cxs: Array, czs: Array, CW: float, n: int) -> void:
	var cuts := func(lines: Array, half: float) -> Array:
		var out: Array = [-half, half]
		for k in lines.size():
			out.append(lines[k] - CW / 2)
			out.append(lines[k] + CW / 2)
			if k < lines.size() - 1:
				for m in range(1, n):
					var a: float = lines[k] + CW / 2
					var e: float = lines[k + 1] - CW / 2
					out.append(a + m * (e - a) / n)
		out = out.map(func(v): return clampf(v, -half, half))
		out.sort()
		var clean: Array = []
		for v in out:
			if clean.is_empty() or v - clean[-1] > 0.02:
				clean.append(v)
		return clean
	var ux: Array = cuts.call(cxs, W / 2)
	var uz: Array = cuts.call(czs, D / 2)
	Members.deck_cut(b, ux, uz, y, T)


## Glass between two columns (u0 to u1 along x, or along z), standing on the floor at y0, `h` tall (3 cm under the
## beam above), in `panes` panes with a steel mullion between each.
static func _curtain(b: Structure.Builder, along_x: bool, plane: float, u0: float, u1: float, y0: float, h: float, panes: int) -> void:
	const M := 0.06
	var w := (u1 - u0 - M * (panes - 1)) / panes
	for k in panes:
		var a := u0 + k * (w + M)
		b.with_mat("glass", func():
			if along_x:
				b.box("board", a, y0, plane, w, h, 0.1)
			else:
				b.box("board", plane, y0, a, 0.1, h, w))
		if k < panes - 1:
			b.with_mat("steel", func():
				var m: Structure.Piece
				# Up to the beam over the glass, and fixed to it (it hangs from the floor above, as a real one does).
				if along_x:
					m = b.box("board", a + w, y0, plane - 0.02, M, h + 0.03, 0.14)
				else:
					m = b.box("board", plane - 0.02, y0, a + w, 0.14, h + 0.03, M)
				m.trim = true
				m.hangs = true
				m.paint = 0x3a3f44)
