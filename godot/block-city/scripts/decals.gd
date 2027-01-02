class_name Decals
extends Node3D
## Marks painted onto the street and the buildings with Godot's Decal nodes, so none of them adds geometry: oil stains,
## manhole covers, drain grates and arrows on the road, grime streaking down from sills and parapets, water stains
## and hairline cracks near the foot of the walls; and, where damage happens, cracks and soot on the faces next to a
## charge and cracks in the street where something heavy comes down.
##
## The pictures are painted in code once per run, into one atlas (8 cells of CELL pixels, an albedo image and a normal
## image), and each cell is handed to the decals as its own texture: a Decal takes a whole texture, and Forward+ packs
## every decal texture into its own atlas anyway. Decals are drawn per pixel in the clustered pass, so a hundred of
## them on screen cost about as much as one extra texture read on the pixels they cover.
##
## The marks on a map come from the map's seed, so a map built again gets the same ones (check_reset counts them).
## Marks on a wall are drawn only on standing pieces (PieceWorld.STANDING_LAYER): a piece that starts to fall moves to
## the rubble layer and leaves the grime behind, and the decals over it are hidden. The soot fx.gd spreads round a
## charge (Fx.scorch_mark) and the dust patches where floors land (Fx.dust_decals) are left to fx.gd; the scorch here
## is the burnt splash on the face itself.

const CELL := 128
const KINDS := ["grime", "stain", "crack", "scorch", "oil", "manhole", "arrow", "grate"]
const MAX_STATIC := 160          # marks laid on a new map
const MAX_DAMAGE := 64           # cracks and soot from blasts and landings, the oldest recycled first
const PER_BLAST := 6             # damage marks one charge may leave
const LAND_MOMENTUM := 30000.0   # kg m/s: a landing this hard cracks the street under it

## The street the roads run along: asphalt inside this (x and z), outside the grass verges begin.
const STREET := Rect2(-38.5, -39.5, 79.0, 73.0)
const ROAD_Z := -5.5             # the road along x (world.gd's centre line)
const ROAD_X := 14.5             # the road along z

static var atlas: Image          # albedo, 4 x 2 cells
static var atlas_normal: Image
static var albedo := {}          # kind -> ImageTexture
static var normal := {}          # kind -> ImageTexture (only the kinds with relief)
static var paint_ms := 0.0

var placed: Array[Decal] = []    # the map's own marks
var damage: Array = []           # [Decal, age, full albedo mix]
var bound := {}                  # piece index -> [Decal] drawn on it, hidden when it goes
var pw: PieceWorld
var paved: Array = []           # the map's paved lots
var lots: Array = []            # what the street marks keep off: the lots and the basement pits
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	if atlas == null:
		paint()


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_draw(dt)
	Perf.add("decals.draw", Time.get_ticks_usec() - t0)


func _frame_draw(dt: float) -> void:
	for e in damage:
		if e[1] >= 0.25:
			continue
		e[1] += dt
		(e[0] as Decal).albedo_mix = e[2] * clampf(e[1] / 0.25, 0.0, 1.0)


## How many decals there are now: the map's own, and the damage marks.
func count() -> int:
	return placed.size() + damage.size()


# --- The atlas -----------------------------------------------------------------------------------------------------

## Paints every cell of the atlas and cuts it into textures. About a quarter of a second, once per run.
static func paint() -> void:
	var t0 := Time.get_ticks_usec()
	atlas = Image.create(CELL * 4, CELL * 2, false, Image.FORMAT_RGBA8)
	atlas_normal = Image.create(CELL * 4, CELL * 2, false, Image.FORMAT_RGBA8)
	atlas_normal.fill(Color(0.5, 0.5, 1.0, 1.0))
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.seed = 9091
	noise.frequency = 1.0 / 24.0
	noise.fractal_octaves = 3
	for k in KINDS.size():
		var ox := (k % 4) * CELL
		var oy := (k / 4) * CELL
		var height := PackedFloat32Array()
		height.resize(CELL * CELL)
		height.fill(0.5)
		var mask := PackedFloat32Array()
		if KINDS[k] == "crack":
			mask = _crack_mask(k)
		for y in CELL:
			for x in CELL:
				var u := (x + 0.5) / CELL
				var v := (y + 0.5) / CELL
				var out: Array = _paint_pixel(KINDS[k], u, v, noise, ox + x, oy + y, mask, x, y)
				atlas.set_pixel(ox + x, oy + y, out[0])
				height[y * CELL + x] = out[1]
		if KINDS[k] in ["crack", "manhole", "grate", "scorch"]:
			_normals_from(height, ox, oy, 3.0 if KINDS[k] != "scorch" else 1.0)
	for k in KINDS.size():
		var r := Rect2i((k % 4) * CELL, (k / 4) * CELL, CELL, CELL)
		var a := atlas.get_region(r)
		a.generate_mipmaps()
		albedo[KINDS[k]] = ImageTexture.create_from_image(a)
		if KINDS[k] in ["crack", "manhole", "grate", "scorch"]:
			var n := atlas_normal.get_region(r)
			n.generate_mipmaps(true)
			normal[KINDS[k]] = ImageTexture.create_from_image(n)
	paint_ms = (Time.get_ticks_usec() - t0) / 1000.0


## One pixel of a cell: [albedo with alpha, height 0..1 (0.5 flat)]. u across, v down the cell.
static func _paint_pixel(kind: String, u: float, v: float, noise: FastNoiseLite, px: int, py: int, mask: PackedFloat32Array, x: int, y: int) -> Array:
	var n := noise.get_noise_2d(px, py)              # -1..1, smooth
	var c := Vector2(u - 0.5, v - 0.5)
	var r := c.length() * 2.0                         # 0 at the centre, 1 at the edge of the cell
	match kind:
		"grime":
			# Runs of dirt washed down from a ledge: strong under the ledge (the top of the cell), thinning out lower down
			# in streaks of different lengths.
			var col := noise.get_noise_2d(px * 2.5, 0.0) * 0.5 + 0.5
			var reach := 0.25 + col * 0.75
			var down := clampf(1.0 - v / reach, 0.0, 1.0)
			var side := sin(PI * u)
			var a := pow(down, 1.4) * smoothstep(0.0, 0.5, side) * (0.55 + 0.45 * col) * (0.8 + 0.2 * n)
			return [Color(0.11, 0.1, 0.085, clampf(a * 0.85, 0.0, 1.0)), 0.5]
		"stain":
			# A dried water stain: a faint blotch with a darker tide line round it.
			var edge := 0.62 + 0.18 * n
			var inside := 1.0 - smoothstep(edge - 0.05, edge, r)
			var tide := exp(-pow((r - edge) / 0.035, 2.0))
			var a := inside * 0.22 + tide * 0.4
			return [Color(0.3, 0.26, 0.19, clampf(a, 0.0, 1.0)), 0.5]
		"crack":
			var m := mask[y * CELL + x]
			return [Color(0.05, 0.045, 0.04, clampf(m * 0.95, 0.0, 1.0)), 0.5 - 0.5 * m]
		"scorch":
			# Soot thrown out from the middle in rays, black at the heart, brown-grey at the tips.
			var ang := atan2(c.y, c.x)
			var ray := noise.get_noise_2d(cos(ang) * 60.0 + 300.0, sin(ang) * 60.0 + 300.0) * 0.5 + 0.5
			var reach := 0.45 + 0.5 * ray
			var a := 1.0 - smoothstep(0.1, reach, r)
			a *= 0.85 + 0.15 * n
			var col := Color(0.03, 0.026, 0.022).lerp(Color(0.16, 0.14, 0.12), clampf(r / reach, 0.0, 1.0))
			return [Color(col.r, col.g, col.b, clampf(a, 0.0, 1.0)), 0.5 - 0.08 * a * (0.5 + 0.5 * n)]
		"oil":
			# A drip of oil soaked into the asphalt: dark and soft-edged, darkest where it pooled.
			var edge := 0.7 + 0.22 * n
			var a := (1.0 - smoothstep(edge * 0.4, edge, r)) * 0.8
			return [Color(0.025, 0.024, 0.027, a), 0.5]
		"manhole":
			# A cast-iron cover in its frame: a raised rim, a field of raised squares, a gap round the outside.
			if r > 0.98:
				return [Color(0, 0, 0, 0), 0.5]
			var iron := Color(0.2, 0.19, 0.18).lerp(Color(0.3, 0.18, 0.1), clampf(n * 0.6, 0.0, 1.0))
			var h := 0.45
			if r > 0.9:
				return [Color(0.04, 0.04, 0.04, 1.0 - smoothstep(0.95, 0.98, r)), 0.1]
			if r > 0.78:
				h = 0.85
			elif r < 0.72:
				var g := Vector2(fposmod(u * 10.0, 1.0), fposmod(v * 10.0, 1.0))
				if absf(g.x - 0.5) < 0.3 and absf(g.y - 0.5) < 0.3:
					h = 0.75
			var shade := 0.85 + 0.3 * (h - 0.5)
			return [Color(iron.r * shade, iron.g * shade, iron.b * shade, 1.0), h]
		"arrow":
			# A white road arrow pointing to the top of the cell, the paint worn in places.
			var w := absf(u - 0.5)
			var paint := 0.0
			if v > 0.36 and v < 0.95 and w < 0.065:
				paint = 1.0
			elif v > 0.05 and v <= 0.38 and w < (v - 0.05) / 0.33 * 0.27:
				paint = 1.0
			var wear := smoothstep(-0.55, -0.25, n)
			return [Color(0.9, 0.9, 0.86, paint * wear * 0.92), 0.5 + 0.03 * paint]
		"grate":
			# A drain grate by the kerb: an iron frame with slots across it.
			var e := maxf(absf(c.x), absf(c.y)) * 2.0
			if e > 0.98:
				return [Color(0, 0, 0, 0), 0.5]
			var h := 0.7
			var col := Color(0.17, 0.16, 0.15)
			if e < 0.82 and fposmod(u * 9.0, 1.0) < 0.55:
				h = 0.05
				col = Color(0.02, 0.02, 0.02)
			return [Color(col.r, col.g, col.b, 1.0), h]
	return [Color(0, 0, 0, 0), 0.5]


## The crack cell's lines: a few branching random walks out from near the middle, drawn into a coverage mask.
static func _crack_mask(salt: int) -> PackedFloat32Array:
	var m := PackedFloat32Array()
	m.resize(CELL * CELL)
	var r := RandomNumberGenerator.new()
	r.seed = 5150 + salt
	var walks: Array = []   # [position, direction, length left, width]
	for k in 4:
		var a := TAU * k / 4.0 + r.randf_range(-0.5, 0.5)
		walks.append([Vector2(CELL * 0.5, CELL * 0.5), Vector2.from_angle(a), CELL * r.randf_range(0.3, 0.5), 1.6])
	while not walks.is_empty():
		var w: Array = walks.pop_back()
		var p: Vector2 = w[0]
		var d: Vector2 = w[1]
		var left: float = w[2]
		var width: float = w[3]
		while left > 0.0:
			d = d.rotated(r.randf_range(-0.45, 0.45)).normalized()
			p += d
			left -= 1.0
			if p.x < 2 or p.y < 2 or p.x > CELL - 3 or p.y > CELL - 3:
				break
			var rad := maxf(0.6, width * (0.5 + 0.5 * left / CELL))
			for oy in range(-2, 3):
				for ox in range(-2, 3):
					var q := Vector2i(int(p.x) + ox, int(p.y) + oy)
					var dist := Vector2(q.x + 0.5, q.y + 0.5).distance_to(p)
					var cov := clampf(rad - dist + 0.5, 0.0, 1.0)
					var i := q.y * CELL + q.x
					m[i] = maxf(m[i], cov)
			if r.randf() < 0.035 and width > 0.7:
				walks.append([p, d.rotated(r.randf_range(0.5, 1.1) * (1 if r.randf() < 0.5 else -1)), left * 0.6, width * 0.6])
	return m


## Tangent-space normals from a cell's heights (OpenGL style, green up), into the normal atlas.
static func _normals_from(h: PackedFloat32Array, ox: int, oy: int, strength: float) -> void:
	for y in CELL:
		for x in CELL:
			var l := h[y * CELL + maxi(x - 1, 0)]
			var rr := h[y * CELL + mini(x + 1, CELL - 1)]
			var up := h[maxi(y - 1, 0) * CELL + x]
			var dn := h[mini(y + 1, CELL - 1) * CELL + x]
			var nv := Vector3((l - rr) * strength, (dn - up) * strength, 1.0).normalized()
			atlas_normal.set_pixel(ox + x, oy + y, Color(nv.x * 0.5 + 0.5, nv.y * 0.5 + 0.5, nv.z * 0.5 + 0.5, 1.0))


# --- Making decals -------------------------------------------------------------------------------------------------

## A decal of a kind, facing along `up` (the surface's outward normal), its picture's top towards `top`. size is
## [width, depth through the surface, height of the picture].
func _make(kind: String, at: Vector3, up: Vector3, top: Vector3, size: Vector3, mix: float, layer: int, fade_at: float) -> Decal:
	var d := Decal.new()
	var y := up.normalized()
	var z := -(top - y * top.dot(y)).normalized()   # the picture's top row sits at the decal's -Z
	var x := y.cross(z).normalized()
	d.transform = Transform3D(Basis(x, y, z), at)
	d.size = size
	d.texture_albedo = albedo[kind]
	if normal.has(kind):
		d.texture_normal = normal[kind]
	d.albedo_mix = mix
	d.normal_fade = 0.35
	d.upper_fade = 0.3
	d.lower_fade = 0.3
	d.cull_mask = layer
	d.distance_fade_enabled = true
	d.distance_fade_begin = fade_at
	d.distance_fade_length = 30.0
	add_child(d)
	return d


## Clears every mark, the map's and the damage, at once (taken out of the tree now, so a count straight after is right).
func clear() -> void:
	for d in placed:
		remove_child(d)
		d.queue_free()
	placed.clear()
	for e in damage:
		remove_child(e[0])
		e[0].queue_free()
	damage.clear()
	bound.clear()


## Lays the marks for a new map: on the street round its lots and on its buildings' outer faces. The same map seed
## gives the same marks.
func place(map: Dictionary, pieces: PieceWorld, map_seed: int) -> void:
	if atlas == null:
		paint()
	clear()
	pw = pieces
	paved = map.get("lots", [])
	lots = paved.duplicate()
	lots.append_array(map.get("pits", []))
	rng.seed = hash(map_seed * 7919 + 13)
	_street()
	_walls()


func _on_street(p: Vector2, margin: float) -> bool:
	if not STREET.has_point(p):
		return false
	for r in lots:
		if (r as Rect2).grow(margin).has_point(p):
			return false
	return true


func _keep(d: Decal) -> void:
	placed.append(d)


func _street() -> void:
	var ground := 1
	# Arrows in each lane, a pair at each end of a stretch: along x on the road at ROAD_Z, along z on the road at ROAD_X.
	for k in range(-4, 5):
		var x := k * 9.0 + 2.0
		for lane in [[-2.0, Vector3.RIGHT], [2.0, Vector3.LEFT]]:
			var p := Vector2(x, ROAD_Z + lane[0])
			if absf(x - ROAD_X) > 6.0 and _on_street(p, 1.0) and rng.randf() < 0.45:
				_keep(_make("arrow", Vector3(p.x, 0.0, p.y), Vector3.UP, lane[1], Vector3(1.1, 0.5, 3.2), 1.0, ground, 80.0))
		var z := k * 9.0 - 1.0
		for lane in [[-2.0, Vector3.BACK], [2.0, Vector3.FORWARD]]:
			var p := Vector2(ROAD_X + lane[0], z)
			if absf(z - ROAD_Z) > 6.0 and _on_street(p, 1.0) and rng.randf() < 0.45:
				_keep(_make("arrow", Vector3(p.x, 0.0, p.y), Vector3.UP, lane[1], Vector3(1.1, 0.5, 3.2), 1.0, ground, 80.0))
	# Manhole covers along the middle of the roads, a few metres apart at random.
	for k in 7:
		var along_x := k % 2 == 0
		var t := rng.randf_range(-34.0, 36.0)
		var p := Vector2(t, ROAD_Z + rng.randf_range(-0.6, 0.6)) if along_x else Vector2(ROAD_X + rng.randf_range(-0.6, 0.6), t)
		if _on_street(p, 0.8):
			var dia := rng.randf_range(0.75, 0.9)
			_keep(_make("manhole", Vector3(p.x, 0.0, p.y), Vector3.UP, Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU), Vector3(dia, 0.4, dia), 1.0, ground, 70.0))
	# Drain grates against the kerb of each paved lot, on the sides that face a road.
	for r in paved:
		var rr: Rect2 = r
		for side in 4:
			if rng.randf() < 0.4:
				continue
			var p: Vector2
			var dir: Vector3
			match side:
				0: p = Vector2(rng.randf_range(rr.position.x + 1, rr.end.x - 1), rr.position.y - 0.35); dir = Vector3.RIGHT
				1: p = Vector2(rng.randf_range(rr.position.x + 1, rr.end.x - 1), rr.end.y + 0.35); dir = Vector3.RIGHT
				2: p = Vector2(rr.position.x - 0.35, rng.randf_range(rr.position.y + 1, rr.end.y - 1)); dir = Vector3.BACK
				_: p = Vector2(rr.end.x + 0.35, rng.randf_range(rr.position.y + 1, rr.end.y - 1)); dir = Vector3.BACK
			if _on_street(p, 0.1):
				_keep(_make("grate", Vector3(p.x, 0.0, p.y), Vector3.UP, dir, Vector3(0.45, 0.4, 0.9), 1.0, ground, 60.0))
	# Oil stains, mostly down the middle of a lane where engines sit, and a few wherever.
	var tries := 0
	var stains := 0
	while stains < 22 and tries < 200:
		tries += 1
		var p: Vector2
		if rng.randf() < 0.7:
			var lane := rng.randf_range(1.5, 2.5) * (1.0 if rng.randf() < 0.5 else -1.0)
			p = Vector2(rng.randf_range(-36, 38), ROAD_Z + lane) if rng.randf() < 0.5 else Vector2(ROAD_X + lane, rng.randf_range(-37, 31))
		else:
			p = Vector2(rng.randf_range(STREET.position.x, STREET.end.x), rng.randf_range(STREET.position.y, STREET.end.y))
		if not _on_street(p, 0.5):
			continue
		var s := rng.randf_range(0.6, 1.8)
		_keep(_make("oil", Vector3(p.x, 0.0, p.y), Vector3.UP, Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU), Vector3(s, 0.4, s * rng.randf_range(0.7, 1.3)), rng.randf_range(0.55, 0.9), ground, 60.0))
		stains += 1


## Grime under the ledges and parapets of each building, water stains, and cracks near the foot of its walls: on the
## outer faces only (pieces whose face lies on the building's outline), and never on glass.
func _walls() -> void:
	if pw == null:
		return
	for k in pw.ranges.size():
		if placed.size() >= MAX_STATIC:
			return
		var s: Structure = pw.structures[k]
		if s.name == "pole":
			continue
		var first: int = pw.ranges[k][0]
		var n: int = pw.ranges[k][1]
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for i in range(first, first + n):
			var p: Structure.Piece = pw.pieces[i]
			if p.part == "furniture" or p.hangs:
				continue
			lo = lo.min(p.pos - p.size * 0.5)
			hi = hi.max(p.pos + p.size * 0.5)
		if lo.x == INF or hi.y < 2.0:
			continue
		# Pieces on each of the four faces: [index, face normal]. Ledges (trim) and the top course are listed apart.
		var ledges: Array = []
		var tops: Array = []
		var bases: Array = []
		var plain: Array = []
		for i in range(first, first + n):
			var p: Structure.Piece = pw.pieces[i]
			if p.mat in ["glass", "fixture", "ceiling_tile"] or p.part == "furniture" or p.hangs:
				continue
			var a := p.pos - p.size * 0.5
			var b := p.pos + p.size * 0.5
			if b.y < 0.2:
				continue
			for f in [[b.x, hi.x, Vector3.RIGHT], [-a.x, -lo.x, Vector3.LEFT], [b.z, hi.z, Vector3.BACK], [-a.z, -lo.z, Vector3.FORWARD]]:
				if absf(f[0] - f[1]) > 0.35:
					continue
				var e := [i, f[2]]
				if b.y > hi.y - 0.6:
					tops.append(e)
				elif p.trim:
					ledges.append(e)
				elif a.y < 0.6:
					bases.append(e)
				else:
					plain.append(e)
		var streaks := clampi(4 + (ledges.size() + tops.size()) / 12, 4, 14)
		for j in streaks:
			var from: Array = ledges if (j % 3 != 0 and not ledges.is_empty()) or tops.is_empty() else tops
			if from.is_empty():
				break
			_streak(from[rng.randi() % from.size()], hi)
		for j in 2:
			if not plain.is_empty():
				_on_face("stain", plain[rng.randi() % plain.size()], hi, rng.randf_range(0.8, 1.6), 0.0, rng.randf_range(0.5, 0.8))
		for j in 3:
			if not bases.is_empty():
				_on_face("crack", bases[rng.randi() % bases.size()], hi, rng.randf_range(0.6, 1.2), 0.0, rng.randf_range(0.6, 0.9))


func _bind(i: int, d: Decal) -> void:
	if not bound.has(i):
		bound[i] = []
	bound[i].append(d)


## Where a piece's outer face is: a point on it (at height y, `slide` along it) and the way along the face.
func _face_point(i: int, nrm: Vector3, y: float, slide: float) -> Vector3:
	var p: Structure.Piece = pw.pieces[i]
	var along := Vector3(absf(nrm.z), 0, absf(nrm.x))
	var half: float = (p.size * along).length() * 0.5
	var at := p.pos + nrm * ((p.size * nrm).abs().length() * 0.5) + along * clampf(slide, -1.0, 1.0) * maxf(half - 0.3, 0.0)
	at.y = y
	return at


func _streak(e: Array, hi: Vector3) -> void:
	if placed.size() >= MAX_STATIC:
		return
	var i: int = e[0]
	var nrm: Vector3 = e[1]
	var p: Structure.Piece = pw.pieces[i]
	var top := p.pos.y + (p.size.y * 0.5 if not p.trim else -p.size.y * 0.5)
	var h := minf(rng.randf_range(1.2, 3.4), top - 0.1)
	if h < 0.5:
		return
	var w := rng.randf_range(0.45, 1.3)
	var at := _face_point(i, nrm, top - h * 0.5, rng.randf_range(-1, 1)) - nrm * 0.3
	var d := _make("grime", at, nrm, Vector3.UP, Vector3(w, 0.9, h), rng.randf_range(0.5, 0.85), PieceWorld.STANDING_LAYER, 110.0)
	d.upper_fade = 0.2
	d.lower_fade = 0.2
	_keep(d)
	_bind(i, d)


func _on_face(kind: String, e: Array, hi: Vector3, s: float, _unused: float, mix: float) -> void:
	if placed.size() >= MAX_STATIC:
		return
	var i: int = e[0]
	var nrm: Vector3 = e[1]
	var p: Structure.Piece = pw.pieces[i]
	var y := clampf(p.pos.y + rng.randf_range(-0.3, 0.3) * p.size.y, maxf(s * 0.5, p.pos.y - p.size.y * 0.5 + s * 0.4), p.pos.y + p.size.y * 0.5 - s * 0.4)
	var at := _face_point(i, nrm, y, rng.randf_range(-1, 1)) - nrm * 0.3
	var d := _make(kind, at, nrm, Vector3.UP.rotated(nrm, rng.randf_range(-0.4, 0.4)), Vector3(s, 0.9, s), mix, PieceWorld.STANDING_LAYER, 90.0)
	_keep(d)
	_bind(i, d)


## A piece that broke away or came apart takes the marks drawn on it.
func unbind(i: int) -> void:
	if not bound.has(i):
		return
	for d in bound[i]:
		if is_instance_valid(d):
			(d as Decal).visible = false
	bound.erase(i)


# --- Damage --------------------------------------------------------------------------------------------------------

func _add_damage(d: Decal, mix: float) -> void:
	while damage.size() >= MAX_DAMAGE:
		var old: Array = damage.pop_front()
		remove_child(old[0])
		old[0].queue_free()
	d.albedo_mix = 0.0
	damage.append([d, 0.0, mix])


## A charge going off at `at`: rays out from it find the faces around it (the column it sits on, the walls and the
## floor near it), and each face gets a crack and the burnt splash of the blast. A crack field leaves cracks only,
## a weakener a few small ones. `budget` is how many marks this one may leave: a batch of charges shares the cap, so
## the last charges in a big batch don't recycle the first ones' marks straight away.
func blast(at: Vector3, mode := "push", budget := PER_BLAST) -> int:
	if not is_inside_tree():
		return 0
	var space := get_world_3d().direct_space_state
	if space == null:
		return 0
	var made := 0
	var reach := 3.5 if mode != "weaken" else 1.5
	var dirs: Array = [Vector3.DOWN]
	var turn := rng.randf() * TAU
	for k in 8:
		dirs.append(Vector3.FORWARD.rotated(Vector3.UP, turn + TAU * k / 8.0))
	for dir in dirs:
		if made >= budget:
			break
		var q := PhysicsRayQueryParameters3D.create(at - dir * 0.05, at + dir * reach)
		q.hit_from_inside = false
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var pos: Vector3 = hit.position
		var nrm: Vector3 = hit.normal
		if nrm.length() < 0.5:
			continue
		var near := 1.0 - pos.distance_to(at) / reach
		var on_ground := nrm.y > 0.7 and pos.y < 0.3
		var layer := 1 | PieceWorld.STANDING_LAYER if on_ground else PieceWorld.STANDING_LAYER
		var top := Vector3.UP if absf(nrm.y) < 0.7 else Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
		top = top.rotated(nrm, rng.randf_range(-0.6, 0.6))
		var s := (1.2 + 1.6 * near) * (0.5 if mode == "weaken" else 1.0)
		_add_damage(_make("crack", pos, nrm, top, Vector3(s, 0.6, s), 1.0, layer, 140.0), 0.95)
		made += 1
		if mode in ["crack", "weaken"] or made >= budget:
			continue
		if near > 0.35:
			var sc := 1.4 + 2.0 * near
			_add_damage(_make("scorch", pos, nrm, top, Vector3(sc, 0.6, sc), 1.0, layer, 140.0), 0.9 * near + 0.1)
			made += 1
	return made


## Something heavy coming down on the street cracks it where it lands (one crack every few metres at most).
func landing(pos: Vector3, mass: float, speed: float) -> void:
	if pos.y > 1.5 or mass * speed < LAND_MOMENTUM:
		return
	var p := Vector3(pos.x, 0.0, pos.z)
	for e in damage:
		if (e[0] as Decal).position.distance_to(p) < 2.5:
			return
	var s := clampf(1.2 + mass * speed / 60000.0, 1.2, 3.5)
	_add_damage(_make("crack", p, Vector3.UP, Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU), Vector3(s, 0.5, s), 1.0, 1, 120.0), 0.85)
