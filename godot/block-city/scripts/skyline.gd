class_name Skyline
extends MeshInstance3D
## The city beyond the block, fading into the haze: low-detail buildings that stand well outside the play area and take
## no part in the physics. Each is one to three boxes on a footprint of its own (a plain slab, an L, a tower stepping
## back as it rises), with a parapet round its roof and a few things on top (water tanks, stair houses, plant boxes).
## The whole lot is one merged mesh with one material, so it costs a single draw; the window rows are painted by the
## shader (shaders/skyline.gdshader), a few of them lit at random, and the walls fade towards the haze with distance.

const COUNT := 150
const NEAR := 100.0        # m from the block's centre to the nearest buildings (the play area ends well inside this)
const FAR := 265.0
## A second, farther ring that fills the horizon between the near buildings: taller on the whole (the middle of a
## city), drawn the same way, so the haze has a continuous edge of roofs to fade instead of gaps down to the ground.
const FAR_COUNT := 110
const FAR_NEAR := 260.0
const FAR_FAR := 420.0
const SEED := 20261228

var _rng := RandomNumberGenerator.new()
var _st := SurfaceTool.new()
## The building being laid: its storey height and window spacing.
var _storey := 3.2
var _bay := 2.0


func _init(haze: Color) -> void:
	name = "Skyline"
	_rng.seed = SEED
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in COUNT:
		_building(NEAR, FAR, 1.0)
	for n in FAR_COUNT:
		_building(FAR_NEAR, FAR_FAR, 1.6)
	mesh = _st.commit()
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/skyline.gdshader")
	m.set_shader_parameter("haze", haze)
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED


# The palette of distant walls: pale concrete, buff and red-brown brick, grey stone, dark glass towers.
const WALLS := [Color(0.62, 0.6, 0.56), Color(0.66, 0.58, 0.47), Color(0.5, 0.36, 0.29), Color(0.55, 0.55, 0.54),
	Color(0.7, 0.67, 0.6), Color(0.33, 0.37, 0.4), Color(0.58, 0.47, 0.38)]


func _building(near: float, far: float, tall: float) -> void:
	var a := _rng.randf() * TAU
	var d := near + _rng.randf() * (far - near)
	var at := Vector3(cos(a) * d, 0.0, sin(a) * d)
	# Square to the street grid, give or take a little.
	var rot := roundf(_rng.randf() * 3.0) * (PI / 2.0) + (_rng.randf() - 0.5) * 0.3
	var b := Basis(Vector3.UP, rot)
	var wall: Color = WALLS[_rng.randi() % WALLS.size()]
	wall = wall.lerp(Color(wall.r, wall.g, wall.b) * (0.85 + _rng.randf() * 0.3), 0.5)
	_storey = 3.0 + _rng.randf() * 0.9
	_bay = 1.6 + _rng.randf() * 1.4
	var w := 10.0 + _rng.randf() * 16.0
	var dz := 8.0 + _rng.randf() * 14.0
	var h := 12.0 + _rng.randf() * _rng.randf() * 70.0 * tall
	h = maxf(roundf(h / _storey), 3.0) * _storey + 0.4
	var tops: Array = []         # [centre, size] of each roof, for what stands on them
	var kind := _rng.randf()
	if kind < 0.35 or h < 22.0:
		# A plain block.
		_box(at, b, Vector3(0, h / 2, 0), Vector3(w, h, dz), wall, true)
		tops.append([Vector3(0, h, 0), Vector3(w, 0, dz)])
	elif kind < 0.6:
		# An L: a main wing and a lower one along its side.
		_box(at, b, Vector3(0, h / 2, 0), Vector3(w, h, dz), wall, true)
		var h2 := maxf(roundf(h * (0.4 + _rng.randf() * 0.3) / _storey), 2.0) * _storey + 0.4
		var w2 := w * (0.5 + _rng.randf() * 0.3)
		var d2 := 6.0 + _rng.randf() * 6.0
		var off := Vector3((w - w2) / 2 * (1 if _rng.randf() < 0.5 else -1), h2 / 2, dz / 2 + d2 / 2)
		_box(at, b, off, Vector3(w2, h2, d2), wall.darkened(0.06), true)
		tops.append([Vector3(0, h, 0), Vector3(w, 0, dz)])
		tops.append([Vector3(off.x, h2, off.z), Vector3(w2, 0, d2)])
	else:
		# A tower stepping back as it rises: a podium, a shaft, sometimes a crown.
		var hp := maxf(roundf(h * (0.25 + _rng.randf() * 0.15) / _storey), 2.0) * _storey + 0.4
		_box(at, b, Vector3(0, hp / 2, 0), Vector3(w, hp, dz), wall, true)
		tops.append([Vector3(0, hp, 0), Vector3(w, 0, dz)])
		var ws := w * (0.6 + _rng.randf() * 0.2)
		var ds := dz * (0.6 + _rng.randf() * 0.2)
		var hs := h - hp
		_box(at, b, Vector3(0, hp + hs / 2, 0), Vector3(ws, hs, ds), wall.lightened(0.04), true)
		if _rng.randf() < 0.5 and h > 40.0:
			var hc := _storey * (2 + _rng.randi() % 3)
			_box(at, b, Vector3(0, h + hc / 2, 0), Vector3(ws * 0.7, hc, ds * 0.7), wall.lightened(0.04), true)
			tops.append([Vector3(0, h + hc, 0), Vector3(ws * 0.7, 0, ds * 0.7)])
		else:
			tops.append([Vector3(0, h, 0), Vector3(ws, 0, ds)])
	for t in tops:
		_roof(at, b, t[0], t[1], wall)
	# A darker ground floor of shop fronts set a little forward of the wall, under a fascia band, on the main block.
	if _rng.randf() < 0.75:
		var gh := 4.2
		_box(at, b, Vector3(0, gh / 2, 0), Vector3(w + 0.3, gh, dz + 0.3), wall.darkened(0.35), false)
		_box(at, b, Vector3(0, gh + 0.3, 0), Vector3(w + 0.5, 0.6, dz + 0.5), wall.darkened(0.15), false)


## A parapet round a roof, and what stands on it.
func _roof(at: Vector3, b: Basis, c: Vector3, s: Vector3, wall: Color) -> void:
	var p := 0.9 + _rng.randf() * 0.4      # parapet height
	var t := 0.3
	var cap := wall.darkened(0.12)
	# A cornice: a ledge standing out round the top of the walls, so each roofline reads against the sky.
	if _rng.randf() < 0.6:
		_box(at, b, c + Vector3(0, -0.35, 0), Vector3(s.x + 0.7, 0.5, s.z + 0.7), wall.darkened(0.08), false)
	_box(at, b, c + Vector3(0, p / 2, s.z / 2 - t / 2), Vector3(s.x, p, t), cap, false)
	_box(at, b, c + Vector3(0, p / 2, -s.z / 2 + t / 2), Vector3(s.x, p, t), cap, false)
	_box(at, b, c + Vector3(s.x / 2 - t / 2, p / 2, 0), Vector3(t, p, s.z - 2 * t), cap, false)
	_box(at, b, c + Vector3(-s.x / 2 + t / 2, p / 2, 0), Vector3(t, p, s.z - 2 * t), cap, false)
	var room := Vector2(s.x - 3.0, s.z - 3.0)
	if room.x < 2.0 or room.y < 2.0:
		return
	var spot := func() -> Vector3:
		return c + Vector3((_rng.randf() - 0.5) * room.x, 0, (_rng.randf() - 0.5) * room.y)
	# A stair house over the stairs.
	if _rng.randf() < 0.7:
		var sh := Vector3(3.0 + _rng.randf() * 2.0, 3.0, 3.0 + _rng.randf() * 2.5)
		_box(at, b, spot.call() + Vector3(0, sh.y / 2, 0), sh, wall.darkened(0.05), false)
	# Plant boxes: the low grey housings of fans and cooling.
	for k in _rng.randi() % 4:
		var pb := Vector3(1.5 + _rng.randf() * 3.0, 1.0 + _rng.randf() * 1.2, 1.2 + _rng.randf() * 2.0)
		_box(at, b, spot.call() + Vector3(0, pb.y / 2, 0), pb, Color(0.52, 0.53, 0.53), false)
	# A water tank on a low steel stand.
	if _rng.randf() < 0.35:
		var tc: Vector3 = spot.call()
		var r := 1.2 + _rng.randf() * 0.8
		var th := 2.5 + _rng.randf() * 1.5
		_box(at, b, tc + Vector3(0, 0.6, 0), Vector3(r * 1.8, 1.2, r * 1.8), Color(0.25, 0.24, 0.23), false)
		_tank(at, b, tc + Vector3(0, 1.2, 0), r, th, Color(0.42, 0.33, 0.26))


## A box, standing in the building's frame (at, b), its walls painted with windows when `windows` is on.
func _box(at: Vector3, b: Basis, c: Vector3, s: Vector3, col: Color, windows: bool) -> void:
	var h := s / 2
	var corners := []
	for i in 8:
		var v := Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z)
		corners.append(at + b * (c + v))
	var faces := [[0, 2, 6, 4, Vector3.LEFT], [1, 5, 7, 3, Vector3.RIGHT], [4, 6, 7, 5, Vector3.BACK],
		[0, 1, 3, 2, Vector3.FORWARD], [2, 3, 7, 6, Vector3.UP]]
	for f in faces:
		var n: Vector3 = b * f[4]
		var side: bool = f[4].y == 0.0
		_quad(corners[f[0]], corners[f[1]], corners[f[2]], corners[f[3]], n, col, windows and side,
			c.y - h.y)


func _tank(at: Vector3, b: Basis, base: Vector3, r: float, th: float, col: Color) -> void:
	var sides := 8
	var c := at + b * base
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var p0 := c + Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := c + Vector3(cos(a1) * r, 0, sin(a1) * r)
		var up := Vector3(0, th, 0)
		var n := Vector3(cos((a0 + a1) / 2), 0, sin((a0 + a1) / 2))
		_quad(p0, p1, p1 + up, p0 + up, n, col, false, 0.0)
		_tri(c + up + Vector3(0, r * 0.35, 0), p0 + up, p1 + up, (n + Vector3.UP).normalized(), col, false, 0.0)


## A quad (corners in order round its edge), split in two.
func _quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, col: Color, windows: bool, base: float) -> void:
	_tri(p0, p1, p2, n, col, windows, base)
	_tri(p0, p2, p3, n, col, windows, base)


## One triangle, wound so its face is towards n. UV is where on the wall it is in metres (along the wall, up from the
## box's foot), UV2 the building's storey height and window spacing; COLOR's alpha says whether the wall has windows.
func _tri(p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3, col: Color, windows: bool, base: float) -> void:
	if (p1 - p0).cross(p2 - p0).dot(n) > 0.0:
		var t := p1
		p1 = p2
		p2 = t
	var along := Vector3.UP.cross(n).normalized() if absf(n.y) < 0.9 else Vector3.RIGHT
	var c := Color(col.r, col.g, col.b, 1.0 if windows else 0.0)
	for p in [p0, p1, p2]:
		_st.set_normal(n)
		_st.set_color(c)
		_st.set_uv(Vector2(p.dot(along), p.y - base))
		_st.set_uv2(Vector2(_storey, _bay))
		_st.add_vertex(p)
