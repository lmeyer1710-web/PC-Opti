class_name Dressing
extends Node3D
## The small things that make a building read as built rather than stacked: window frames, mullions and transoms,
## stone sills and lintels, curtain-wall caps, shop fascias with their names, parapet coping, downpipes, air
## conditioners under windows, and what stands on a flat roof (condensers, vent stacks, hatches, aerials, a tank or
## a dish). Laid over every building on the map from its own pieces, so it fits any building the generator makes
## (the classic block, the seeds' further kinds and the towers), and skipped wherever a builder already put trim.
##
## None of it is a physics body and none of it is in the structural check: each part is fixed to the piece of the
## building it sits on (its host: the wall under a sill, the slab under a condenser, the parapet under its coping).
## While the host stands, the part is one instance in a multimesh, one per material, so the whole lot costs a
## handful of draws. When the host is knocked loose the part rides along on it, turning and falling with it, and
## when the host is broken up (crushed into chunks and dust) the part goes with it, shrinking away under the dust.
##
## The street's own small things are here too, as they change with the map: kerbs along the edge of every paved lot
## with a channel of setts in the road beside them, and tufts of grass on the verges and weeds where the paving
## meets the kerb and the walls (none of these has a host: they never move).

const SEED := 7719

## Paint on timber and metal window frames: white, cream, black, dark green, oxblood, grey, bronze.
const FRAME_PAINT := [0xe9e6dd, 0xdcd5c4, 0x1d1f20, 0x23382f, 0x5a2420, 0x6b6e70, 0x4a3b2c]
## Anodised curtain-wall caps: silver, champagne, dark bronze, black.
const CAP_PAINT := [0xa9adb0, 0xb8ab90, 0x3e352c, 0x202224]
## Shop names: made up for the game, and none of them a real business.
const SHOP_NAMES := ["Marrow & Finch", "Corner Larder", "Hollis Hardware", "Pemberton Books", "Juniper Cafe",
	"Fenwick Tailors", "Ashgrove Bakery", "Quayside Fish", "Tallow Lane Deli", "Orrin's Barbers", "Bramble Florist",
	"Cobb & Daughter", "North Yard Tools", "Linden Pharmacy", "Gristmill Coffee", "Wexley Shoes", "Saltbox Diner",
	"Harrow Cycles", "Copperleaf Tea", "Elm Row Laundry", "Kettle & Pan", "Moss Street Optician", "Dunmore Records",
	"Paper Lantern", "Thistle Grocers", "Vale Ironmongers"]
## Fascia paint behind a shop's name.
const FASCIA_PAINT := [0x23382f, 0x1d2a3f, 0x5a2420, 0x1d1f20, 0x6b4f2a, 0x2f4f4f, 0x7a6a50]

## How far (m) a pane's outward test looks for its own building in front of it.
const RAY_FAR := 40.0
const CELL := 2.0

## The most parts riding on falling hosts a frame moves; the rest wait their turn (a big collapse frees thousands).
const RIDE_BUDGET := 700
## A riding host whose body has not moved for this many updates is parked and looked at only now and then.
const PARK_AFTER := 20
const PARK_CHECK := 64

static var HIDDEN := Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0))

var pw: PieceWorld
var world: World
var rng := RandomNumberGenerator.new()
var cube := BoxMesh.new()
var models := {}            # name -> {mat name -> Mesh}
var mats := {}              # this file's own plain materials

## Parts being laid: batch key -> Array of [host, world transform, colour, custom].
var _pending := {}
## Laid parts, one entry per instance: its batch (index into batches), slot in it, host piece, transform on the host.
var batches: Array = []     # [key, MultiMesh, MultiMeshInstance3D]
var el_batch := PackedInt32Array()
var el_slot := PackedInt32Array()
var el_host := PackedInt32Array()
var el_local: Array[Transform3D] = []
var host_els := {}          # host -> PackedInt32Array of parts
var labels: Array = []      # [Label3D, host, transform on the host]
var host_labels := {}       # host -> Array of indices into labels
## Hosts whose parts are riding: host -> [last origin, updates unchanged].
var riding := {}
var parked := {}
var _ride_keys: Array = []
var _ride_at := 0
var _park_at := 0
var ground_nodes: Array = []
var verge_nodes: Array = []
## Why panes were passed over, by reason (for the checks and for tuning).
var why := {}
var stats := {"parts": 0, "panes": 0, "roofs": 0, "labels": 0, "kerbs": 0, "tufts": 0, "build_ms": 0.0, "rides": 0}

# The building being dressed.
var _grid := {}             # Vector3i -> PackedInt32Array of solid pieces (global indices)
var _trim_grid := {}        # the same for its trim
var _lo := Vector3.ZERO
var _hi := Vector3.ZERO
var _frame_paint := 0
var _cap_paint := 0
var _brick := false


func _init() -> void:
	name = "Dressing"
	_make_materials()
	_make_models()


# ------------------------------------------------------------------ materials and models
func _make_materials() -> void:
	var paint := func(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metal
		m.vertex_color_use_as_albedo = true
		return m
	# Galvanised and painted plant on the roofs: pale grey, a little metallic.
	mats.unit = paint.call(Color8(0xb4, 0xb6, 0xb3), 0.5, 0.35)
	mats.dark = paint.call(Color8(0x2a, 0x2c, 0x2d), 0.6, 0.4)
	mats.galv = paint.call(Color8(0x9a, 0x9e, 0x9f), 0.4, 0.7)
	mats.pipe = paint.call(Color8(0x3a, 0x3d, 0x3c), 0.55, 0.3)
	var grass := StandardMaterial3D.new()
	grass.vertex_color_use_as_albedo = true
	grass.albedo_color = Color.WHITE
	grass.roughness = 0.85
	grass.cull_mode = BaseMaterial3D.CULL_DISABLED
	grass.backlight_enabled = true
	grass.backlight = Color(0.35, 0.45, 0.15)
	mats.grass = grass


func _make_models() -> void:
	# A rooftop condensing unit: a cabinet with louvred sides and a fan in a ring on top.
	var k := StreetProps.Kit.new()
	k.box("unit", Vector3(0, 0.45, 0), Vector3(1.2, 0.8, 0.9))
	for s in [-1.0, 1.0]:
		for y in 4:
			k.box("dark", Vector3(0, 0.2 + y * 0.16, s * 0.455), Vector3(1.05, 0.05, 0.02))
	k.tube("dark", Vector3(0, 0.85, 0), Vector3(0, 0.95, 0), 0.36, 0.36, 16)
	k.box("dark", Vector3(0, 0.05, 0), Vector3(1.25, 0.1, 0.95))
	models.condenser = k.commit()
	# Vent stacks: three pipes of different heights with caps.
	k = StreetProps.Kit.new()
	for v in [[Vector2(0, 0), 1.1, 0.09], [Vector2(0.35, 0.1), 0.8, 0.07], [Vector2(-0.2, 0.3), 1.4, 0.12]]:
		var p := Vector3(v[0].x, 0, v[0].y)
		k.tube("galv", p, p + Vector3(0, v[1], 0), v[2], v[2], 10)
		k.tube("galv", p + Vector3(0, v[1], 0), p + Vector3(0, v[1] + 0.08, 0), v[2] * 1.7, v[2] * 0.4, 10)
	models.vents = k.commit()
	# A roof hatch: a low curb with a hinged lid.
	k = StreetProps.Kit.new()
	k.box("unit", Vector3(0, 0.2, 0), Vector3(1.0, 0.4, 1.0))
	k.box("dark", Vector3(0, 0.43, 0), Vector3(1.08, 0.06, 1.08))
	models.hatch = k.commit()
	# An aerial mast: a tall thin pole with crossbars, on a small plate.
	k = StreetProps.Kit.new()
	k.box("dark", Vector3(0, 0.03, 0), Vector3(0.5, 0.06, 0.5))
	k.tube("galv", Vector3(0, 0, 0), Vector3(0, 5.5, 0), 0.045, 0.03, 8)
	for y in [3.2, 4.0, 4.7, 5.3]:
		k.box("galv", Vector3(0, y, 0), Vector3(1.4 - y * 0.15, 0.03, 0.03))
	models.mast = k.commit()
	# A steel water tank on four legs with cross bracing.
	k = StreetProps.Kit.new()
	for lx in [-0.8, 0.8]:
		for lz in [-0.8, 0.8]:
			k.box("dark", Vector3(lx, 0.75, lz), Vector3(0.1, 1.5, 0.1))
	k.box("dark", Vector3(0, 1.0, -0.8), Vector3(1.7, 0.06, 0.06))
	k.box("dark", Vector3(0, 1.0, 0.8), Vector3(1.7, 0.06, 0.06))
	k.box("dark", Vector3(-0.8, 1.0, 0), Vector3(0.06, 0.06, 1.7))
	k.box("dark", Vector3(0.8, 1.0, 0), Vector3(0.06, 0.06, 1.7))
	k.tube("unit", Vector3(0, 1.5, 0), Vector3(0, 3.6, 0), 1.0, 1.0, 18)
	k.tube("unit", Vector3(0, 3.6, 0), Vector3(0, 3.95, 0), 1.0, 0.15, 18)
	models.tank = k.commit()
	# A satellite dish on a short post: a shallow bowl tipped up towards the sky.
	k = StreetProps.Kit.new()
	k.tube("dark", Vector3(0, 0, 0), Vector3(0, 0.9, 0), 0.04, 0.04, 8)
	var tilt := Basis(Vector3.RIGHT, -0.7)
	k.tube("unit", Vector3(0, 0.9, 0) + tilt * Vector3(0, 0.02, 0), Vector3(0, 0.9, 0) + tilt * Vector3(0, 0.18, 0), 0.06, 0.42, 16)
	models.dish = k.commit()
	# An air conditioner hung under a window: a cabinet with a grille on its face.
	k = StreetProps.Kit.new()
	k.box("unit", Vector3(0, 0, 0), Vector3(0.75, 0.5, 0.28))
	k.tube("dark", Vector3(0, 0, 0.14), Vector3(0, 0, 0.155), 0.19, 0.19, 14)
	for x in [-0.3, 0.3]:
		k.box("dark", Vector3(x, -0.3, -0.05), Vector3(0.04, 0.1, 0.3))
	models.ac = k.commit()
	# A length of round pipe one metre long and one across (scaled per part): downpipes.
	k = StreetProps.Kit.new()
	k.tube("pipe", Vector3(0, -0.5, 0), Vector3(0, 0.5, 0), 0.5, 0.5, 10)
	models.pipe = k.commit()
	# A tuft of grass: a dozen tapering blades leaning out from one root, darker at the root.
	k = StreetProps.Kit.new()
	var r := RandomNumberGenerator.new()
	r.seed = 911
	for n in 12:
		var a := r.randf() * TAU
		var lean := 0.15 + r.randf() * 0.35
		var h := 0.18 + r.randf() * 0.22
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-dir.z, 0, dir.x) * (0.012 + r.randf() * 0.01)
		var root := dir * r.randf() * 0.05
		var tip := root + dir * lean * h + Vector3(0, h, 0)
		var nrm := (dir * -0.3 + Vector3.UP).normalized()
		var base_c := Color(0.55, 0.6, 0.45)
		var tip_c := Color(1.0, 1.0, 0.85) if r.randf() < 0.8 else Color(1.25, 1.1, 0.8)
		MeshUtil.tri(k.st("grass"), [root - side, root + side, tip], [nrm, nrm, nrm], [], [base_c, base_c, tip_c])
	models.tuft = k.commit()


# ------------------------------------------------------------------ laying it out
func clear() -> void:
	for b in batches:
		(b[2] as Node).queue_free()
	for l in labels:
		(l[0] as Node).queue_free()
	for n in ground_nodes:
		(n as Node).queue_free()
	batches.clear()
	labels.clear()
	ground_nodes.clear()
	_pending.clear()
	el_batch = PackedInt32Array()
	el_slot = PackedInt32Array()
	el_host = PackedInt32Array()
	el_local.clear()
	host_els.clear()
	host_labels.clear()
	riding.clear()
	parked.clear()
	_ride_keys.clear()
	for k in stats.keys():
		if k != "tufts":
			stats[k] = 0
	why.clear()


## Dresses every building of the map now standing in `pieces`, and lays the map's kerbs and weeds.
func place(map: Dictionary, pieces: PieceWorld, map_seed: int) -> void:
	clear()
	var t0 := Time.get_ticks_usec()
	pw = pieces
	world = pieces.world
	rng.seed = SEED + map_seed * 101
	for k in pw.structures.size():
		var s: Structure = pw.structures[k]
		if s.name == "pole" or s.pieces.size() < 40:
			continue
		_dress(k)
	_street(map)
	_commit()
	if not pw.piece_freed.is_connected(_on_freed):
		pw.piece_freed.connect(_on_freed)
		pw.piece_destroyed.connect(_on_destroyed)
	stats.parts = el_host.size()
	stats.labels = labels.size()
	stats.build_ms = (Time.get_ticks_usec() - t0) / 1000.0


func _add(key: String, host: int, xf: Transform3D, col := Color.WHITE, wear := 0.0) -> void:
	if not _pending.has(key):
		_pending[key] = []
	_pending[key].append([host, xf, col, Color(xf.origin.x, xf.origin.y, xf.origin.z, wear)])


## A box part of a building material (drawn with the building's own material, so it weathers and shades as the walls
## do): centre c, size sz, turned by bs.
func _box(mat: String, host: int, c: Vector3, sz: Vector3, col := Color.WHITE, bs := Basis.IDENTITY) -> void:
	var wear := PieceWorld.wear_of(pw.pieces[host].id) if host >= 0 else 0.0
	_add("box/" + mat, host, Transform3D(bs.scaled_local(sz), c), col, wear)


## One of the models above, standing at `at`, turned by bs (and scaled with it, for the pipe).
func _model(name: String, host: int, at: Vector3, bs := Basis.IDENTITY, col := Color.WHITE) -> void:
	for m in (models[name] as Dictionary).keys():
		_add("model/%s/%s" % [name, m], host, Transform3D(bs, at), col)


func _commit() -> void:
	for key in _pending.keys():
		var list: Array = _pending[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var mi := MultiMeshInstance3D.new()
		var parts: PackedStringArray = (key as String).split("/")
		var ground := (parts[0] as String).begins_with("g")
		if parts[0].ends_with("box"):
			mm.use_custom_data = true
			mm.mesh = cube
			mi.material_override = world.mats.get(parts[1], world.mats.concrete)
		else:
			mm.mesh = models[parts[1]][parts[2]]
			mi.material_override = mats[parts[2]]
		mm.instance_count = list.size()
		var bi := batches.size()
		for slot in list.size():
			var e: Array = list[slot]
			mm.set_instance_transform(slot, e[1])
			mm.set_instance_color(slot, e[2])
			if mm.use_custom_data:
				mm.set_instance_custom_data(slot, e[3])
			var host: int = e[0]
			if host >= 0:
				var id := el_host.size()
				el_batch.append(bi)
				el_slot.append(slot)
				el_host.append(host)
				el_local.append(Transform3D(Basis(), -pw.pieces[host].pos) * (e[1] as Transform3D))
				if not host_els.has(host):
					host_els[host] = PackedInt32Array()
				host_els[host].append(id)
		mi.multimesh = mm
		# Parts on a building are on the standing layer, as the building's own pieces are: the particles' landing map
		# leaves it out (pieces.gd), so chips breaking inside never land on a roof's plant in mid-air. The street's
		# kerbs and weeds are ground, and on the ordinary layer.
		mi.layers = 1 if ground else PieceWorld.STANDING_LAYER
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if parts[parts.size() - 1] == "grass" else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)
		batches.append([key, mm, mi])
	_pending.clear()


# ------------------------------------------------------------------ one building
func _dress(k: int) -> void:
	var r: Array = pw.ranges[k]
	var first: int = r[0]
	var count: int = r[1]
	_grid.clear()
	_trim_grid.clear()
	_lo = Vector3(INF, INF, INF)
	_hi = -_lo
	var glass: Array = []
	var walls := {}
	for i in range(first, first + count):
		var p: Structure.Piece = pw.pieces[i]
		if pw.interior[i] or p.hangs or p.part == "furniture":
			continue
		if p.trim:
			_insert(_trim_grid, i, p)
			continue
		_insert(_grid, i, p)
		_lo = _lo.min(p.pos - p.size / 2)
		_hi = _hi.max(p.pos + p.size / 2)
		if p.mat == "glass":
			glass.append(i)
		elif p.role != "" or p.kind == "block":
			walls[p.mat] = walls.get(p.mat, 0) + 1
	if glass.is_empty() and walls.is_empty():
		return
	var main_wall := ""
	var most := 0
	for m in walls.keys():
		if walls[m] > most:
			most = walls[m]
			main_wall = m
	_brick = Structure.family(main_wall) == "brick"
	_frame_paint = FRAME_PAINT[rng.randi() % FRAME_PAINT.size()]
	_cap_paint = CAP_PAINT[rng.randi() % CAP_PAINT.size()]
	var shop := {"name": SHOP_NAMES[rng.randi() % SHOP_NAMES.size()], "fascia": FASCIA_PAINT[rng.randi() % FASCIA_PAINT.size()], "named": {}}
	var pipes := 0
	for i in glass:
		if _pane(i, shop):
			stats.panes += 1
	_roof(first, count)
	if not _brick and main_wall != "stone" and main_wall != "sandstone":
		return
	# Downpipes on two corners of a straight-sided masonry building, from the roof to the ground.
	for corner in [Vector2(_lo.x, _hi.z), Vector2(_hi.x, _hi.z)]:
		if pipes >= 2:
			break
		if _downpipe(corner):
			pipes += 1


func _insert(grid: Dictionary, i: int, p: Structure.Piece) -> void:
	var a := ((p.pos - p.size / 2) / CELL).floor()
	var b := ((p.pos + p.size / 2) / CELL).floor()
	for x in range(int(a.x), int(b.x) + 1):
		for y in range(int(a.y), int(b.y) + 1):
			for z in range(int(a.z), int(b.z) + 1):
				var c := Vector3i(x, y, z)
				if not grid.has(c):
					grid[c] = PackedInt32Array()
				grid[c].append(i)


## The solid piece of the building at point q (other than `skip`), or -1.
func _solid_at(grid: Dictionary, q: Vector3, skip := -1) -> int:
	var c := Vector3i((q / CELL).floor())
	if not grid.has(c):
		return -1
	for j in grid[c]:
		if j == skip:
			continue
		var p: Structure.Piece = pw.pieces[j]
		var d := (q - p.pos).abs()
		if d.x <= p.size.x / 2 and d.y <= p.size.y / 2 and d.z <= p.size.z / 2:
			return j
	return -1


## True when any of the building's trim lies in the box centre c, half size h.
func _trim_near(c: Vector3, h: Vector3) -> bool:
	var a := ((c - h) / CELL).floor()
	var b := ((c + h) / CELL).floor()
	for x in range(int(a.x), int(b.x) + 1):
		for y in range(int(a.y), int(b.y) + 1):
			for z in range(int(a.z), int(b.z) + 1):
				var cell := Vector3i(x, y, z)
				if not _trim_grid.has(cell):
					continue
				for j in _trim_grid[cell]:
					var p: Structure.Piece = pw.pieces[j]
					var d := (c - p.pos).abs()
					if d.x <= h.x + p.size.x / 2 and d.y <= h.y + p.size.y / 2 and d.z <= h.z + p.size.z / 2:
						return true
	return false


## How many of the building's own pieces (up to two) a ray from c along n meets between 0.25 m and RAY_FAR: the
## cells along it gathered first, then each piece in them tested exactly, so a thin pane far across is not missed.
func _hits(c: Vector3, n: Vector3, skip: int) -> int:
	var seen := {}
	var hits := 0
	var d := 0.25
	while d <= RAY_FAR:
		var cell := Vector3i(((c + n * d) / CELL).floor())
		d += CELL * 0.5
		if not _grid.has(cell):
			continue
		for j in _grid[cell]:
			if j == skip or seen.has(j):
				continue
			seen[j] = true
			var p: Structure.Piece = pw.pieces[j]
			if _ray_box(c, n, p.pos - p.size / 2, p.pos + p.size / 2):
				hits += 1
				if hits > 1:
					return hits
	return hits


## True when the ray c + n t (n along one axis), 0.25 < t < RAY_FAR, passes through the box lo..hi.
func _ray_box(c: Vector3, n: Vector3, lo: Vector3, hi: Vector3) -> bool:
	var t0 := 0.25
	var t1 := RAY_FAR
	for a in 3:
		if absf(n[a]) < 1e-6:
			if c[a] < lo[a] or c[a] > hi[a]:
				return false
		else:
			var ta := (lo[a] - c[a]) / n[a]
			var tb := (hi[a] - c[a]) / n[a]
			t0 = maxf(t0, minf(ta, tb))
			t1 = minf(t1, maxf(ta, tb))
			if t0 > t1:
				return false
	return true


# ------------------------------------------------------------------ windows
## Frames, sills and lintels round one pane of glass, if it is in an outside wall and no builder dressed it already.
## Returns true when it dressed it.
func _pane(i: int, shop: Dictionary) -> bool:
	var p: Structure.Piece = pw.pieces[i]
	var s := p.size
	var axis := 2 if s.z < s.x else 0
	var thin := s[axis]
	if thin > 0.35 or s.y < 0.6 or s.y < thin * 3.0 or minf(s.x, s.z) == s.y:
		why.shape = why.get("shape", 0) + 1
		return false
	var nrm := Vector3.ZERO
	nrm[axis] = 1.0
	var out_pos := _hits(p.pos, nrm, i)
	var out_neg := _hits(p.pos, -nrm, i)
	if out_pos == 0 and out_neg > 0:
		pass
	elif out_neg == 0 and out_pos > 0:
		nrm = -nrm
	else:
		why["inside %d %d" % [mini(out_pos, 1), mini(out_neg, 1)]] = why.get("inside %d %d" % [mini(out_pos, 1), mini(out_neg, 1)], 0) + 1
		return false
	var u := Vector3(nrm.z, 0, nrm.x).abs()     # along the face
	var w: float = s.dot(u)
	var h: float = s.y
	var bottom := p.pos.y - h / 2
	var top := p.pos.y + h / 2
	# Already dressed by its builder: a sill, a frame or a fascia in or just round the opening.
	if _trim_near(p.pos + nrm * 0.15, (u * w + Vector3(0, h, 0)) / 2 + Vector3(0.15, 0.2, 0.15) + nrm.abs() * 0.15):
		why.trim = why.get("trim", 0) + 1
		return false
	var glass_face := p.pos + nrm * (thin / 2)
	# What the pane is set in: the pieces beside, above and below it on the face (not glass).
	var below := _solid_at(_grid, p.pos - Vector3(0, h / 2 + 0.12, 0), i)
	var above := _solid_at(_grid, p.pos + Vector3(0, h / 2 + 0.12, 0), i)
	var beside := _solid_at(_grid, p.pos + u * (w / 2 + 0.12), i)
	var host := i
	for j in [below, above, beside]:
		if j >= 0 and pw.pieces[j].mat != "glass":
			host = j
			break
	var curtain := true
	var wall_face: float = glass_face.dot(nrm)
	for j in [below, above, beside]:
		if j < 0:
			continue
		var q: Structure.Piece = pw.pieces[j]
		if not q.mat in ["glass", "aluminium", "steel"]:
			curtain = false
		if q.mat != "glass":
			var f: float = (q.pos + nrm * (q.size.dot(nrm.abs()) / 2)).dot(nrm)
			if f > wall_face and f - glass_face.dot(nrm) < 0.9:
				wall_face = f
	var proud := wall_face - glass_face.dot(nrm)    # how deep the glass is set back in the wall
	var shopfront := bottom < 0.35 and h > 2.2
	if curtain and not shopfront:
		_curtain(i, p, nrm, u, w, h, glass_face, host)
		return true
	var paint := Color.hex((_frame_paint << 8) | 0xff)
	var fmat := "wood" if _brick or rng.randf() < 0.3 else "aluminium"
	if fmat == "aluminium":
		paint = Color.hex((_cap_paint << 8) | 0xff)
	var bar := 0.075 if fmat == "wood" else 0.06
	var fc := glass_face + nrm * (bar / 2)          # frames stand just in front of the glass
	var cy := p.pos.y
	var hb := host if above < 0 or pw.pieces[above].mat == "glass" else above
	var lb := host if below < 0 or pw.pieces[below].mat == "glass" else below
	# The frame round the opening.
	_box(fmat, hb, Vector3(fc.x, top - bar / 2, fc.z), u * w + Vector3(0, bar, 0) + nrm.abs() * bar, paint)
	_box(fmat, lb, Vector3(fc.x, bottom + bar / 2, fc.z), u * w + Vector3(0, bar, 0) + nrm.abs() * bar, paint)
	for sgn: float in [-1.0, 1.0]:
		var c := fc + u * sgn * (w / 2 - bar / 2)
		_box(fmat, host, Vector3(c.x, cy, c.z), u * bar + Vector3(0, h, 0) + nrm.abs() * bar, paint)
	# Mullions and transoms: a wide window in two or three lights, a tall one with a fanlight or top light.
	var lights := 1
	if w > 1.3:
		lights = 2 if w < 2.8 else 3
	if shopfront:
		lights = maxi(1, int(w / 1.8))
	for m in range(1, lights):
		var c := fc + u * (-w / 2 + w * m / lights)
		_box(fmat, host, Vector3(c.x, cy, c.z), u * bar * 0.8 + Vector3(0, h, 0) + nrm.abs() * bar * 0.9, paint)
	if h > 1.9:
		var ty := top - (0.5 if h < 2.8 else 0.75)
		_box(fmat, host, Vector3(fc.x, ty, fc.z), u * w + Vector3(0, bar * 0.8, 0) + nrm.abs() * bar * 0.9, paint)
	if shopfront:
		_shopfront(i, p, nrm, u, w, h, glass_face, wall_face, host, paint, fmat, shop)
		return true
	# A sill under the opening, standing proud of the wall, and a lintel over it in a brick or stone wall.
	if bottom > 0.35 and below >= 0:
		var sd := maxf(proud, 0.0) + 0.07
		var sc := glass_face + nrm * (sd / 2 - 0.02)
		var smat := "stone" if _brick else ("concrete" if pw.pieces[below].mat in ["concrete", "precast"] else pw.pieces[below].mat)
		if not Structure.MATERIALS.has(smat) or smat == "glass":
			smat = "stone"
		_box(smat, lb, Vector3(sc.x, bottom - 0.035, sc.z), u * (w + 0.18) + Vector3(0, 0.07, 0) + nrm.abs() * (sd + 0.02))
	if _brick and above >= 0 and proud > 0.05:
		var lc := glass_face + nrm * (proud + 0.012 - 0.06)
		_box("stone", hb, Vector3(lc.x, top + 0.11, lc.z), u * (w + 0.28) + Vector3(0, 0.22, 0) + nrm.abs() * 0.12)
	# Now and then an air conditioner hung on the wall under a window of a brick or stone building.
	if bottom > 3.0 and below >= 0 and Structure.family(pw.pieces[below].mat) in ["brick", "stone", "concrete"] and pw.pieces[below].role != "deck" and rng.randf() < 0.07:
		var ac := glass_face + nrm * (proud + 0.16)
		_model("ac", lb, Vector3(ac.x, bottom - 0.55, ac.z), Basis.looking_at(-nrm, Vector3.UP), Color(0.95, 0.95, 0.93))
	return true


## Caps over the joints of a glass wall: a mullion cap up the pane's edges, a transom cap along its top, both standing
## out in front of the glass, so a tower's face reads as a framed grid rather than one sheet.
func _curtain(i: int, p: Structure.Piece, nrm: Vector3, u: Vector3, w: float, h: float, glass_face: Vector3, host: int) -> void:
	var paint := Color.hex((_cap_paint << 8) | 0xff)
	var depth := 0.11
	var c := glass_face + nrm * (depth / 2)
	var cap := 0.065
	# Up both edges (a neighbour's cap stands on the shared edge too, so only this pane's own +u edge, and its -u
	# edge where nothing of glass is next to it).
	for sgn: float in [1.0, -1.0]:
		if sgn < 0.0 and _solid_at(_grid, p.pos - u * (w / 2 + 0.1), i) >= 0 and pw.pieces[_solid_at(_grid, p.pos - u * (w / 2 + 0.1), i)].mat == "glass":
			continue
		var e := c + u * sgn * (w / 2)
		_box("aluminium", host, Vector3(e.x, p.pos.y, e.z), u * cap + Vector3(0, h, 0) + nrm.abs() * depth, paint)
	_box("aluminium", host, Vector3(c.x, p.pos.y + h / 2, c.z), u * (w + cap) + Vector3(0, cap, 0) + nrm.abs() * depth, paint)
	var under := _solid_at(_grid, p.pos - Vector3(0, h / 2 + 0.1, 0), i)
	if under < 0 or pw.pieces[under].mat != "glass":
		_box("aluminium", host, Vector3(c.x, p.pos.y - h / 2, c.z), u * (w + cap) + Vector3(0, cap, 0) + nrm.abs() * depth, paint)
	# A wide pane is two lights.
	if w > 2.2:
		_box("aluminium", host, Vector3(c.x, p.pos.y, c.z), u * cap * 0.7 + Vector3(0, h, 0) + nrm.abs() * depth * 0.7, paint)


## A shop window's front: a painted stall riser under the glass and a fascia over it with the shop's name.
func _shopfront(i: int, p: Structure.Piece, nrm: Vector3, u: Vector3, w: float, h: float, glass_face: Vector3, wall_face: float, host: int, paint: Color, fmat: String, shop: Dictionary) -> void:
	var rc := glass_face + nrm * 0.06
	_box(fmat, host, Vector3(rc.x, p.pos.y - h / 2 + 0.24, rc.z), u * w + Vector3(0, 0.48, 0) + nrm.abs() * 0.12, paint)
	var top := p.pos.y + h / 2
	var fascia := Color.hex((int(shop.fascia) << 8) | 0xff)
	var out := maxf(wall_face - glass_face.dot(nrm), 0.0) + 0.14
	var fc := glass_face + nrm * (out / 2)
	var fh := 0.62
	var fy := top - fh / 2 - 0.02
	_box("wood", host, Vector3(fc.x, fy, fc.z), u * (w + 0.1) + Vector3(0, fh, 0) + nrm.abs() * out, fascia)
	# A thin cornice moulding on the fascia's top.
	var mc := glass_face + nrm * (out / 2 + 0.03)
	_box("wood", host, Vector3(mc.x, top - 0.02, mc.z), u * (w + 0.18) + Vector3(0, 0.07, 0) + nrm.abs() * (out + 0.06), fascia.darkened(0.25))
	# The name once on each side of the building, on the first shop window wide enough to carry it.
	var side := "%d,%d" % [roundi(nrm.x), roundi(nrm.z)]
	if w < 1.6 or (shop.named as Dictionary).has(side):
		return
	shop.named[side] = true
	var label := Label3D.new()
	label.text = shop.name
	label.font_size = 64
	label.pixel_size = clampf(w * 0.75 / maxf(shop.name.length(), 6) / 38.0, 0.0022, 0.0055)
	label.modulate = Color(0.95, 0.9, 0.78) if fascia.get_luminance() < 0.4 else Color(0.12, 0.12, 0.12)
	label.outline_size = 0
	label.shaded = true
	label.double_sided = false
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var at := glass_face + nrm * (out + 0.005)
	var xf := Transform3D(Basis.looking_at(-nrm, Vector3.UP), Vector3(at.x, fy, at.z))
	label.transform = xf
	label.layers = PieceWorld.STANDING_LAYER
	add_child(label)
	var li := labels.size()
	labels.append([label, host, Transform3D(Basis(), -pw.pieces[host].pos) * xf])
	if not host_labels.has(host):
		host_labels[host] = []
	host_labels[host].append(li)


# ------------------------------------------------------------------ roofs
## Coping on the parapets and plant on a flat roof: condensers, vent stacks, a hatch, an aerial, maybe a tank or a
## dish, kept clear of the parapet and of whatever the builder already put up there.
func _roof(first: int, count: int) -> void:
	var top := -INF
	var slabs: Array = []
	for i in range(first, first + count):
		var p: Structure.Piece = pw.pieces[i]
		if pw.interior[i] or p.trim or p.mat == "glass":
			continue
		if p.size.y <= 0.6 and p.size.x >= 0.9 and p.size.z >= 0.9:
			var t := p.pos.y + p.size.y / 2
			if t > top + 0.05:
				top = t
				slabs = [i]
			elif absf(t - top) <= 0.05:
				slabs.append(i)
	if slabs.is_empty() or top < 3.0:
		return
	# A pitched roof's tiles or shingles at the very top: only an aerial on the ridge.
	var pitched := false
	var ridge := Vector3(-INF, -INF, -INF)
	var ridge_i := -1
	for i in range(first, first + count):
		var p: Structure.Piece = pw.pieces[i]
		if p.mat in ["roof_tile", "shingle"]:
			pitched = true
			if p.pos.y + p.size.y / 2 > ridge.y:
				ridge = p.pos + Vector3(0, p.size.y / 2, 0)
				ridge_i = i
	if pitched:
		if ridge_i >= 0 and rng.randf() < 0.6:
			_model("mast", ridge_i, ridge, Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * 0.45))
		return
	stats.roofs += 1
	_reserved.clear()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for i in slabs:
		var p: Structure.Piece = pw.pieces[i]
		lo = lo.min(Vector2(p.pos.x - p.size.x / 2, p.pos.z - p.size.z / 2))
		hi = hi.max(Vector2(p.pos.x + p.size.x / 2, p.pos.z + p.size.z / 2))
	# Coping on top of the parapet: what stands on the roof slab's edge, under a metre and a half high, with no trim on it.
	var stone := "stone" if _brick else "concrete"
	for i in range(first, first + count):
		var p: Structure.Piece = pw.pieces[i]
		if pw.interior[i] or p.trim or p.mat == "glass" or p.kind != "block":
			continue
		var b := p.pos.y - p.size.y / 2
		if absf(b - top) > 0.06 or p.size.y > 1.5 or p.size.y < 0.4:
			continue
		var near_edge := p.pos.x - p.size.x / 2 < lo.x + 0.8 or p.pos.x + p.size.x / 2 > hi.x - 0.8 or p.pos.z - p.size.z / 2 < lo.y + 0.8 or p.pos.z + p.size.z / 2 > hi.y - 0.8
		if not near_edge:
			continue
		var cap_top := p.pos.y + p.size.y / 2
		if _trim_near(Vector3(p.pos.x, cap_top + 0.06, p.pos.z), Vector3(p.size.x / 2, 0.05, p.size.z / 2)):
			continue
		var thin_x := p.size.x < p.size.z
		var sz := Vector3(p.size.x + (0.1 if thin_x else 0.0), 0.08, p.size.z + (0.0 if thin_x else 0.1))
		_box(stone, i, Vector3(p.pos.x, cap_top + 0.04, p.pos.z), sz)
	# Plant on the roof.
	var area := (hi.x - lo.x) * (hi.y - lo.y)
	var want := clampi(int(area / 30.0), 1, 9)
	var tall := top > 14.0
	var placed := 0
	var mast := false
	var tank := false
	for attempt in want * 6:
		if placed >= want:
			break
		var at := Vector3(rng.randf_range(lo.x + 1.4, hi.x - 1.4), top, rng.randf_range(lo.y + 1.4, hi.y - 1.4))
		if hi.x - lo.x < 3.0 or hi.y - lo.y < 3.0:
			break
		var host := _solid_at(_grid, at - Vector3(0, 0.1, 0))
		if host < 0 or not host in slabs:
			continue
		var pick := rng.randf()
		var name := "condenser"
		var room := Vector3(0.8, 1.2, 0.7)
		if pick < 0.12 and not mast:
			name = "mast"
			room = Vector3(0.8, 2.0, 0.8)
			mast = true
		elif pick < 0.22 and tall and not tank and area > 120.0:
			name = "tank"
			room = Vector3(1.3, 2.0, 1.3)
			tank = true
		elif pick < 0.4:
			name = "vents"
			room = Vector3(0.5, 0.8, 0.5)
		elif pick < 0.52:
			name = "hatch"
			room = Vector3(0.7, 0.5, 0.7)
		elif pick < 0.6:
			name = "dish"
			room = Vector3(0.6, 0.6, 0.6)
		# Clear of anything the builder put up there (a stair house, a plant box, a parapet).
		var clash := false
		for q in [Vector3(0, room.y, 0), Vector3(room.x, 0.3, room.z), Vector3(-room.x, 0.3, -room.z), Vector3(room.x, 0.3, -room.z), Vector3(-room.x, 0.3, room.z)]:
			if _solid_at(_grid, at + q) >= 0:
				clash = true
				break
		if clash or not _clear_of_reserved(at, room):
			continue
		var turn := roundf(rng.randf() * 3.0) * PI / 2.0 + (rng.randf() - 0.5) * 0.1
		_model(name, host, at, Basis(Vector3.UP, turn), Color.WHITE.darkened(rng.randf() * 0.12))
		# Mark the spot taken, so the next part keeps clear of it.
		_reserve(host, at, room)
		placed += 1


## Where roof parts already stand on the roof being dressed: [centre, half size], so later ones keep clear.
var _reserved: Array = []
func _reserve(_host: int, at: Vector3, room: Vector3) -> void:
	_reserved.append([at + Vector3(0, room.y / 2, 0), room / 2 + Vector3(0.25, 0, 0.25)])


func _clear_of_reserved(at: Vector3, room: Vector3) -> bool:
	var c := at + Vector3(0, room.y / 2, 0)
	for e in _reserved:
		var d: Vector3 = (c - e[0]).abs()
		var h: Vector3 = e[1] + room / 2
		if d.x < h.x and d.z < h.z:
			return false
	return true


# ------------------------------------------------------------------ downpipes
## A downpipe down one corner of the front: from just under the roof to the ground, a length per storey, each fixed
## to the wall piece behind it (so a pipe breaks up with its wall).
func _downpipe(corner: Vector2) -> bool:
	var x := corner.x + (0.18 if corner.x <= _lo.x + 0.01 else -0.18)
	var z := corner.y + 0.08
	var y := 0.2
	var made := 0
	while y < _hi.y - 0.6:
		var seg := minf(3.0, _hi.y - 0.6 - y)
		var wall := _solid_at(_grid, Vector3(x, y + seg / 2, z - 0.2))
		if wall < 0:
			return made > 0
		_model("pipe", wall, Vector3(x, y + seg / 2, z), Basis.from_scale(Vector3(0.1, seg, 0.1)))
		made += 1
		y += seg
	return made > 0


# ------------------------------------------------------------------ the street
## Kerbs along the outside edges of the paved lots, a channel of setts in the road beside them, and weeds along both.
## Laid again for every map; the verge grass is laid once (verges()).
func _street(map: Dictionary) -> void:
	var lots: Array = Generator.subtract_all(map.get("lots", []), map.get("pits", []))
	for r in lots:
		var rect: Rect2 = r
		for side in 4:
			var a: Vector2
			var b: Vector2
			var out: Vector2
			match side:
				0:
					a = rect.position
					b = Vector2(rect.end.x, rect.position.y)
					out = Vector2(0, -1)
				1:
					a = Vector2(rect.position.x, rect.end.y)
					b = rect.end
					out = Vector2(0, 1)
				2:
					a = rect.position
					b = Vector2(rect.position.x, rect.end.y)
					out = Vector2(-1, 0)
				_:
					a = Vector2(rect.end.x, rect.position.y)
					b = rect.end
					out = Vector2(1, 0)
			var length := a.distance_to(b)
			var n := maxi(1, int(round(length / 0.9)))
			var seg := length / n
			var along := (b - a) / length
			for k in n:
				var m := a + along * (k + 0.5) * seg
				var probe := m + out * 0.4
				var covered := false
				for o in lots:
					if (o as Rect2).has_point(probe):
						covered = true
						break
				if covered:
					continue
				var c := m - out * 0.15
				var size := Vector3(absf(along.x) * (seg - 0.012) + absf(out.x) * 0.3, 0.075, absf(along.y) * (seg - 0.012) + absf(out.y) * 0.3)
				var shade := 0.9 + rng.randf() * 0.18
				_add("gbox/granite", -1, Transform3D(Basis.from_scale(size), Vector3(c.x, 0.0375, c.y)), Color(shade, shade, shade), 0.5)
				stats.kerbs += 1
				# The channel: a strip of darker setts flush with the road.
				var g := m + out * 0.16
				var gs := Vector3(absf(along.x) * seg + absf(out.x) * 0.3, 0.012, absf(along.y) * seg + absf(out.y) * 0.3)
				_add("gbox/concrete", -1, Transform3D(Basis.from_scale(gs), Vector3(g.x, 0.006, g.y)), Color(0.62, 0.61, 0.6), 0.9)
				# Weeds in the gap between kerb and road, here and there.
				if rng.randf() < 0.12:
					var wp := m + out * 0.02 + along * (rng.randf() - 0.5) * seg
					_add("gmodel/tuft/grass", -1, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * (0.5 + rng.randf() * 0.5)), Vector3(wp.x, 0.0, wp.y)), _grass_colour(0.3))
	# Weeds along the foot of the buildings' walls, where the paving meets them.
	for k in pw.structures.size():
		var s: Structure = pw.structures[k]
		if s.name == "pole" or s.pieces.size() < 40:
			continue
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in s.pieces:
			if p.pos.y - p.size.y / 2 < 0.2 and p.pos.y + p.size.y / 2 > 0.2:
				lo = lo.min(Vector2(p.pos.x - p.size.x / 2, p.pos.z - p.size.z / 2))
				hi = hi.max(Vector2(p.pos.x + p.size.x / 2, p.pos.z + p.size.z / 2))
		if lo.x == INF:
			continue
		var per := int((hi - lo).length() * 0.6)
		for n in per:
			var side := rng.randi() % 4
			var t := rng.randf()
			var wp: Vector2
			match side:
				0: wp = Vector2(lerpf(lo.x, hi.x, t), lo.y - 0.05)
				1: wp = Vector2(lerpf(lo.x, hi.x, t), hi.y + 0.05)
				2: wp = Vector2(lo.x - 0.05, lerpf(lo.y, hi.y, t))
				_: wp = Vector2(hi.x + 0.05, lerpf(lo.y, hi.y, t))
			_add("gmodel/tuft/grass", -1, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * (0.4 + rng.randf() * 0.5)), Vector3(wp.x, 0.015, wp.y)), _grass_colour(0.4))


func _grass_colour(dry: float) -> Color:
	var g := Color(0.42, 0.52, 0.22).lerp(Color(0.62, 0.58, 0.32), clampf(rng.randf() * dry * 2.0, 0.0, 1.0))
	return g * (0.85 + rng.randf() * 0.3)


## Tufts of grass over the verges round the block (rects as [centre x, centre z, size x, size z]): a few to the square
## metre, thicker along the edges where the mower misses, in tiles of about 20 m so the far ones drop out with
## distance. Laid once; the verges don't change with the map.
func verges(list: Array, avoid: Array) -> void:
	for n in verge_nodes:
		(n as Node).queue_free()
	verge_nodes.clear()
	var r := RandomNumberGenerator.new()
	r.seed = SEED + 5
	var tiles := {}
	for v in list:
		var c := Vector2(v[0], v[1])
		var sz := Vector2(v[2], v[3])
		var count := int(sz.x * sz.y * 3.2)
		for k in count:
			var p := c + Vector2((r.randf() - 0.5) * sz.x, (r.randf() - 0.5) * sz.y)
			var skip := false
			for a in avoid:
				if p.distance_squared_to(a) < 0.36:
					skip = true
					break
			if skip:
				continue
			var key := Vector2i((p / 20.0).floor())
			if not tiles.has(key):
				tiles[key] = []
			var dry := 0.25 + 0.75 * clampf(1.0 - minf(absf(p.x - c.x) - sz.x / 2 + 1.5, 0.0) * -1.0, 0.0, 1.0)
			var g := Color(0.4, 0.5, 0.2).lerp(Color(0.6, 0.57, 0.3), r.randf() * 0.6)
			g = g * (0.8 + r.randf() * 0.35)
			tiles[key].append(Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(1, 0.7 + r.randf() * 0.7, 1) * (0.7 + r.randf() * 0.6)), Vector3(p.x, 0.03, p.y)))
			tiles[key].append(g)
	for key in tiles.keys():
		var list2: Array = tiles[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = models.tuft.grass
		mm.instance_count = list2.size() / 2
		for k in mm.instance_count:
			mm.set_instance_transform(k, list2[k * 2])
			mm.set_instance_color(k, list2[k * 2 + 1])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mats.grass
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 110.0
		mi.visibility_range_end_margin = 15.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mi)
		verge_nodes.append(mi)
		stats.tufts += mm.instance_count


# ------------------------------------------------------------------ following the building as it comes down
func _on_freed(i: int) -> void:
	if host_els.has(i) or host_labels.has(i):
		riding[i] = [Vector3.INF, 0]
		parked.erase(i)


func _on_destroyed(i: int, _pos: Vector3, _size: Vector3, _mat: String, _vel: Vector3, _debris: float) -> void:
	_hide(i)


func _hide(i: int) -> void:
	riding.erase(i)
	parked.erase(i)
	if host_els.has(i):
		for e in host_els[i]:
			(batches[el_batch[e]][1] as MultiMesh).set_instance_transform(el_slot[e], HIDDEN)
		host_els.erase(i)
	if host_labels.has(i):
		for li in host_labels[i]:
			(labels[li][0] as Label3D).visible = false
		host_labels.erase(i)


func _process(_dt: float) -> void:
	if pw == null or not is_instance_valid(pw):
		return
	if riding.is_empty() and parked.is_empty():
		return
	# Parked hosts are looked at a few at a time: one that moves again rides once more.
	if not parked.is_empty():
		var pk: Array = parked.keys()
		for n in mini(PARK_CHECK, pk.size()):
			_park_at = (_park_at + 1) % pk.size()
			var i: int = pk[_park_at]
			var t := pw.transform_of(i)
			if not t.origin.is_equal_approx(parked[i]):
				parked.erase(i)
				riding[i] = [Vector3.INF, 0]
	if riding.is_empty():
		return
	if _ride_keys.size() != riding.size() or _ride_at >= _ride_keys.size():
		_ride_keys = riding.keys()
		_ride_at = 0
	var moved := 0
	while moved < RIDE_BUDGET and _ride_at < _ride_keys.size():
		var i: int = _ride_keys[_ride_at]
		_ride_at += 1
		if not riding.has(i):
			continue
		if not pw.alive[i]:
			_hide(i)
			continue
		var t := pw.transform_of(i)
		var e: Array = riding[i]
		if t.origin.is_equal_approx(e[0]):
			e[1] += 1
			if e[1] >= PARK_AFTER:
				riding.erase(i)
				parked[i] = t.origin
			continue
		e[0] = t.origin
		e[1] = 0
		if host_els.has(i):
			for el in host_els[i]:
				(batches[el_batch[el]][1] as MultiMesh).set_instance_transform(el_slot[el], t * el_local[el])
				moved += 1
			stats.rides += host_els[i].size()
		if host_labels.has(i):
			for li in host_labels[i]:
				(labels[li][0] as Label3D).transform = t * (labels[li][2] as Transform3D)
	if _ride_at >= _ride_keys.size():
		_ride_at = 0
		_ride_keys = riding.keys()
