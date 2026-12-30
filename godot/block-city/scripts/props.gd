class_name StreetProps
extends Node3D
## The street furniture round the block: lamp posts, benches, litter bins, bollards, a bus stop, road signs and parked
## cars. Each kind is modelled once from simple solids (tubes, boxes, a lofted car body) and every copy of it is an
## instance in one MultiMesh per kind and material, so the whole street adds a couple of dozen draw calls.
##
## They are scenery, not pieces: they don't break. Each has a static collision box, so rubble and chunks land on a
## bench or roll against a car instead of passing through it. Laid again for every map (furnish()), leaving out
## anything that would stand in a building's footprint, on a basement pit, or on top of a power pole or hydrant.

var mats := {}
var _bodies: StaticBody3D
var _nodes: Array = []
var models := {}      # kind -> {mat name: ArrayMesh}


func setup(world_mats: Dictionary) -> void:
	_make_materials(world_mats)
	models.lamp = _lamp()
	models.bench = _bench()
	models.bin = _bin()
	models.bollard = _bollard()
	models.sign = _sign()
	models.shelter = _shelter()
	models.car = _car()
	models.planter = _planter()
	models.cabinet = _cabinet()
	models.rack = _rack()


# ------------------------------------------------------------------ materials
func _make_materials(world_mats: Dictionary) -> void:
	var paint := func(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metal
		m.vertex_color_use_as_albedo = false
		return m
	# Painted cast iron and steel street furniture: dark green-black, worn a little glossy.
	mats.iron = paint.call(Color8(0x1f, 0x26, 0x22), 0.55, 0.35)
	mats.galv = paint.call(Color8(0x8e, 0x92, 0x92), 0.45, 0.75)
	mats.bin = paint.call(Color8(0x22, 0x33, 0x29), 0.6, 0.2)
	mats.rubber = paint.call(Color8(0x16, 0x16, 0x17), 0.85)
	mats.hub = paint.call(Color8(0x9a, 0x9c, 0x9e), 0.35, 0.9)
	mats.white = paint.call(Color8(0xe6, 0xe4, 0xdc), 0.5)
	mats.sign_face = paint.call(Color8(0x1d, 0x4f, 0x9c), 0.45)
	mats.sign_red = paint.call(Color8(0xb4, 0x22, 0x1c), 0.45)
	mats.wood = world_mats.get("wood")
	# The lamp heads' diffusers: off in the late afternoon, a faint warm glow.
	var lens := StandardMaterial3D.new()
	lens.albedo_color = Color8(0xf0, 0xe6, 0xd0)
	lens.emission_enabled = true
	lens.emission = Color8(0xff, 0xd9, 0xa0)
	lens.emission_energy_multiplier = 0.25
	lens.roughness = 0.3
	mats.lens = lens
	# Car paint: a clear coat over a coloured base, so the cars catch the low sun and the sky. The colour is per car
	# (instance colour).
	var car := StandardMaterial3D.new()
	car.vertex_color_use_as_albedo = true
	car.albedo_color = Color.WHITE
	car.metallic = 0.45
	car.roughness = 0.35
	car.clearcoat_enabled = true
	car.clearcoat = 0.8
	car.clearcoat_roughness = 0.15
	mats.car = car
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color8(0x16, 0x1c, 0x22)
	glass.metallic = 0.6
	glass.roughness = 0.06
	glass.clearcoat_enabled = true
	mats.glass = glass
	var shelter_glass := StandardMaterial3D.new()
	shelter_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shelter_glass.albedo_color = Color(0.75, 0.82, 0.85, 0.22)
	shelter_glass.roughness = 0.05
	shelter_glass.metallic = 0.2
	mats.clear = shelter_glass
	var lights := StandardMaterial3D.new()
	lights.albedo_color = Color8(0x8a, 0x16, 0x12)
	lights.emission_enabled = true
	lights.emission = Color8(0x70, 0x08, 0x06)
	lights.emission_energy_multiplier = 0.4
	lights.roughness = 0.25
	mats.tail = lights
	# A planter's clipped shrubs, and the cast concrete of planters and kerbside cabinets' plinths.
	mats.shrub = paint.call(Color8(0x3d, 0x55, 0x2a), 0.85)
	mats.cast = paint.call(Color8(0xa8, 0xa3, 0x98), 0.8)
	mats.cabinet = paint.call(Color8(0x4e, 0x5a, 0x50), 0.55, 0.3)


# ------------------------------------------------------------------ building blocks
class Kit:
	var tools := {}   # mat name -> SurfaceTool

	func st(mat: String) -> SurfaceTool:
		if not tools.has(mat):
			var s := SurfaceTool.new()
			s.begin(Mesh.PRIMITIVE_TRIANGLES)
			s.set_smooth_group(-1)
			tools[mat] = s
		return tools[mat]

	func tri(mat: String, a: Vector3, b: Vector3, c: Vector3, n: Vector3, col := Color.WHITE) -> void:
		MeshUtil.tri(st(mat), [a, b, c], [n, n, n], [], [col, col, col])

	## A flat four-cornered face. Its normal is n, or with none, the side facing away from the model's middle
	## (centre).
	func quad(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n := Vector3.ZERO, centre := Vector3(0, 1, 0)) -> void:
		if n == Vector3.ZERO:
			n = (b - a).cross(c - a).normalized()
			if n.dot((a + b + c + d) * 0.25 - centre) < 0.0:
				n = -n
		tri(mat, a, b, c, n)
		tri(mat, a, c, d, n)

	## An axis-aligned box from its centre and size, turned by basis bs about the model origin.
	func box(mat: String, c: Vector3, size: Vector3, bs := Basis.IDENTITY) -> void:
		var h := size * 0.5
		var p := func(x: float, y: float, z: float) -> Vector3: return bs * (c + Vector3(x * h.x, y * h.y, z * h.z))
		var f := [
			[[1, -1, -1], [1, 1, -1], [1, 1, 1], [1, -1, 1]],
			[[-1, -1, 1], [-1, 1, 1], [-1, 1, -1], [-1, -1, -1]],
			[[-1, 1, -1], [-1, 1, 1], [1, 1, 1], [1, 1, -1]],
			[[-1, -1, 1], [-1, -1, -1], [1, -1, -1], [1, -1, 1]],
			[[-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1]],
			[[1, -1, -1], [-1, -1, -1], [-1, 1, -1], [1, 1, -1]],
		]
		var axes := [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
		for i in f.size():
			var v: Array = f[i].map(func(e): return p.call(e[0], e[1], e[2]))
			quad(mat, v[0], v[1], v[2], v[3], bs * axes[i])

	## A round tube from a to b, radius r0 at a and r1 at b, smooth sided, capped at both ends.
	func tube(mat: String, a: Vector3, b: Vector3, r0: float, r1: float, sides := 12, caps := true) -> void:
		var d := (b - a).normalized()
		var u := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
		var w := d.cross(u).normalized()
		var s := st(mat)
		for k in sides:
			var a0 := TAU * k / sides
			var a1 := TAU * (k + 1) / sides
			var n0 := u * cos(a0) + w * sin(a0)
			var n1 := u * cos(a1) + w * sin(a1)
			# Side normals lean out a little where the tube tapers.
			MeshUtil.tri(s, [a + n0 * r0, b + n0 * r1, b + n1 * r1], [n0, n0, n1])
			MeshUtil.tri(s, [a + n0 * r0, b + n1 * r1, a + n1 * r0], [n0, n1, n1])
			if caps:
				tri(mat, b, b + n1 * r1, b + n0 * r1, d)
				tri(mat, a, a + n0 * r0, a + n1 * r0, -d)

	func commit() -> Dictionary:
		var out := {}
		for m in tools.keys():
			out[m] = tools[m].commit()
		return out


# ------------------------------------------------------------------ the models (y up, front towards +z)
## A cast concrete planter, a long trough with a chamfered rim, holding a row of clipped shrubs.
func _planter() -> Dictionary:
	var k := Kit.new()
	k.box("cast", Vector3(0, 0.25, 0), Vector3(1.8, 0.5, 0.7))
	k.box("cast", Vector3(0, 0.52, 0), Vector3(1.9, 0.06, 0.8))
	var r := RandomNumberGenerator.new()
	r.seed = 3101
	for n in 9:
		var x := -0.7 + n * 0.175
		var hgt := 0.35 + r.randf() * 0.25
		k.box("shrub", Vector3(x, 0.55 + hgt / 2, (r.randf() - 0.5) * 0.15), Vector3(0.28 + r.randf() * 0.12, hgt, 0.42 + r.randf() * 0.12))
	return k.commit()


## A kerbside utility cabinet: a steel box on a concrete plinth, its doors outlined, a vent louvre under the lid.
func _cabinet() -> Dictionary:
	var k := Kit.new()
	k.box("cast", Vector3(0, 0.06, 0), Vector3(1.0, 0.12, 0.5))
	k.box("cabinet", Vector3(0, 0.72, 0), Vector3(0.9, 1.2, 0.4))
	k.box("cabinet", Vector3(0, 1.36, 0), Vector3(0.96, 0.06, 0.46))
	k.box("rubber", Vector3(0, 0.72, 0.201), Vector3(0.012, 1.1, 0.01))
	for y in 4:
		k.box("rubber", Vector3(0, 1.12 + y * 0.045, 0.202), Vector3(0.6, 0.015, 0.01))
	return k.commit()


## A bicycle rack: three galvanised hoops set in the paving.
func _rack() -> Dictionary:
	var k := Kit.new()
	for n in 3:
		var x := -0.8 + n * 0.8
		k.tube("galv", Vector3(x, 0, -0.35), Vector3(x, 0.8, -0.35), 0.025, 0.025, 8)
		k.tube("galv", Vector3(x, 0, 0.35), Vector3(x, 0.8, 0.35), 0.025, 0.025, 8)
		k.tube("galv", Vector3(x, 0.8, -0.37), Vector3(x, 0.8, 0.37), 0.025, 0.025, 8)
	return k.commit()



## A lamp post: a tapered steel column on a plinth, a gently bent arm and a flat lantern head.
func _lamp() -> Dictionary:
	var k := Kit.new()
	k.tube("iron", Vector3(0, 0, 0), Vector3(0, 0.5, 0), 0.13, 0.11, 14)
	k.tube("iron", Vector3(0, 0.5, 0), Vector3(0, 6.2, 0), 0.075, 0.05, 12)
	k.tube("iron", Vector3(0, 0.48, 0), Vector3(0, 0.56, 0), 0.12, 0.12, 14)
	# The arm, in four straight lengths curving out over the road.
	var pts := [Vector3(0, 6.1, 0), Vector3(0, 6.45, 0.18), Vector3(0, 6.6, 0.55), Vector3(0, 6.62, 1.25)]
	for i in 3:
		k.tube("iron", pts[i], pts[i + 1], 0.045, 0.04, 10)
	k.box("iron", Vector3(0, 6.6, 1.45), Vector3(0.34, 0.12, 0.62))
	k.box("lens", Vector3(0, 6.53, 1.45), Vector3(0.28, 0.03, 0.5))
	return k.commit()


## A park bench: two cast iron ends, three seat slats and two back slats of timber.
func _bench() -> Dictionary:
	var k := Kit.new()
	for x in [-0.78, 0.78]:
		k.box("iron", Vector3(x, 0.22, 0.18), Vector3(0.06, 0.44, 0.06))
		k.box("iron", Vector3(x, 0.22, -0.2), Vector3(0.06, 0.44, 0.06))
		k.box("iron", Vector3(x, 0.44, 0.0), Vector3(0.06, 0.05, 0.5))
		k.box("iron", Vector3(x, 0.7, -0.24), Vector3(0.06, 0.55, 0.05), Basis(Vector3.RIGHT, -0.18))
		k.box("iron", Vector3(x, 0.62, 0.12), Vector3(0.06, 0.04, 0.32))
	for z in [0.16, 0.02, -0.12]:
		k.box("wood", Vector3(0, 0.48, z), Vector3(1.8, 0.035, 0.11))
	for y in [0.66, 0.84]:
		k.box("wood", Vector3(0, y, -0.25 - (y - 0.5) * 0.15), Vector3(1.8, 0.1, 0.03), Basis(Vector3.RIGHT, -0.18))
	return k.commit()


## A litter bin: a round drum with a rim and a domed lid, on a short post.
func _bin() -> Dictionary:
	var k := Kit.new()
	k.tube("bin", Vector3(0, 0.12, 0), Vector3(0, 0.9, 0), 0.25, 0.27, 16)
	k.tube("bin", Vector3(0, 0.88, 0), Vector3(0, 0.95, 0), 0.29, 0.29, 16)
	k.tube("bin", Vector3(0, 0.95, 0), Vector3(0, 1.02, 0), 0.27, 0.16, 16)
	k.tube("iron", Vector3(0, 0, 0), Vector3(0, 0.12, 0), 0.06, 0.06, 8)
	k.box("rubber", Vector3(0, 0.84, 0.26), Vector3(0.22, 0.06, 0.04))
	return k.commit()


## A bollard: a short black post with a rounded cap and a white reflective band.
func _bollard() -> Dictionary:
	var k := Kit.new()
	k.tube("iron", Vector3(0, 0, 0), Vector3(0, 0.82, 0), 0.08, 0.075, 12)
	k.tube("white", Vector3(0, 0.66, 0), Vector3(0, 0.72, 0), 0.081, 0.081, 12, false)
	k.tube("iron", Vector3(0, 0.82, 0), Vector3(0, 0.9, 0), 0.075, 0.03, 12)
	return k.commit()


## A road sign: a galvanised post with a round sign (blue with a white arrow) near the top.
func _sign() -> Dictionary:
	var k := Kit.new()
	k.tube("galv", Vector3(0, 0, 0), Vector3(0, 2.75, 0), 0.035, 0.035, 8)
	var c := Vector3(0, 2.35, 0.05)
	for n in 16:
		var a0 := TAU * n / 16
		var a1 := TAU * (n + 1) / 16
		k.tri("sign_face", c + Vector3(0, 0, 0.02), c + Vector3(cos(a0), sin(a0), 0) * 0.32 + Vector3(0, 0, 0.02), c + Vector3(cos(a1), sin(a1), 0) * 0.32 + Vector3(0, 0, 0.02), Vector3.BACK)
		k.tri("galv", c, c + Vector3(cos(a1), sin(a1), 0) * 0.32, c + Vector3(cos(a0), sin(a0), 0) * 0.32, Vector3.FORWARD)
		k.quad("galv", c + Vector3(cos(a0), sin(a0), 0) * 0.32, c + Vector3(cos(a0), sin(a0), 0) * 0.32 + Vector3(0, 0, 0.02),
			c + Vector3(cos(a1), sin(a1), 0) * 0.32 + Vector3(0, 0, 0.02), c + Vector3(cos(a1), sin(a1), 0) * 0.32,
			Vector3(cos((a0 + a1) / 2), sin((a0 + a1) / 2), 0))
	# The arrow, a hair proud of the face.
	var z := 0.045
	k.quad("white", c + Vector3(-0.05, -0.18, z), c + Vector3(0.05, -0.18, z), c + Vector3(0.05, 0.06, z), c + Vector3(-0.05, 0.06, z), Vector3.BACK)
	k.tri("white", c + Vector3(-0.15, 0.04, z), c + Vector3(0.15, 0.04, z), c + Vector3(0, 0.2, z), Vector3.BACK)
	return k.commit()


## A bus shelter: four posts, a back of clear panels, a flat roof and a bench along the back.
func _shelter() -> Dictionary:
	var k := Kit.new()
	for x in [-1.6, 1.6]:
		for z in [-0.65, 0.65]:
			k.box("galv", Vector3(x, 1.2, z), Vector3(0.07, 2.4, 0.07))
	k.box("galv", Vector3(0, 2.45, 0), Vector3(3.5, 0.1, 1.6))
	k.box("clear", Vector3(0, 1.25, -0.65), Vector3(3.2, 2.1, 0.02))
	k.box("clear", Vector3(-1.6, 1.25, 0), Vector3(0.02, 2.1, 1.25))
	k.box("iron", Vector3(0, 0.45, -0.45), Vector3(2.6, 0.05, 0.32))
	k.box("iron", Vector3(-1.2, 0.22, -0.45), Vector3(0.05, 0.44, 0.05))
	k.box("iron", Vector3(1.2, 0.22, -0.45), Vector3(0.05, 0.44, 0.05))
	return k.commit()


## A small family car, about 4.3 m long: a lofted body (rounded in plan and section), a glass cabin, four wheels and
## tail lights. Front towards +x. The body's vertex colour is white; each car's paint is its instance colour.
func _car() -> Dictionary:
	var k := Kit.new()
	const L := 4.3
	const W := 1.78
	# Stations along the car: x, body bottom, body top (belt line), half width, cabin bottom/top half width and height
	# (0 where there is no cabin).
	var st := [
		[-2.15, 0.32, 0.72, 0.78], [-2.08, 0.26, 0.86, 0.85], [-1.85, 0.24, 0.92, 0.88], [-1.2, 0.24, 0.94, 0.89],
		[0.0, 0.24, 0.94, 0.89], [1.1, 0.24, 0.9, 0.89], [1.75, 0.25, 0.82, 0.87], [2.05, 0.28, 0.68, 0.82],
		[2.15, 0.34, 0.56, 0.74],
	]
	var ring := func(s: Array) -> Array:
		# A rounded section: bottom, sides that bulge, top shoulders.
		var x: float = s[0]
		var b: float = s[1]
		var t: float = s[2]
		var hw: float = s[3]
		var pts := []
		var prof := [[-0.92, 0.0], [-1.0, 0.18], [-1.0, 0.55], [-0.96, 0.85], [-0.8, 1.0], [0.8, 1.0], [0.96, 0.85], [1.0, 0.55], [1.0, 0.18], [0.92, 0.0]]
		for p in prof:
			pts.append(Vector3(x, b + (t - b) * p[1], p[0] * hw))
		return pts
	var rings: Array = st.map(ring)
	for i in rings.size() - 1:
		var a: Array = rings[i]
		var b: Array = rings[i + 1]
		for j in a.size() - 1:
			_smooth_quad(k, "car", a[j], b[j], b[j + 1], a[j + 1], Vector3(0, -1, 0))
	# The ends and the bottom.
	for r in [rings[0], rings[-1]]:
		var c := Vector3.ZERO
		for p in r:
			c += p
		c /= r.size()
		var flip: bool = r == rings[0]
		for j in r.size() - 1:
			if flip:
				k.tri("car", c, r[j + 1], r[j], Vector3(-1, 0, 0))
			else:
				k.tri("car", c, r[j], r[j + 1], Vector3(1, 0, 0))
	k.quad("rubber", rings[0][0], rings[-1][0], rings[-1][-1], rings[0][-1], Vector3.DOWN)
	# The cabin: a glass house on the belt line, its roof painted, with a raked windscreen and rear window.
	var belt := 0.93
	var roof := 1.46
	var cab := [[-1.55, belt, 0.84], [-1.05, roof, 0.68], [0.45, roof, 0.68], [1.25, belt, 0.84]]
	var lo_r := [Vector3(cab[0][0], belt, -0.84), Vector3(cab[3][0], belt, -0.84), Vector3(cab[3][0], belt, 0.84), Vector3(cab[0][0], belt, 0.84)]
	var hi_r := [Vector3(cab[1][0], roof, -0.68), Vector3(cab[2][0], roof, -0.68), Vector3(cab[2][0], roof, 0.68), Vector3(cab[1][0], roof, 0.68)]
	# Windscreen and rear window.
	k.quad("glass", lo_r[1], lo_r[2], hi_r[2], hi_r[1], Vector3.ZERO, Vector3(0, 0.9, 0))
	k.quad("glass", lo_r[3], lo_r[0], hi_r[0], hi_r[3], Vector3.ZERO, Vector3(0, 0.9, 0))
	# Side windows, with a painted pillar between front and back.
	k.quad("glass", lo_r[0], lo_r[1], hi_r[1], hi_r[0], Vector3.ZERO, Vector3(0, 0.9, 0))
	k.quad("glass", lo_r[2], lo_r[3], hi_r[3], hi_r[2], Vector3.ZERO, Vector3(0, 0.9, 0))
	k.box("car", Vector3(-0.2, (belt + roof) / 2, 0.0), Vector3(0.09, roof - belt, 1.58))
	# The roof, slightly domed.
	k.box("car", Vector3((cab[1][0] + cab[2][0]) / 2, roof + 0.02, 0), Vector3(cab[2][0] - cab[1][0] + 0.06, 0.05, 1.4))
	# Wheels and their arches' shadows.
	for x in [-1.35, 1.32]:
		for z in [-0.78, 0.78]:
			k.tube("rubber", Vector3(x, 0.31, z - 0.11 * signf(z)), Vector3(x, 0.31, z + 0.1 * signf(z)), 0.31, 0.31, 18)
			k.tube("hub", Vector3(x, 0.31, z + 0.1 * signf(z)), Vector3(x, 0.31, z + 0.115 * signf(z)), 0.2, 0.18, 14)
	# Lights: tail lights and headlamps.
	for z in [-0.62, 0.62]:
		k.box("tail", Vector3(-2.14, 0.76, z), Vector3(0.04, 0.1, 0.3))
		k.box("lens", Vector3(2.12, 0.6, z), Vector3(0.05, 0.1, 0.32))
	k.box("rubber", Vector3(2.16, 0.36, 0), Vector3(0.06, 0.14, 1.5))
	k.box("rubber", Vector3(-2.16, 0.36, 0), Vector3(0.06, 0.14, 1.5))
	return k.commit()


func _smooth_quad(k: Kit, mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, _hint: Vector3) -> void:
	# Normals per corner from the section's own outward direction (from the car's long axis), so the body shades
	# smoothly round its curves.
	var s := k.st(mat)
	var nrm := func(p: Vector3) -> Vector3:
		return Vector3(0, p.y - 0.6, p.z).normalized()
	for t in [[a, b, c], [a, c, d]]:
		var ns: Array = t.map(func(p): return nrm.call(p))
		MeshUtil.tri(s, t, ns)


# ------------------------------------------------------------------ laying out the street
## Every candidate spot round the block: [kind, x, z, yaw]. The verges run round the outside of the block (the trees
## stand on them); the outer road beyond them, the pavement edge and the square get the rest.
static func spots() -> Array:
	var out: Array = []
	# Lamp posts along the inside edge of each verge, arms over the road towards the block.
	for z in range(-36, 37, 18):
		out.append(["lamp", -38.6, float(z), PI / 2])
		out.append(["lamp", 41.6, float(z) + 9.0, -PI / 2])
	for x in range(-30, 31, 18):
		out.append(["lamp", float(x) + 4.0, 34.6, PI])
		out.append(["lamp", float(x), -40.6, 0.0])
	# Benches on the verges facing the block, with a bin beside each.
	for b in [[-40.2, -22.0, PI / 2], [-40.2, 8.0, PI / 2], [43.2, -14.0, -PI / 2], [43.2, 18.0, -PI / 2], [-14.0, -42.2, 0.0], [20.0, -42.2, 0.0]]:
		out.append(["bench", b[0], b[1], b[2]])
		var side := Vector3(1.4, 0, 0).rotated(Vector3.UP, b[2])
		out.append(["bin", b[0] + side.x, b[1] + side.z, 0.0])
	# Benches and bins on the square, and bollards along its edge on the road side.
	for b in [[-8.5, 4.0, PI / 2], [-8.5, 10.0, PI / 2], [2.0, 15.4, PI], [-3.0, -3.4, 0.0]]:
		out.append(["bench", b[0], b[1], b[2]])
	for b in [[-8.7, 7.0], [-0.6, 15.6], [-6.0, -3.3]]:
		out.append(["bin", b[0], b[1], 0.0])
	for x in range(-10, 14, 2):
		out.append(["bollard", float(x) + 0.5, -4.6, 0.0])
	# Road signs at the corners of the square, a bus stop on the south verge.
	for s in [[-10.6, -4.4, 0.0], [14.6, -4.6, PI / 2], [-10.6, 16.6, PI], [14.6, 16.6, -PI / 2]]:
		out.append(["sign", s[0], s[1], s[2]])
	out.append(["shelter", 4.0, -42.0, 0.0])
	# Planters along the square's open sides, a bicycle rack by the benches, and utility cabinets on the verges by
	# the corners.
	for p in [[-9.4, 1.0, PI / 2], [-9.4, 13.0, PI / 2], [6.0, 16.2, 0.0], [-2.5, 16.2, 0.0], [8.0, -3.6, 0.0]]:
		out.append(["planter", p[0], p[1], p[2]])
	for p in [[-6.0, 12.5, PI / 2], [11.0, 5.0, PI / 2]]:
		out.append(["rack", p[0], p[1], p[2]])
	for p in [[-39.6, -31.0, PI / 2], [42.6, 30.0, -PI / 2], [-30.0, 35.4, PI], [30.0, -41.6, 0.0]]:
		out.append(["cabinet", p[0], p[1], p[2]])
	# Cars parked along the outer roads, nose to tail with gaps, both sides of the block.
	var cx := [-31.0, -24.5, -12.0, -5.5, 9.0, 15.5, 27.0]
	for i in cx.size():
		out.append(["car", cx[i], -37.6 if i % 2 == 0 else -37.4, 0.0 if i % 3 else PI])
	var cz := [-26.0, -19.5, -4.0, 9.0, 22.0]
	for i in cz.size():
		out.append(["car", 39.2, cz[i], PI / 2 if i % 2 else -PI / 2])
	return out


## Half the footprint of each kind (x along its own width, z its depth) and its height, for its collision box and for
## keeping it out of buildings.
const SIZES := {
	"lamp": Vector3(0.15, 6.6, 0.15), "bench": Vector3(0.9, 0.45, 0.3), "bin": Vector3(0.3, 0.5, 0.3),
	"bollard": Vector3(0.08, 0.45, 0.08), "sign": Vector3(0.05, 1.4, 0.05), "shelter": Vector3(1.7, 1.25, 0.8),
	"car": Vector3(2.15, 0.72, 0.9), "planter": Vector3(0.95, 0.5, 0.4), "cabinet": Vector3(0.5, 0.7, 0.25),
	"rack": Vector3(0.85, 0.4, 0.38),
}
const CAR_PAINT := [Color8(0x2b, 0x3a, 0x55), Color8(0x8c, 0x8f, 0x91), Color8(0x6e, 0x1d, 0x1a), Color8(0xe4, 0xe2, 0xdc),
	Color8(0x1c, 0x1d, 0x1f), Color8(0x3e, 0x4f, 0x3b), Color8(0xb7, 0xb3, 0xa6)]


## Lays the street furniture out for a map: everything from spots() that doesn't stand in `keep_out` (Rect2s: the
## buildings' footprints with a margin, pits) or within a metre and a half of `points` (Vector2s: poles, hydrants).
## Returns how many were placed.
func furnish(keep_out: Array, points: Array) -> int:
	for n in _nodes:
		n.queue_free()
	_nodes.clear()
	if _bodies:
		_bodies.queue_free()
	_bodies = StaticBody3D.new()
	add_child(_bodies)
	var by_kind := {}
	for s in spots():
		var kind: String = s[0]
		var at := Vector2(s[1], s[2])
		var half: Vector3 = SIZES[kind]
		var r := maxf(half.x, half.z)
		var foot := Rect2(at - Vector2(r, r), Vector2(r, r) * 2)
		var blocked := false
		for k in keep_out:
			if (k as Rect2).intersects(foot):
				blocked = true
				break
		if not blocked:
			for p in points:
				if (p as Vector2).distance_to(at) < r + 1.0:
					blocked = true
					break
		if blocked:
			continue
		if not by_kind.has(kind):
			by_kind[kind] = []
		by_kind[kind].append(s)
	var placed := 0
	for kind in by_kind.keys():
		var list: Array = by_kind[kind]
		placed += list.size()
		var parts: Dictionary = models[kind]
		for m in parts.keys():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = parts[m]
			mm.instance_count = list.size()
			for i in list.size():
				var e: Array = list[i]
				mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, e[3]), Vector3(e[1], 0, e[2])))
				mm.set_instance_color(i, CAR_PAINT[i % CAR_PAINT.size()] if kind == "car" else Color.WHITE)
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = mats[m]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if m in ["lens", "clear"] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mi)
			_nodes.append(mi)
		for e in list:
			var half: Vector3 = SIZES[kind]
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			# A car's x half is its length (its model faces +x); the others face +z with x across.
			box.size = Vector3(half.x, half.y, half.z) * 2.0
			cs.shape = box
			cs.transform = Transform3D(Basis(Vector3.UP, e[3]), Vector3(e[1], half.y, e[2]))
			_bodies.add_child(cs)
	return placed
