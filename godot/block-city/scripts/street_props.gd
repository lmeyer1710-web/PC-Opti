class_name StreetProps
extends RefCounted
## The street furniture round the block that nothing knocks down: trees on the verges, lamp posts, parked cars, bins,
## benches, a bus stop and bollards. All of it is decor, drawn with MultiMeshes and given no physics, and all of it
## stands outside the block's lots (the verges and the kerbs of the streets round them), out of the pits and out of
## the shots across the square. Plain shapes, no makers' names or marks.

## Where the verges' inner edges (the kerbs) run: x of the west and east kerbs, z of the north and south ones.
const KERB_W := -39.0
const KERB_E := 41.0
const KERB_N := -40.0
const KERB_S := 34.0

var world: World
var _seed := 777
var _parts := {}         # "prop/part" -> [mesh, material, Array of Transform3D, cast shadow]


func _r() -> float:
	_seed = (_seed * 1664525 + 1013904223) & 0xFFFFFFFF
	return _seed / 4294967296.0


## Builds everything and adds it to the world.
static func build(w: World) -> void:
	var sp := StreetProps.new()
	sp.world = w
	sp._make_trees()
	sp._make_lamps()
	sp._make_cars()
	sp._make_furniture()
	sp._flush()


# ------------------------------------------------------------------ trees
## Three kinds of tree, each a trunk tapering up into a few branches with clusters of leaves at their ends: a broad
## plane-like street tree, a tall narrow one and a small young one. Each kind is one mesh (bark and leaves), set down
## many times turned and scaled at random.
const SPECIES := [
	# trunk height, trunk radius, branches, branch length, crown radius, leaf clusters, card size
	{"h": 4.2, "r": 0.2, "branches": 5, "reach": 2.4, "crown": 2.8, "clusters": 34, "card": 1.9},
	{"h": 6.0, "r": 0.16, "branches": 4, "reach": 1.3, "crown": 1.6, "clusters": 30, "card": 1.6},
	{"h": 2.6, "r": 0.1, "branches": 3, "reach": 1.2, "crown": 1.5, "clusters": 16, "card": 1.3},
]

func _make_trees() -> void:
	var bark := StandardMaterial3D.new()
	var s: Dictionary = world.surfaces.bark
	bark.albedo_texture = s.albedo
	bark.normal_enabled = true
	bark.normal_texture = s.normal
	bark.roughness_texture = s.rough
	bark.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	bark.albedo_color = Color(0.85, 0.8, 0.75)
	var leaf := ShaderMaterial.new()
	leaf.shader = load("res://shaders/leaves.gdshader")
	leaf.set_shader_parameter("leaf_tex", _leaf_texture())
	var meshes: Array[ArrayMesh] = []
	for k in SPECIES.size():
		meshes.append(_tree_mesh(SPECIES[k], 100 + k, bark, leaf))
	var where: Array = [[], [], []]
	var church: Vector2 = Buildings.SITES.church
	for n in 46:
		var side := n % 4
		var t := (_r() - 0.5) * 80
		var x := 0.0
		var z := 0.0
		if side == 0:
			x = KERB_W - 1.5 - _r() * 5; z = t
		elif side == 1:
			x = KERB_E + 1.5 + _r() * 5; z = t
		elif side == 2:
			x = t; z = KERB_S + 2.5 + _r() * 5
		else:
			x = t; z = KERB_N - 1.5 - _r() * 5
		if absf(x - church.x - 2) < 10 and z > 20:
			continue
		var kind := 0 if _r() < 0.5 else (1 if _r() < 0.6 else 2)
		var sc := 0.8 + _r() * 0.45
		var b := Basis(Vector3.UP, _r() * TAU).scaled(Vector3(sc, sc * (0.9 + _r() * 0.2), sc))
		where[kind].append(Transform3D(b, Vector3(x, 0, z)))
	for k in meshes.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[k]
		mm.instance_count = where[k].size()
		for i in where[k].size():
			mm.set_instance_transform(i, where[k][i])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.name = "Trees%d" % k
		world.add_child(mi)


## One kind of tree as a mesh of two surfaces, bark and leaves. The trunk and branches are tapering eight-sided tubes
## with the bark laid round them at its real size; the leaves are clusters of three crossed cards round each branch
## end and through the crown, their normals pointing out from the crown's middle so the crown shades as one soft mass.
func _tree_mesh(sp: Dictionary, seed: int, bark: Material, leaf: Material) -> ArrayMesh:
	_seed = seed
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = sp.h
	var r: float = sp.r
	var ends: Array[Vector3] = []
	# The trunk, leaning a little, in two lengths so it can bend.
	var mid := Vector3((_r() - 0.5) * 0.3, h * 0.55, (_r() - 0.5) * 0.3)
	var top := Vector3((_r() - 0.5) * 0.4, h, (_r() - 0.5) * 0.4)
	_tube(st, Vector3(0, -0.1, 0), mid, r * 1.15, r * 0.85)
	_tube(st, mid, top, r * 0.85, r * 0.55)
	ends.append(top + Vector3(0, sp.crown * 0.5, 0))
	_tube(st, top, ends[0], r * 0.55, r * 0.2)
	# Branches up and out from the upper trunk.
	for b in sp.branches:
		var a: float = TAU * b / float(sp.branches) + _r() * 0.8
		var from := mid.lerp(top, 0.3 + _r() * 0.7)
		var out := Vector3(cos(a), 0.7 + _r() * 0.6, sin(a)).normalized()
		var to: Vector3 = from + out * (sp.reach * (0.7 + _r() * 0.5))
		_tube(st, from, to, r * 0.45, r * 0.12)
		ends.append(to)
		# A twig off each branch.
		var tw := from.lerp(to, 0.6)
		var to2: Vector3 = tw + Vector3(cos(a + 1.0), 0.8, sin(a + 1.0)).normalized() * sp.reach * 0.5
		_tube(st, tw, to2, r * 0.2, r * 0.06)
		ends.append(to2)
	st.generate_tangents()
	var mesh := st.commit()
	mesh.surface_set_material(0, bark)
	# The leaves.
	var lt := SurfaceTool.new()
	lt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var centre := Vector3(0, h + sp.crown * 0.15, 0)
	for c in sp.clusters:
		var at: Vector3
		if c < ends.size():
			at = ends[c]
		else:
			# Through the crown, an ellipsoid round the branch ends.
			var e: Vector3 = ends[c % ends.size()]
			at = e.lerp(centre, _r() * 0.5) + Vector3(_r() - 0.5, (_r() - 0.5) * 0.6, _r() - 0.5) * sp.crown * 0.8
		var size: float = sp.card * (0.75 + _r() * 0.5)
		var yaw := _r() * PI
		for q in 3:
			var ax := Basis(Vector3.UP, yaw + q * PI / 3).rotated(Vector3(1, 0, 0).rotated(Vector3.UP, yaw), (_r() - 0.5) * 0.9)
			_card(lt, at, ax.x * size * 0.5, ax.y * size * 0.5, centre, q)
	lt.commit(mesh)
	mesh.surface_set_material(1, leaf)
	return mesh


## A tapering tube from a to b, radius ra to rb, with the bark's texture at 1 m a tile round it and along it.
func _tube(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float) -> void:
	const SIDES := 8
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3(0.3, 0, 1).normalized()).normalized()
	var fwd := axis.cross(side)
	var length := a.distance_to(b)
	var ring := func(c: Vector3, rad: float, k: int) -> Vector3:
		var t := TAU * k / SIDES
		return c + (side * cos(t) + fwd * sin(t)) * rad
	for k in SIDES:
		var t0 := TAU * k / SIDES
		var t1 := TAU * (k + 1) / SIDES
		var n0 := side * cos(t0) + fwd * sin(t0)
		var n1 := side * cos(t1) + fwd * sin(t1)
		var u0 := float(k) / SIDES * TAU * ra
		var u1 := float(k + 1) / SIDES * TAU * ra
		var p := [ring.call(a, ra, k), ring.call(a, ra, k + 1), ring.call(b, rb, k + 1), ring.call(b, rb, k)]
		var n := [n0, n1, n1, n0]
		var uv := [Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, -length), Vector2(u0, -length)]
		for i in [0, 2, 1, 0, 3, 2]:
			st.set_normal(n[i])
			st.set_uv(uv[i])
			st.add_vertex(p[i])


## One leaf card, a square of side 2|u|, centred on c, its normal pointing from the crown's middle out through it. The
## second UV channel carries how far up the card is (for the wind) and which quarter of the leaf texture it shows.
func _card(st: SurfaceTool, c: Vector3, u: Vector3, v: Vector3, centre: Vector3, q: int) -> void:
	var p := [c - u - v, c + u - v, c + u + v, c - u + v]
	var tile := Vector2(q % 2, (q / 2) % 2) * 0.5
	var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(((p[i] - centre).normalized() + Vector3(0, 0.35, 0)).normalized())
		st.set_uv(tile + uv[i] * 0.5)
		st.add_vertex(p[i])


## The leaves' texture, drawn here at start-up: four tiles of overlapping leaves (each a pointed oval with a darker
## midrib, in a spread of greens), transparent between them.
func _leaf_texture() -> ImageTexture:
	const N := 256
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.28, 0.1, 0.0))
	_seed = 4711
	for tile in 4:
		var ox := (tile % 2) * N / 2
		var oy := (tile / 2) * N / 2
		for n in 70:
			# Leaves thicker towards the middle of the tile, thinning to its edge (the card's edge disappears).
			var a := _r() * TAU
			var d := sqrt(_r()) * 0.42 * N / 2
			var cx := ox + N / 4 + cos(a) * d
			var cy := oy + N / 4 + sin(a) * d
			var ang := _r() * TAU
			var l := 7.0 + _r() * 6.0
			var w := l * (0.38 + _r() * 0.12)
			var g := _r()
			var col := Color(0.16 + g * 0.2, 0.26 + g * 0.22, 0.07 + g * 0.06)
			var ca := cos(ang)
			var sa := sin(ang)
			for yy in range(int(cy - l) - 1, int(cy + l) + 2):
				for xx in range(int(cx - l) - 1, int(cx + l) + 2):
					if xx < ox or yy < oy or xx >= ox + N / 2 or yy >= oy + N / 2:
						continue
					var dx := xx - cx
					var dy := yy - cy
					var along := (dx * ca + dy * sa) / l
					var across := (-dx * sa + dy * ca) / w
					# A pointed oval: narrower towards both tips.
					var half := (1.0 - along * along) * (1.0 - 0.3 * absf(along))
					if absf(along) >= 1.0 or absf(across) >= half:
						continue
					var shade := 0.85 + 0.3 * (1.0 - absf(across) / half) - 0.15 * along
					var c := col * shade
					if absf(across) < 0.08:
						c = col * 0.7
					img.set_pixel(xx, yy, Color(c.r, c.g, c.b, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ props
## Adds one part of a prop (a mesh in a material) where it stands, for drawing with the others like it.
func _put(key: String, mesh: Mesh, mat: Material, t: Transform3D, shadow := true) -> void:
	if not _parts.has(key):
		_parts[key] = [mesh, mat, [], shadow]
	_parts[key][2].append(t)


func _flush() -> void:
	for key in _parts.keys():
		var e: Array = _parts[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = e[0]
		mm.instance_count = e[2].size()
		for i in e[2].size():
			mm.set_instance_transform(i, e[2][i])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = e[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if e[3] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.name = key.replace("/", "_")
		world.add_child(mi)


static func _mat(c: Color, rough := 0.6, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


static func _cyl(r_top: float, r_bottom: float, h: float, sides := 12) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bottom
	c.height = h
	c.radial_segments = sides
	c.rings = 1
	return c


## Points along the four kerbs, every `step` metres from `from` to `to` along each, `inset` metres onto the verge,
## each with the way the kerb faces the road (the yaw that turns +z towards the road).
func _along_kerbs(step: float, inset: float, offset := 0.0) -> Array:
	var out := []
	var church: Vector2 = Buildings.SITES.church
	var z := -38.0 + offset
	while z <= 32.0:
		out.append([Vector3(KERB_W - inset, 0, z), PI / 2])
		out.append([Vector3(KERB_E + inset, 0, z), -PI / 2])
		z += step
	var x := -36.0 + offset
	while x <= 38.0:
		out.append([Vector3(x, 0, KERB_N - inset), 0.0])
		if absf(x - church.x) > 10:
			out.append([Vector3(x, 0, KERB_S + inset), PI])
		x += step
	return out


## Lamp posts along the kerbs: a dark tapering steel column, an arm out over the road and a lamp head whose lens
## glows warm (they come on as the light goes).
func _make_lamps() -> void:
	var steel := _mat(Color(0.16, 0.17, 0.18), 0.45, 0.6)
	var lens := StandardMaterial3D.new()
	lens.albedo_color = Color(1.0, 0.9, 0.7)
	lens.emission_enabled = true
	lens.emission = Color(1.0, 0.78, 0.5)
	lens.emission_energy_multiplier = 3.0
	var column := _cyl(0.06, 0.1, 6.0, 10)
	var base := _cyl(0.16, 0.18, 0.6, 10)
	var arm := _box(0.07, 0.07, 1.3)
	var head := _box(0.32, 0.14, 0.6)
	var glow := _box(0.24, 0.02, 0.48)
	for e in _along_kerbs(17.0, 0.5, 3.0):
		var t := Transform3D(Basis(Vector3.UP, e[1]), e[0])
		_put("lamp/base", base, steel, t * Transform3D(Basis(), Vector3(0, 0.3, 0)))
		_put("lamp/column", column, steel, t * Transform3D(Basis(), Vector3(0, 3.0, 0)))
		_put("lamp/arm", arm, steel, t * Transform3D(Basis(), Vector3(0, 5.95, 0.6)))
		_put("lamp/head", head, steel, t * Transform3D(Basis(Vector3.RIGHT, -0.08), Vector3(0, 5.9, 1.25)))
		_put("lamp/glow", glow, lens, t * Transform3D(Basis(Vector3.RIGHT, -0.08), Vector3(0, 5.82, 1.25)), false)


## Cars parked along the kerbs of the street on the north and south sides of the block, and the outer streets past
## the verges: a body, a cabin with glass all round, four wheels with hubs, lights front and back. A few body shapes
## and paints.
const PAINTS := [Color(0.55, 0.06, 0.05), Color(0.08, 0.12, 0.25), Color(0.75, 0.76, 0.76), Color(0.1, 0.1, 0.1),
	Color(0.32, 0.35, 0.36), Color(0.85, 0.84, 0.8), Color(0.12, 0.26, 0.18), Color(0.55, 0.45, 0.3)]

func _make_cars() -> void:
	var paints: Array[StandardMaterial3D] = []
	for c in PAINTS:
		var m := _mat(c, 0.25, 0.55)
		m.clearcoat_enabled = true
		m.clearcoat = 0.8
		paints.append(m)
	var glass := _mat(Color(0.05, 0.07, 0.08), 0.05, 0.3)
	var tyre := _mat(Color(0.04, 0.04, 0.04), 0.9)
	var hub := _mat(Color(0.6, 0.6, 0.62), 0.35, 0.8)
	var trim := _mat(Color(0.06, 0.06, 0.06), 0.7)
	var front := _mat(Color(0.95, 0.95, 0.9), 0.2)
	var rear := _mat(Color(0.5, 0.03, 0.02), 0.3)
	var wheel := _cyl(0.32, 0.32, 0.22, 14)
	var hubm := _cyl(0.17, 0.17, 0.24, 10)
	# [length, width, body height, cabin length, cabin height, cabin set back]: a hatchback, a saloon, an estate, a van.
	var shapes := [[3.9, 1.72, 0.62, 2.1, 0.55, 0.25], [4.6, 1.8, 0.6, 2.3, 0.52, 0.1], [4.7, 1.82, 0.62, 2.9, 0.55, 0.45],
		[4.9, 1.95, 0.95, 3.4, 0.75, 0.6]]
	var spots := []
	# The north street inside the verge (clear of the lots), the south one either side of the church, and the outer
	# streets past the west and east verges.
	for x in [-32.0, -24.0, -11.0, -3.5, 13.0, 27.0, 34.0]:
		spots.append([Vector3(x, 0, KERB_N + 1.15), 0.0])
	for x in [-30.0, -22.0, 20.0, 30.0]:
		spots.append([Vector3(x, 0, KERB_S - 1.15), PI])
	for z in [-30.0, -12.0, 6.0, 22.0]:
		spots.append([Vector3(KERB_W - 15.2, 0, z), PI / 2])
		spots.append([Vector3(KERB_E + 8.2, 0, z + 5.0), -PI / 2])
	_seed = 2024
	for e in spots:
		if _r() < 0.15:
			continue
		var sh: Array = shapes[int(_r() * (shapes.size() - 0.01)) if _r() < 0.85 else 3]
		var L: float = sh[0] * (0.97 + _r() * 0.06)
		var W: float = sh[1]
		var bh: float = sh[2]
		var paint := paints[int(_r() * (paints.size() - 0.01))]
		var t := Transform3D(Basis(Vector3.UP, e[1] + (_r() - 0.5) * 0.06), e[0] + Vector3(0, 0, (_r() - 0.5) * 0.3))
		# Along local x: the car's length; z across it.
		var body_y := 0.3 + bh / 2
		_put("car/body", _box(1, 1, 1), paint, t * Transform3D(Basis.from_scale(Vector3(L, bh, W)), Vector3(0, body_y, 0)))
		# The cabin: glass, with a painted roof on top and pillars of paint at its corners.
		var cl: float = sh[3]
		var ch: float = sh[4]
		var cx: float = -float(sh[5]) * 0.5
		var cy := 0.3 + bh + ch / 2
		_put("car/glass", _box(1, 1, 1), glass, t * Transform3D(Basis.from_scale(Vector3(cl, ch, W * 0.86)), Vector3(cx, cy, 0)))
		_put("car/body", _box(1, 1, 1), paint, t * Transform3D(Basis.from_scale(Vector3(cl * 0.92, 0.07, W * 0.88)), Vector3(cx, cy + ch / 2, 0)))
		for sx in [-1, 1]:
			for sz in [-1, 1]:
				_put("car/body", _box(1, 1, 1), paint, t * Transform3D(Basis.from_scale(Vector3(0.1, ch, 0.08)), Vector3(cx + sx * (cl / 2 - 0.05), cy, sz * (W * 0.43 - 0.04))))
				# Wheels and hubs, in arches at the four corners.
				var wp := Vector3(sx * (L / 2 - 0.75), 0.32, sz * (W / 2 - 0.08))
				_put("car/tyre", wheel, tyre, t * Transform3D(Basis(Vector3.RIGHT, PI / 2), wp))
				_put("car/hub", hubm, hub, t * Transform3D(Basis(Vector3.RIGHT, PI / 2), wp))
				# Lights: white at the front (+x), red at the back.
				_put("car/front" if sx > 0 else "car/rear", _box(0.04, 0.12, 0.32), front if sx > 0 else rear,
					t * Transform3D(Basis(), Vector3(sx * L / 2, body_y + bh * 0.2, sz * (W / 2 - 0.3))), false)
		# Bumpers and the sill, in black trim.
		for sx in [-1, 1]:
			_put("car/trim", _box(0.12, 0.18, W * 1.01), trim, t * Transform3D(Basis(), Vector3(sx * (L / 2 + 0.02), 0.42, 0)))
		_put("car/trim", _box(L * 0.7, 0.1, W * 1.01), trim, t * Transform3D(Basis(), Vector3(0, 0.33, 0)))


## Bins and benches by some of the lamp posts, a bus stop on the north side and bollards where the north street meets
## the west and east ones.
func _make_furniture() -> void:
	var dark := _mat(Color(0.12, 0.14, 0.13), 0.5, 0.4)
	var bin_green := _mat(Color(0.12, 0.22, 0.16), 0.55, 0.2)
	var slats := StandardMaterial3D.new()
	var w: Dictionary = world.surfaces.wood
	slats.albedo_texture = w.albedo
	slats.roughness = 0.75
	slats.uv1_triplanar = true
	slats.uv1_world_triplanar = true
	slats.uv1_scale = Vector3.ONE / float(w.metres)
	var glass := _mat(Color(0.7, 0.78, 0.8, 0.25), 0.05)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var pale := _mat(Color(0.85, 0.85, 0.82), 0.6)
	var bin := _cyl(0.28, 0.24, 0.95, 12)
	var lid := _cyl(0.3, 0.3, 0.06, 12)
	var k := 0
	for e in _along_kerbs(17.0, 0.6, 3.0):
		var t := Transform3D(Basis(Vector3.UP, e[1]), e[0])
		k += 1
		if k % 3 == 0:
			_put("bin/body", bin, bin_green, t * Transform3D(Basis(), Vector3(0.9, 0.475, 0.1)))
			_put("bin/lid", lid, dark, t * Transform3D(Basis(), Vector3(0.9, 0.98, 0.1)))
		elif k % 3 == 1:
			# A bench facing the road, a little back from the kerb.
			var b := t * Transform3D(Basis(), Vector3(-2.2, 0, -0.6))
			for s in 3:
				_put("bench/slat", _box(1.8, 0.04, 0.12), slats, b * Transform3D(Basis(), Vector3(0, 0.45, -0.18 + s * 0.15)))
			for s in 2:
				_put("bench/slat", _box(1.8, 0.12, 0.04), slats, b * Transform3D(Basis(Vector3.RIGHT, -0.2), Vector3(0, 0.68 + s * 0.16, -0.27)))
			for sx in [-0.75, 0.75]:
				_put("bench/leg", _box(0.06, 0.45, 0.5), dark, b * Transform3D(Basis(), Vector3(sx, 0.225, -0.05)))
	# The bus stop: a shelter of four posts, a roof, a glass back and sides, a bench, and a pole with a blank sign.
	var bs := Transform3D(Basis(), Vector3(-17.0, 0, KERB_N - 1.6))
	for p in [Vector3(-1.5, 1.2, -0.7), Vector3(1.5, 1.2, -0.7), Vector3(-1.5, 1.2, 0.5), Vector3(1.5, 1.2, 0.5)]:
		_put("stop/post", _box(0.07, 2.4, 0.07), dark, bs * Transform3D(Basis(), p))
	_put("stop/roof", _box(3.3, 0.08, 1.5), dark, bs * Transform3D(Basis(), Vector3(0, 2.44, -0.1)))
	_put("stop/glass", _box(3.0, 2.0, 0.02), glass, bs * Transform3D(Basis(), Vector3(0, 1.2, -0.7)), false)
	for sx in [-1.5, 1.5]:
		_put("stop/glass", _box(0.02, 2.0, 1.1), glass, bs * Transform3D(Basis(), Vector3(sx, 1.2, -0.12)), false)
	_put("stop/seat", _box(2.0, 0.05, 0.35), dark, bs * Transform3D(Basis(), Vector3(0, 0.5, -0.45)))
	_put("stop/sign_pole", _cyl(0.04, 0.04, 2.8, 8), dark, bs * Transform3D(Basis(), Vector3(2.2, 1.4, 0.55)))
	_put("stop/sign", _cyl(0.25, 0.25, 0.04, 16), pale, bs * Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(2.2, 2.6, 0.55)))
	# Bollards across the corners of the north street.
	var bollard := _cyl(0.1, 0.11, 0.9, 10)
	var band := _cyl(0.112, 0.112, 0.06, 10)
	for c in [Vector3(KERB_W + 1.0, 0, KERB_N + 0.6), Vector3(KERB_E - 1.0, 0, KERB_N + 0.6)]:
		for n in 4:
			var at: Vector3 = c + Vector3(0, 0, n * 1.4)
			_put("bollard/post", bollard, dark, Transform3D(Basis(), at + Vector3(0, 0.45, 0)))
			_put("bollard/band", band, pale, Transform3D(Basis(), at + Vector3(0, 0.75, 0)), false)
