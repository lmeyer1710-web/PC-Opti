class_name Fx
extends Node3D
## What a demolition throws about, all drawn and moved on the graphics card: dust that billows out and hangs in the
## haze lit by the sun, chips of brick and concrete that bounce on the ground, glass that bursts into glittering
## shards, and the flash of each charge. With the settings beyond the web version on, each blast also leaves a real
## volume of dust in the volumetric fog, so it glows where the sun shines through it and darkens what is behind.

var world: World
var dust: GPUParticles3D
## The dust that rolls out low along the ground from a collapse or a charge: a flat, wide bank of grey-brown that hugs
## the street and the rubble and spreads, rather than round puffs floating up (same look as dust, drawn squashed).
var roll: GPUParticles3D
var billow_tex: NoiseTexture2D  # the folds and lumpy edges of every dust puff, made once at start
var chips: GPUParticles3D
var shards: GPUParticles3D
var pop: GPUParticles3D        # the brief white-yellow sparkle at a charge, gone in a fifth of a second
## The finest of what a member breaks into where it gives (Fragments.local_break): grit of concrete, stone and brick a
## centimetre or three across, and slivers of timber, far too many and too small to be bodies. They pour out of the
## break, bounce and lie on the rubble, then sink into it (they shrink away over the last part of their life).
var grit: GPUParticles3D
var slivers: GPUParticles3D
## Godot's particle process material sets every particle's colour from its own colour each frame, so the colour a
## particle is emitted with is lost (chips and grit came out white). So chips and grit are kept in one system per family
## of material, each coloured by its process material, with a spread of shades from its initial colour ramp.
## chips and grit above are the concrete family's; _chips_for and _grit_for pick by material.
const TINTS := {
	# Broken concrete and stone are mid greys and buffs, not near white: these sit with the walls' painted textures.
	"concrete": Color(0.5, 0.48, 0.45), "brick": Color(0.47, 0.25, 0.18), "stone": Color(0.58, 0.53, 0.44),
	"wood": Color(0.6, 0.46, 0.31), "steel": Color(0.42, 0.42, 0.43), "plaster": Color(0.84, 0.83, 0.79),
}
var chips_by := {}
var grit_by := {}
## Their own budget, beside the others' (see GRIT_SHARE): at the High preset 6000 grains and 2000 slivers.
const GRIT_BASE := {"grit": 6000, "slivers": 2000}
var flashes: Array = []        # [OmniLight3D, age]
var clouds: Array = []         # [FogVolume, FogMaterial, age, grow, start, push, flat]
var recent_landings: Array = []  # [where, strength, age]: what has hit the ground in the last moment
var surges: Array = []           # [where, age]: where a collapse surge has rolled out lately
var clock := 0.0
var trickles: Array = []         # [where, strength, seconds left]: dust still sifting from something that landed
var quiet_until := -1.0          # what the charges themselves throw down doesn't count toward a surge
var volumes := false
var rng := RandomNumberGenerator.new()
var noise_pool: Array[NoiseTexture3D] = []
var height: GPUParticlesCollisionHeightField3D
## Fire (flames, smoke, embers, fireballs) is drawn by Fire (scripts/fire.gd), which OuterLoads owns.
var pw: PieceWorld
## Dust settling on the street where floors came down: soft pale patches (decals) that fade in over a few seconds.
var dust_decals: Array = []      # [Decal, age, strength]
const MAX_DUST_DECALS := 40
const POWDERY := ["plaster", "ceiling_tile", "fabric", "fixture"]
## Fire hydrants on the square, beside three of the poles. A blast close by, or rubble landing on one, breaks it off and
## the water main under it sprays for half a minute.
const HYDRANTS: Array[Vector3] = [Vector3(-10.5, 0, -5), Vector3(5.5, 0, -6), Vector3(-10.5, 0, 18)]
var hydrants: Array = []         # [position, mesh, seconds left spraying (-1 intact, 0 done)]
var water: GPUParticles3D
var busy := 0.0                  # seconds left in which the rubble may still be changing shape

## Charges set off together within this distance (m) share one flash and one dust cloud: a hundred charges round a
## building read as one blast, and a hundred lights and fog volumes made in the same frame would stall it.
const GROUP_RADIUS := 9.0
## Lights that cast shadows are the dearest thing a flash can add, so only the biggest few groups get them, drawn as two
## half-spheres (dual paraboloid: the scene drawn twice per light, not six times as a cube), and only while the flash
## is bright (SHADOW_FOR seconds; after that it is under a tenth of its peak and its shadows can't be told apart). On a
## software renderer the blast frames cost 60% more than the frames after them while three cube shadows were drawn.
const SHADOWED_FLASHES := 3
const SHADOW_FOR := 0.12
const MAX_FLASHES := 16
const MAX_CLOUDS := 10
const CLOUD_LIFE := 18.0
## The most a collapse thickens the whole sky's haze (World.dust_haze), so a big one never turns the city to fog.
const HAZE_MAX := 0.45
## Settings the menu can change (scripts/ui): how much dust there is (0 none .. 2 twice), scaling every puff, bank and
## cloud thrown.
static var dust_amount := 1.0

const DUST_COLORS := {
	"brick": Color(0.72, 0.55, 0.45), "concrete": Color(0.78, 0.75, 0.7), "stone": Color(0.82, 0.77, 0.68),
	"wood": Color(0.6, 0.5, 0.4), "steel": Color(0.5, 0.5, 0.5), "glass": Color(0.85, 0.88, 0.9),
	"fixture": Color(0.8, 0.8, 0.78),
	"brick_buff": Color(0.78, 0.68, 0.5), "brick_dark": Color(0.45, 0.43, 0.44), "sandstone": Color(0.72, 0.52, 0.4),
	"granite": Color(0.66, 0.64, 0.63), "precast": Color(0.8, 0.79, 0.76), "aluminium": Color(0.6, 0.6, 0.62),
	"plaster": Color(0.9, 0.89, 0.86),
	"ceiling_tile": Color(0.88, 0.87, 0.84),
	"fabric": Color(0.74, 0.72, 0.69),
	"roof_tile": Color(0.7, 0.45, 0.33), "shingle": Color(0.35, 0.35, 0.34), "corrugated": Color(0.62, 0.62, 0.6),
}


## Particle budget (from the quality preset): the most live particles there can be, shared out between the systems in
## proportion to what each was made with. While frames run long the effects emit fewer (60 % past 20 ms a frame,
## 30 % past 33 ms), never none, so a collapse always throws its dust.
const BASE := {"dust": 1600, "roll": 900, "chips": 4000, "shards": 8000, "pop": 160}
var budget := 5000
var throttle := 1.0
var steady := false   # screenshots: never throttle, whatever the frame time
var _frame_ms := 16.0

func set_budget(n: int) -> void:
	budget = n
	var total := 0
	for k in BASE:
		total += BASE[k]
	var share := minf(float(n) / total, 1.0)
	for k in BASE:
		var p: GPUParticles3D = get(k)
		if k == "chips":
			for c in chips_by.values():
				(c as GPUParticles3D).amount = maxi(int(BASE[k] * share / chips_by.size()), 64)
		elif p:
			p.amount = maxi(int(BASE[k] * share), 64)
	for g in grit_by.values():
		(g as GPUParticles3D).amount = maxi(int(GRIT_BASE.grit / 4.0 * minf(n / 8000.0, 1.0)), 128)
	# Grit and slivers scale with the preset on their own (Low 2000, High 8000 particles), so adding them took nothing
	# from the dust and chips.
	slivers.amount = maxi(int(GRIT_BASE.slivers * minf(n / 8000.0, 1.0)), 256)
	# Solid debris too, on its own share (Low about half the pieces, High all of them).
	for k in debris_by:
		(debris_by[k] as GPUParticles3D).amount = maxi(int(DEBRIS_POOL[k] * clampf(n / 8000.0, 0.45, 1.0)), 128)


## Streaks of dust behind chunks thrown fast by a blast (Godot 4.8's Trail3D), a few at a time: the fastest pieces
## draw a thin ribbon that thins and fades behind them, which reads as the dust and grit they shed in flight.
const TRAILS := 16
var trails: Array = []          # [Trail3D, followed chunk (Dictionary) or null, seconds left]

func _make_trails() -> void:
	var grad := Gradient.new()
	grad.set_color(0, Color(0.8, 0.75, 0.68, 0.0))
	grad.add_point(0.25, Color(0.8, 0.75, 0.68, 0.45))
	grad.set_color(grad.get_point_count() - 1, Color(0.85, 0.8, 0.72, 0.9))
	var wc := Curve.new()
	wc.add_point(Vector2(0, 0.0))
	wc.add_point(Vector2(1, 1.0))
	for k in TRAILS:
		var t := Trail3D.new()
		t.emitting = false
		t.limit_mode = Trail3D.LIMIT_MODE_LIFETIME
		t.lifetime = 0.6
		t.width = 0.35
		t.width_curve = wc
		t.color_gradient = grad
		t.mesh_alignment = LineBase3D.MESH_ALIGNMENT_BILLBOARD
		t.min_section_length = 0.15
		add_child(t)
		trails.append([t, null, 0.0])


func streak(f: Dictionary, mat: String) -> void:
	if mat == "glass" or Structure.family(mat) == "steel":
		return
	for e in trails:
		if e[1] == null and e[2] <= 0.0:
			var tr: Trail3D = e[0]
			var x: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
			tr.global_position = x.origin
			tr.color = DUST_COLORS.get(mat, Color(0.75, 0.72, 0.66))
			tr.emitting = true
			e[1] = f
			e[2] = 1.6
			return


func _step_trails(dt: float) -> void:
	for e in trails:
		if e[2] <= 0.0:
			continue
		e[2] -= dt
		var f = e[1]
		var tr: Trail3D = e[0]
		if f != null and (f.body as RID).is_valid() and e[2] > 0.6:
			var x: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
			var v: Vector3 = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
			tr.global_position = x.origin
			if v.length() < 3.0:
				e[2] = minf(e[2], 0.6)
		elif tr.emitting:
			tr.emitting = false     # let what is drawn fade out before the trail is used again
			e[1] = null


func setup(w: World) -> void:
	world = w
	rng.seed = 7
	billow_tex = _billow_texture()
	# Puffs a few metres across that billow to two or three times that and are gone in seven or eight seconds, and
	# banks a little wider rolling along the ground: many smaller, denser shapes with air between them, so a cloud
	# has form (lumps, edges, gaps you can see through) instead of being a wall of 10 to 25 m sprites hanging for a
	# quarter of a minute, which read as fog.
	dust = _system(1600, 7.5, _dust_process(), _dust_mesh(2.8, 1.0))
	roll = _system(900, 9.0, _roll_process(), _dust_mesh(4.2, 0.55, 1.0))
	var chip_mesh := _chip_mesh()
	for fam in TINTS:
		chips_by[fam] = _system(4000 / TINTS.size(), 7.0, _tinted(_chip_process(), TINTS[fam]), chip_mesh)
	chips = chips_by.concrete
	# Broken glass lies glittering on the street for a good while (a long life, and enough of it for a whole block).
	shards = _system(8000, 25.0, _shard_process(), _shard_mesh())
	_make_debris()
	pop = _system(160, 0.18, _pop_process(), _pop_mesh())
	var grit_mesh := _scaled_mesh(chip_mesh, 0.24)
	for fam in ["concrete", "brick", "stone", "plaster"]:
		grit_by[fam] = _system(GRIT_BASE.grit / 4, 18.0, _tinted(_grit_process(), TINTS[fam]), grit_mesh)
	grit = grit_by.concrete
	# Fresh-split timber is paler than its weathered face.
	slivers = _system(GRIT_BASE.slivers, 18.0, _tinted(_grit_process(), Color(0.72, 0.57, 0.39)), _sliver_mesh())
	# The dust clouds' texture is made a few times when the game starts and shared, never in the middle of a blast.
	for k in 4:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.08
		noise.fractal_octaves = 4
		noise.seed = 101 + k * 17
		var n3 := NoiseTexture3D.new()
		n3.width = 48
		n3.height = 48
		n3.depth = 48
		n3.noise = noise
		# Pockets and gaps rather than an even mist: thin where the noise is low, full where it is high, so the
		# clouds read as lumpy billows.
		n3.normalize = true
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.15, 0.15, 0.15))
		ramp.add_point(0.45, Color(0.45, 0.45, 0.45))
		ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1))
		n3.color_ramp = ramp
		noise_pool.append(n3)
	_make_hydrants()
	_make_trails()
	var col := GPUParticlesCollisionBox3D.new()
	col.size = Vector3(600, 10, 600)
	col.position = Vector3(0, -5, 0)
	add_child(col)
	# The shape of the rubble from above, for the dust and chips to land on: drawn again every frame while things
	# are breaking, never while the block stands still.
	height = GPUParticlesCollisionHeightField3D.new()
	height.size = Vector3(150, 50, 150)
	height.position = Vector3(0, 24, 0)
	height.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_512
	height.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	# Only what lies on the ground counts: rubble, chunks, the street. A standing building seen from above is its roof,
	# and a chip or a shard of glass breaking inside it would take that for the ground and stop in mid-air.
	height.heightfield_mask = 0xFFFFF & ~PieceWorld.STANDING_LAYER
	add_child(height)


func _system(amount: int, life: float, pm: ParticleProcessMaterial, mesh: Mesh) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.emitting = false   # every particle comes from emit_particle(); amount_ratio must stay 1 for those to show
	p.explosiveness = 0.0
	p.amount_ratio = 1.0
	p.process_material = pm
	p.draw_pass_1 = mesh
	p.visibility_aabb = AABB(Vector3(-200, -10, -200), Vector3(400, 120, 400))
	p.fixed_fps = 0
	p.interpolate = true
	p.local_coords = false
	# Emit nothing by itself: every particle comes from emit_particle() at the place something broke.
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	p.amount_ratio = 1.0
	add_child(p)
	return p


func _curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for pt in points:
		c.add_point(pt)
	var t := CurveTexture.new()
	t.curve = c
	return t


func _dust_process() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	# Each puff keeps the colour it was emitted with (material dust, earthy grey-brown, soot). Without this flag
	# Godot's process material overwrites every particle's colour with its own each frame, and all the dust came out
	# white: pale grey-white billows that read as steam or fog.
	pm.particle_flag_preserve_color = true
	# Thrown out fast, the air stops it within a second or so (heavy damping early); then, barely damped, it drifts
	# on the breeze (the sideways part of gravity, the same way as WIND) and slowly settles (the downward part): dust
	# is grit, not smoke.
	pm.gravity = Vector3(0.16, -0.07, 0.07)
	pm.damping_min = 1.8
	pm.damping_max = 2.8
	pm.damping_curve = _curve([Vector2(0, 1.0), Vector2(0.25, 0.6), Vector2(0.5, 0.06), Vector2(1, 0.04)])
	# Dust rolls over the rubble and along the street instead of sinking into them (the height field below).
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_friction = 0.6
	pm.collision_bounce = 0.0
	pm.scale_min = 0.7
	pm.scale_max = 1.5
	# Billows out: small and dense as it leaves, two or three times the size by the time it thins away.
	pm.scale_curve = _curve([Vector2(0, 0.45), Vector2(0.15, 1.0), Vector2(0.55, 1.6), Vector2(1, 2.2)])
	# Dense while young, thinning steadily from a third of its life: it thins out rather than hanging at the same
	# thickness until it vanishes.
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.0))
	g.add_point(0.03, Color(1, 1, 1, 0.9))
	g.add_point(0.3, Color(1, 1, 1, 0.6))
	g.add_point(0.7, Color(1, 1, 1, 0.22))
	g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	pm.angle_min = 0
	pm.angle_max = 360
	pm.angular_velocity_min = -12
	pm.angular_velocity_max = 12
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.8
	pm.turbulence_noise_scale = 4.0
	pm.turbulence_influence_min = 0.06
	pm.turbulence_influence_max = 0.18
	return pm


func _dust_mesh(size: float, squash: float, lift := 0.0) -> Mesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/dust.gdshader")
	m.set_shader_parameter("billow_tex", billow_tex)
	m.set_shader_parameter("squash", squash)
	m.set_shader_parameter("lift", lift)
	q.material = m
	return q


## The ground-hugging bank: pulled down onto the street and the rubble (it slides over them on the height field), slowed
## less than the floating dust so it runs out a long way from the building, and growing wide as it goes.
func _roll_process() -> ParticleProcessMaterial:
	var pm := _dust_process()
	pm.gravity = Vector3(0.16, -1.2, 0.07)
	pm.damping_min = 0.7
	pm.damping_max = 1.3
	pm.damping_curve = _curve([Vector2(0, 1.0), Vector2(0.4, 0.5), Vector2(1, 0.15)])
	pm.collision_friction = 0.25
	pm.scale_min = 0.8
	pm.scale_max = 1.3
	pm.scale_curve = _curve([Vector2(0, 0.45), Vector2(0.15, 1.05), Vector2(0.5, 1.8), Vector2(1, 2.5)])
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.0))
	g.add_point(0.03, Color(1, 1, 1, 0.95))
	g.add_point(0.35, Color(1, 1, 1, 0.6))
	g.add_point(0.75, Color(1, 1, 1, 0.2))
	g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	pm.turbulence_influence_min = 0.03
	pm.turbulence_influence_max = 0.08
	return pm


func _billow_texture() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.55
	noise.seed = 29
	var t := NoiseTexture2D.new()
	t.width = 256
	t.height = 256
	t.seamless = true
	t.generate_mipmaps = true
	t.normalize = true
	t.noise = noise
	return t


## Demolition dust is grey-brown: the pale stone and plaster colours each material starts from are pulled toward a
## dusty earth grey and given a little variation, so a cloud reads as dirt in the air, never as white steam.
const DUST_EARTH := Color(0.5, 0.43, 0.35)

func _earthy(c: Color) -> Color:
	var e := c.lerp(DUST_EARTH, 0.75)
	var shade := rng.randf_range(0.82, 1.04)
	var brown := rng.randf_range(0.0, 0.06)
	return Color(e.r * shade, e.g * shade * (1.0 - brown * 0.5), e.b * shade * (1.0 - brown), c.a)


func _chip_process() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.4
	pm.scale_max = 1.6
	pm.angular_velocity_min = -540
	pm.angular_velocity_max = 540
	pm.particle_flag_rotate_y = true
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_friction = 0.7
	pm.collision_bounce = 0.25
	pm.collision_use_scale = true
	return pm


## A bit of broken brick or concrete: a lumpy, flat-faceted stone (a squashed icosahedron with its corners pushed in and
## out), not a box, so a spray of grit reads as rubble rather than as little grey cubes. Every chip shares the one
## shape; the random spin and size of each particle keep them from looking alike. 20 triangles, flat shaded.
func _chip_mesh() -> Mesh:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array[Vector3] = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var faces := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
		[10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11],
		[6, 2, 10], [8, 6, 7], [9, 8, 1]]
	var jr := RandomNumberGenerator.new()
	jr.seed = 11
	for i in v.size():
		v[i] = v[i].normalized() * jr.randf_range(0.7, 1.15) * Vector3(0.085, 0.055, 0.07)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for fc in faces:
		var n: Vector3 = (v[fc[1]] - v[fc[0]]).cross(v[fc[2]] - v[fc[0]]).normalized()
		var order := [fc[0], fc[2], fc[1]]   # Godot draws clockwise faces as the front
		if n.dot(v[fc[0]] + v[fc[1]] + v[fc[2]]) < 0.0:
			n = -n
			order = [fc[0], fc[1], fc[2]]
		for i in order:
			st.set_normal(n)
			st.add_vertex(v[i])
	# Broken up with sand grains and dark specks (shaders/chip.gdshader) so a chip reads as broken stone, not plastic.
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/chip.gdshader")
	st.set_material(m)
	return st.commit()


## The process material `pm` coloured `tint`, each particle a shade between a little darker and a little lighter.
func _tinted(pm: ParticleProcessMaterial, tint: Color) -> ParticleProcessMaterial:
	pm.color = Color.WHITE
	var g := Gradient.new()
	g.set_color(0, tint.darkened(0.3))
	g.set_color(1, tint.lightened(0.12))
	g.add_point(0.5, tint)
	var t := GradientTexture1D.new()
	t.gradient = g
	pm.color_initial_ramp = t
	return pm


## The chips system for a material (its family's colour).
func _chips_for(mat: String) -> GPUParticles3D:
	var fam := _tint_family(mat)
	return chips_by.get(fam, chips)


func _grit_for(mat: String) -> GPUParticles3D:
	var fam := _tint_family(mat)
	if fam == "wood":
		return slivers
	return grit_by.get(fam, grit)


static func _tint_family(mat: String) -> String:
	if mat in ["plaster", "ceiling_tile", "fabric", "fixture"]:
		return "plaster"
	if mat in ["roof_tile"]:
		return "brick"
	if mat in ["shingle", "aluminium", "corrugated"]:
		return "steel"
	var fam := Structure.family(mat)
	return fam if TINTS.has(fam) else "concrete"


## Grit: as the chips, but it lives longer (it lies on the rubble) and sinks away into it over the last fifth of its life.
func _grit_process() -> ParticleProcessMaterial:
	var pm := _chip_process()
	pm.scale_min = 0.5
	pm.scale_max = 1.6
	pm.collision_bounce = 0.15
	pm.collision_friction = 0.9
	pm.scale_curve = _curve([Vector2(0.0, 1.0), Vector2(0.8, 1.0), Vector2(1.0, 0.0)])
	return pm


## A copy of `mesh` (one surface, flat shaded, with its material) scaled by `k`.
func _scaled_mesh(mesh: Mesh, k: float) -> Mesh:
	var st := SurfaceTool.new()
	st.create_from(mesh, 0)
	var arr := st.commit_to_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in v.size():
		v[i] *= k
	arr[Mesh.ARRAY_VERTEX] = v
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	out.surface_set_material(0, mesh.surface_get_material(0))
	return out


## A sliver of timber: a thin, flat splinter about 12 cm long, pointed at both ends, coloured by the particle.
func _sliver_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var l := 0.06
	var w := 0.007
	var h := 0.003
	var p := [Vector3(-l, 0, 0), Vector3(0, h, w), Vector3(0, h, -w), Vector3(0, -h, w), Vector3(0, -h, -w), Vector3(l, 0, 0)]
	for f in [[0, 1, 2], [0, 4, 3], [0, 3, 1], [0, 2, 4], [5, 2, 1], [5, 3, 4], [5, 1, 3], [5, 4, 2]]:
		var a: Vector3 = p[f[0]]
		var b: Vector3 = p[f[1]]
		var c: Vector3 = p[f[2]]
		var n := (b - a).cross(c - a).normalized()
		for q in [a, c, b]:
			st.set_normal(n)
			st.add_vertex(q)
	# Fresh wood torn along its fibres (shaders/chip.gdshader): grain along the sliver, no aggregate specks. Both sides
	# drawn, as before (the sliver is thin enough to be seen edge on).
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/chip_sliver.gdshader")
	st.set_material(m)
	return st.commit()


## Grit (or, for timber, slivers) pouring out of a member where it broke (Fragments.crumbled): `count` of them, from all
## through the broken part, falling with some of the blow and spilling outwards.
func grit_burst(pos: Vector3, size: Vector3, mat: String, vel: Vector3, count: int) -> void:
	busy = maxf(busy, 8.0)
	var sys := _grit_for(mat)
	var base := Color.WHITE        # the system's own colour (see TINTS)
	for k in count:
		var off := _jitter(size)
		var out := Vector3(off.x, 0.0, off.z).normalized() * rng.randf_range(0.3, 2.2)
		var v := vel * rng.randf_range(0.1, 0.7) + out + Vector3(0, rng.randf_range(-0.5, 2.5), 0)
		var shade := rng.randf_range(0.7, 1.08)
		_emit(sys, pos + off, v, Color(base.r * shade, base.g * shade * 0.97, base.b * shade * 0.94))


func _shard_process() -> ParticleProcessMaterial:
	var pm := _chip_process()
	pm.scale_min = 0.5
	pm.scale_max = 1.8
	pm.collision_bounce = 0.35
	pm.angular_velocity_min = -900
	pm.angular_velocity_max = 900
	return pm


func _shard_mesh() -> Mesh:
	var b := BoxMesh.new()
	b.size = Vector3(0.14, 0.11, 0.012)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.62, 0.72, 0.76, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.metallic = 0.5
	m.roughness = 0.03
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	b.material = m
	return b


## Solid debris thrown about: pieces a hand to a forearm across (broken concrete and stone, whole and half bricks,
## splintered timber, big shards of glass, bent bits of steel and sheet), too many to be physics bodies but big enough
## to read as solid. They fly in real arcs (gravity, a little air drag), tumble as they go, bounce on the street and the
## rubble (the same height field the dust rolls over) and lie where they stop; at the end of their life they shrink
## into the heap. Drawn and moved on the graphics card from fixed pools, so they never add to the physics or grow
## without limit (DEBRIS_POOL; the quality preset scales it like the rest).
const DEBRIS_POOL := {"chunk": 1400, "brick": 1000, "splinter": 700, "pane": 900, "bit": 360}
const DEBRIS_LIFE := 32.0
var debris_by := {}

func _make_debris() -> void:
	debris_by.chunk = _system(DEBRIS_POOL.chunk, DEBRIS_LIFE, _debris_process(0.22, 0.85, 0.5, 1.6), _scaled_mesh(_chip_mesh(), 3.2))
	debris_by.brick = _system(DEBRIS_POOL.brick, DEBRIS_LIFE, _debris_process(0.25, 0.8, 0.55, 1.0), _box_mesh(Vector3(0.215, 0.065, 0.1025), 0.9, 0.0))
	debris_by.splinter = _system(DEBRIS_POOL.splinter, DEBRIS_LIFE, _debris_process(0.3, 0.7, 0.4, 1.4), _box_mesh(Vector3(0.55, 0.035, 0.07), 0.85, 0.0))
	debris_by.pane = _system(DEBRIS_POOL.pane, DEBRIS_LIFE, _debris_process(0.35, 0.55, 0.5, 1.5), _pane_mesh())
	debris_by.bit = _system(DEBRIS_POOL.bit, DEBRIS_LIFE, _debris_process(0.4, 0.6, 0.5, 1.3), _box_mesh(Vector3(0.4, 0.012, 0.07), 0.5, 0.7))


func _debris_process(bounce: float, friction: float, smin: float, smax: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_preserve_color = true   # each piece the colour of what it broke from
	pm.gravity = Vector3(0, -9.8, 0)
	pm.damping_min = 0.05
	pm.damping_max = 0.25
	pm.scale_min = smin
	pm.scale_max = smax
	# Full size for nearly all its life, then sinking into the heap.
	pm.scale_curve = _curve([Vector2(0, 1.0), Vector2(0.88, 1.0), Vector2(1, 0.0)])
	pm.angular_velocity_min = -720
	pm.angular_velocity_max = 720
	pm.particle_flag_rotate_y = true
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = bounce
	pm.collision_friction = friction
	pm.collision_use_scale = true
	return pm


func _box_mesh(size: Vector3, rough: float, metal: float) -> Mesh:
	var b := BoxMesh.new()
	b.size = size
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	m.metallic = metal
	b.material = m
	return b


func _pane_mesh() -> Mesh:
	# A jagged triangle of glass a pane thick: catches the sun as it turns.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := Vector3(-0.17, 0, -0.1)
	var b := Vector3(0.2, 0, -0.06)
	var c := Vector3(-0.02, 0, 0.18)
	for side in [1.0, -1.0]:
		var n := Vector3(0, side, 0)
		var off := Vector3(0, 0.005 * side, 0)
		var order := [a, c, b] if side > 0 else [a, b, c]
		for v in order:
			st.set_normal(n)
			st.add_vertex(v + off)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.metallic = 0.4
	m.roughness = 0.04
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(m)
	return st.commit()


## Which kind of debris a material breaks into, and its colour.
func _debris_kind(mat: String) -> String:
	if mat == "glass":
		return "pane"
	var fam := Structure.family(mat)
	if fam == "wood" or mat == "shingle":
		return "splinter"
	if fam == "steel" or mat in ["aluminium", "corrugated", "fixture"]:
		return "bit"
	if fam == "brick" or mat == "roof_tile":
		return "brick"
	if POWDERY.has(mat):
		return ""
	return "chunk"


func _debris_color(mat: String) -> Color:
	if mat == "glass":
		return Color(0.62, 0.72, 0.76, 0.6)
	var fam := Structure.family(mat)
	var c: Color = TINTS.get(fam, DUST_COLORS.get(mat, Color(0.6, 0.58, 0.55)))
	var shade := rng.randf_range(0.75, 1.08)
	return Color(c.r * shade, c.g * shade, c.b * shade, 1.0)


var debris_thrown := 0

## Throws n pieces of debris of material `mat` from round `pos` (spread over `size`): each with the velocity it
## breaks off with (`vel`) plus a scatter of `spread` m/s, a little up, tumbling.
func throw_debris(pos: Vector3, size: Vector3, mat: String, vel: Vector3, n: int, spread := 4.0) -> void:
	var kind := _debris_kind(mat)
	if kind == "" or n <= 0:
		return
	var p: GPUParticles3D = debris_by[kind]
	for k in n:
		if throttle < 1.0 and rng.randf() > throttle:
			continue
		var v := vel * rng.randf_range(0.5, 1.15) + Vector3(rng.randf_range(-1, 1), rng.randf_range(0.1, 1.2), rng.randf_range(-1, 1)) * spread
		var b := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU)
		emitted[p] = emitted.get(p, 0) + 1
		debris_thrown += 1
		p.emit_particle(Transform3D(b, pos + _jitter(size)), v, _debris_color(mat), Color(),
			GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_ROTATION_SCALE | GPUParticles3D.EMIT_FLAG_VELOCITY | GPUParticles3D.EMIT_FLAG_COLOR)


## The sparkle at a charge: a few small, hot white-yellow dots that barely move and shrink away almost at once, so
## the charge reads as a sharp pop of light rather than a ball of flame.
func _pop_process() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3.ZERO
	pm.damping_min = 12.0
	pm.damping_max = 18.0
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	pm.scale_curve = _curve([Vector2(0, 1.0), Vector2(0.35, 0.8), Vector2(1, 0.1)])
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.add_point(0.3, Color(1, 0.95, 0.75, 0.9))
	g.set_color(g.get_point_count() - 1, Color(1, 0.9, 0.65, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	return pm


func _pop_mesh() -> Mesh:
	var q := QuadMesh.new()
	q.size = Vector2(1.1, 1.1)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	m.albedo_color = Color(2.4, 2.25, 1.9)
	q.material = m
	return q


func _soft_dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t


## How many particles each system has been given since the game started (by system), so the checks can tell what an
## effect threw without a graphics card to look at.
var emitted := {}

func _emit(p: GPUParticles3D, at: Vector3, vel: Vector3, color: Color) -> void:
	if throttle < 1.0 and rng.randf() > throttle:
		return
	emitted[p] = emitted.get(p, 0) + 1
	if p == dust or p == roll:
		if dust_amount < 1.0 and rng.randf() > dust_amount:
			return
		color = _earthy(color)
	var b := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU)
	p.emit_particle(Transform3D(b, at), vel, color, Color(), GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_ROTATION_SCALE | GPUParticles3D.EMIT_FLAG_VELOCITY | GPUParticles3D.EMIT_FLAG_COLOR)


func _jitter(size: Vector3) -> Vector3:
	return Vector3(rng.randf_range(-0.5, 0.5) * size.x, rng.randf_range(-0.5, 0.5) * size.y, rng.randf_range(-0.5, 0.5) * size.z)


## A piece blown to bits or shattered.
func burst(pos: Vector3, size: Vector3, mat: String, vel: Vector3, debris := 1.0) -> void:
	var volume := size.x * size.y * size.z * debris
	busy = 12.0
	if mat != "glass":
		world.dust_haze = minf(world.dust_haze + volume * 0.00015, HAZE_MAX)
	if mat == "glass":
		var n := clampi(int(size.x * size.y * size.z * 0 + (size.x + size.z) * size.y * 14), 6, 60)
		for k in n:
			var v := vel + Vector3(rng.randf_range(-2, 2), rng.randf_range(-0.5, 3), rng.randf_range(-2, 2))
			_emit(shards, pos + _jitter(size), v, Color.WHITE)
		# And the bigger pieces of the pane, flying and skittering.
		throw_debris(pos, size, mat, vel, clampi(int((size.x + size.z) * size.y * 3.0), 2, 12), 2.5)
		return
	var base: Color = DUST_COLORS.get(mat, Color(0.7, 0.68, 0.64))
	# Plaster, ceiling tiles and fabric go to powder and scraps, not to grit: a few bits and more dust.
	var powder: bool = POWDERY.has(mat)
	var n := clampi(int(volume * (12 if powder else 60)), 1 if powder else 4, 10 if powder else 40)
	for k in n:
		var v := vel * rng.randf_range(0.3, 1.0) + Vector3(rng.randf_range(-3, 3), rng.randf_range(0, 5), rng.randf_range(-3, 3))
		var shade := rng.randf_range(0.75, 1.05)
		_emit(_chips_for(mat), pos + _jitter(size), v, Color(base.r * shade * 0.9, base.g * shade * 0.85, base.b * shade * 0.8))
	# Pieces big enough to see as solid, thrown with what broke them: the harder it was hit, the further they go.
	throw_debris(pos, size, mat, vel, clampi(int(volume * 7.0 * debris), 1, 16), 2.5 + minf(vel.length() * 0.25, 4.0))
	var d := clampi(int(volume * (14 if powder else 8)), 2, 14 if powder else 10)
	for k in d:
		var v := vel * 0.25 + Vector3(rng.randf_range(-2, 2), rng.randf_range(0.3, 2.5), rng.randf_range(-2, 2))
		_emit(dust, pos + _jitter(size), v, base)
	_pocket(pos, clampf(volume * 0.8, 0.2, 0.9), base)


## Dust kicked up where falling rubble lands.
func impact(pos: Vector3, mat: String, strength: float) -> void:
	var base: Color = DUST_COLORS.get(mat, Color(0.7, 0.68, 0.64))
	for k in clampi(int(strength * 2), 1, 6):
		var a := rng.randf() * TAU
		_emit(roll if k % 2 == 0 else dust, pos + Vector3(0, 0.3, 0),
			Vector3(cos(a), 0.25, sin(a)) * rng.randf_range(1.5, 4.0) * minf(strength, 3.0), base)


## A falling section landing hard: a ring of dust rolling out along the ground and, for a big one, a cloud that
## billows up and is pushed out across the street by the falling mass.
func landing(pos: Vector3, mass: float, speed: float) -> void:
	var strength := clampf(mass * speed / 40.0, 0.5, 6.0)
	var base := Color(0.78, 0.74, 0.68)
	var ground := Vector3(pos.x, maxf(pos.y - 1.0, 0.3), pos.z)
	# Most of it rolls out low along the ground in a ring; a few puffs boil up off the top of the heap.
	for k in int(8 + strength * 4):
		var a := rng.randf() * TAU
		_emit(roll, ground + Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(0.3, 1.5),
			Vector3(cos(a), rng.randf_range(0.0, 0.25), sin(a)) * rng.randf_range(3.0, 6.5) * sqrt(strength), base)
	for k in int(2 + strength * 1.5):
		var a := rng.randf() * TAU
		_emit(dust, ground + Vector3(0, 0.8, 0), Vector3(cos(a) * 1.2, rng.randf_range(0.8, 2.2), sin(a) * 1.2) * sqrt(strength), base)
	world.dust_haze = minf(world.dust_haze + 0.001 * strength, HAZE_MAX)
	# Bits of the heap thrown out by the blow, skipping across the street.
	for k in int(2 + strength * 2):
		var a := rng.randf() * TAU
		throw_debris(ground + Vector3(0, 0.5, 0), Vector3(1.5, 0.5, 1.5), "concrete", Vector3(cos(a), 0.6, sin(a)) * rng.randf_range(2.0, 5.0) * sqrt(strength), 1, 1.5)
	hit_hydrants(pos, 1.5 + strength * 0.5)
	_dust_decal(ground, strength)
	if volumes and strength > 2.0:
		var a := rng.randf() * TAU
		_cloud(ground, int(strength), Vector3(cos(a), 0.0, sin(a)) * 1.5 * sqrt(strength))
	if clock > quiet_until:
		recent_landings.append([ground, strength, 0.0])
	# Dust keeps sifting out of a landed section for a second or two after it comes to rest.
	if trickles.size() < 12:
		trickles.append([ground + Vector3(0, 0.6, 0), strength, 1.8])


## A piece hitting the ground: no dust of its own here (the debris code throws that), but it counts toward a surge.
func thud(pos: Vector3, momentum: float) -> void:
	if clock > quiet_until:
		recent_landings.append([Vector3(pos.x, 0.3, pos.z), clampf(momentum / 40.0, 0.0, 3.0), 0.0])


## When a lot comes down in one place at once (a building's floors landing on each other), the air it pushes out
## rolls the dust out along the ground in every direction: a low, fast surge that spreads down the street and slows
## as it goes, before the breeze takes it. One per collapse, not one per piece that lands.
const SURGE_AT := 22.0          # this much landing within SURGE_REACH, inside SURGE_TIME, sets one off
const SURGE_REACH := 12.0
const SURGE_TIME := 1.5
const SURGE_CLOUDS := 4
const SURGE_ROLL := 90

func _check_surge(dt: float) -> void:
	for l in recent_landings:
		l[2] += dt
	recent_landings = recent_landings.filter(func(l): return l[2] < SURGE_TIME)
	for s in surges:
		s[1] += dt
	surges = surges.filter(func(s): return s[1] < 8.0)
	if recent_landings.size() < 4 or not volumes:
		return
	var newest: Array = recent_landings[-1]
	var at := Vector2((newest[0] as Vector3).x, (newest[0] as Vector3).z)
	for s in surges:
		if Vector2(s[0].x, s[0].z).distance_to(at) < SURGE_REACH * 1.5:
			return
	var total := 0.0
	var centre := Vector3.ZERO
	for l in recent_landings:
		if Vector2(l[0].x, l[0].z).distance_to(at) < SURGE_REACH:
			total += l[1]
			centre += (l[0] as Vector3) * l[1]
	if total < SURGE_AT:
		return
	centre /= total
	centre.y = 0.3
	surges.append([centre, 0.0])
	var power := sqrt(total / SURGE_AT)
	var turn := rng.randf() * TAU
	for k in SURGE_CLOUDS:
		var a := turn + TAU * k / SURGE_CLOUDS + rng.randf_range(-0.2, 0.2)
		var out := Vector3(cos(a), 0.0, sin(a))
		_cloud(centre + out * 3.0, 6, out * rng.randf_range(4.5, 6.5) * power, 0.45)
	# The visible front of the surge: a wall of low dust rolling out over the street in every direction.
	for k in int(SURGE_ROLL * power):
		var a := turn + rng.randf() * TAU
		var out := Vector3(cos(a), 0.0, sin(a))
		_emit(roll, centre + out * rng.randf_range(2.0, 6.0), out * rng.randf_range(6.0, 11.0) * power + Vector3(0, rng.randf_range(0.0, 0.6), 0),
			Color(0.74, 0.69, 0.62))
	world.dust_haze = minf(world.dust_haze + 0.012 * power, HAZE_MAX)
	busy = maxf(busy, 4.0)


func _make_hydrants() -> void:
	var body := CylinderMesh.new()
	body.top_radius = 0.13
	body.bottom_radius = 0.16
	body.height = 0.75
	body.radial_segments = 12
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.62, 0.08, 0.05)
	mat.roughness = 0.55
	mat.metallic = 0.3
	body.material = mat
	for at in HYDRANTS:
		var m := MeshInstance3D.new()
		m.mesh = body
		m.position = at + Vector3(0, 0.375, 0)
		add_child(m)
		hydrants.append([at, m, -1.0])
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, -9.8, 0)
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.15
	pm.collision_friction = 0.3
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	pm.scale_curve = _curve([Vector2(0, 0.6), Vector2(1, 1.8)])
	var g := Gradient.new()
	g.set_color(0, Color(0.85, 0.9, 0.95, 0.55))
	g.set_color(1, Color(0.85, 0.9, 0.95, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	var q := QuadMesh.new()
	q.size = Vector2(0.35, 0.35)
	var qm := StandardMaterial3D.new()
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.vertex_color_use_as_albedo = true
	qm.albedo_texture = _soft_dot()
	qm.roughness = 0.1
	qm.metallic_specular = 0.9
	q.material = qm
	water = _system(2400, 1.6, pm, q)


## The block built again: hydrants back, the dust on the street and in the air gone.
func reset_hydrants() -> void:
	for d in dust_decals:
		d[0].queue_free()
	dust_decals.clear()
	for c in clouds:
		c[0].queue_free()
	clouds.clear()
	recent_landings.clear()
	surges.clear()
	for e in scorches:
		e[0].queue_free()
	scorches.clear()
	trickles.clear()
	late_puffs.clear()
	for p in pockets:
		p[0].queue_free()
	pockets.clear()
	if world:
		world.dust_haze = 0.0
	for h in hydrants:
		h[2] = -1.0
		h[1].visible = true
	for f in flashes:
		f[0].queue_free()
	flashes.clear()
	for e in trails:
		(e[0] as Trail3D).emitting = false
		e[1] = null
		e[2] = 0.0
	busy = 0.0
	# What is still in the air (dust, chips, shards, flames, water) goes at once.
	for p in [dust, roll, shards, pop, water, slivers] + chips_by.values() + grit_by.values() + debris_by.values():
		if p != null:
			var on: bool = p.emitting
			p.restart()
			p.emitting = on


## Breaks any hydrant within `reach` of a point: it goes and the water main sprays.
func hit_hydrants(at: Vector3, reach: float) -> void:
	for h in hydrants:
		if h[2] < 0.0 and Vector2(h[0].x - at.x, h[0].z - at.z).length() < reach and at.y < 6.0:
			h[2] = 30.0
			h[1].visible = false
			impact(h[0], "concrete", 2.0)


func _spray(dt: float) -> void:
	for h in hydrants:
		if h[2] <= 0.0:
			continue
		h[2] -= dt
		var strength := clampf(h[2] / 6.0, 0.15, 1.0)
		for k in int(24 * strength):
			var v := Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(8.0, 12.0) * strength, rng.randf_range(-0.8, 0.8))
			water.emit_particle(Transform3D(Basis(), h[0] + Vector3(0, 0.3, 0)), v, Color.WHITE, Color(),
				GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)


var _decal_tex: Texture2D

func _dust_decal(at: Vector3, strength: float) -> void:
	for d in dust_decals:
		if (d[0] as Decal).position.distance_to(at) < 3.0:
			d[2] = minf(d[2] + strength * 0.15, 1.0)
			return
	while dust_decals.size() >= MAX_DUST_DECALS:
		var old: Array = dust_decals.pop_front()
		old[0].queue_free()
	if _decal_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(0.8, 0.76, 0.68, 0.85))
		g.add_point(0.55, Color(0.8, 0.76, 0.68, 0.45))
		g.set_color(g.get_point_count() - 1, Color(0.8, 0.76, 0.68, 0.0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 128
		t.height = 128
		_decal_tex = t
	var d := Decal.new()
	var size := 7.0 + strength * 1.5
	d.size = Vector3(size, 6.0, size)
	d.position = Vector3(at.x, 1.0, at.z)
	d.rotation.y = rng.randf() * TAU
	d.texture_albedo = _decal_tex
	d.albedo_mix = 0.0
	d.upper_fade = 0.2
	d.lower_fade = 0.6
	d.cull_mask = 1 | PieceWorld.STANDING_LAYER
	add_child(d)
	dust_decals.append([d, 0.0, clampf(strength / 4.0, 0.3, 1.0)])


## Soot from a charge: a dark scorch that spreads out over the column and the ground round it in the first half
## second, then stays (until the block is rebuilt). A cube-shaped decal, so it marks every face inside it.
const MAX_SCORCH := 24
var scorches: Array = []        # [Decal, age, full size]
var _scorch_tex: Texture2D

func scorch_mark(at: Vector3, count: int) -> void:
	while scorches.size() >= MAX_SCORCH:
		var old: Array = scorches.pop_front()
		old[0].queue_free()
	if _scorch_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(0.02, 0.018, 0.016, 1.0))
		g.add_point(0.5, Color(0.035, 0.03, 0.027, 0.88))
		g.add_point(0.8, Color(0.09, 0.08, 0.07, 0.4))
		g.set_color(g.get_point_count() - 1, Color(0.12, 0.11, 0.1, 0.0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 128
		t.height = 128
		_scorch_tex = t
	var d := Decal.new()
	d.texture_albedo = _scorch_tex
	# From the ground to a little above the charge, so the soot reaches the street as well as what is left standing.
	var tall := at.y + 2.0
	d.position = Vector3(at.x, tall * 0.5 - 0.3, at.z)
	d.rotation.y = rng.randf() * TAU
	d.normal_fade = 0.0
	d.upper_fade = 0.0
	d.lower_fade = 0.0
	d.albedo_mix = 0.0
	d.size = Vector3(0.5, tall, 0.5)
	add_child(d)
	scorches.append([d, 0.0, (3.8 + 0.4 * sqrt(float(count))) * rng.randf_range(0.85, 1.15)])


func _step_scorch(dt: float) -> void:
	for e in scorches:
		if e[1] > 0.8:
			continue
		e[1] += dt
		var k := clampf(e[1] / 0.6, 0.0, 1.0)
		k = 1.0 - (1.0 - k) * (1.0 - k)
		var d: Decal = e[0]
		var w := lerpf(0.5, e[2], k)
		d.size = Vector3(w, d.size.y, w)
		d.albedo_mix = k


## Dust and grit trailing off a falling section.
func trail(pos: Vector3, mat: String, vel: Vector3) -> void:
	var base: Color = DUST_COLORS.get(mat, Color(0.7, 0.68, 0.64))
	_emit(dust, pos, vel * 0.25 + Vector3(rng.randf_range(-0.6, 0.6), 0.4, rng.randf_range(-0.6, 0.6)), base)
	if rng.randf() < 0.5:
		_emit(_chips_for(mat), pos, vel * 0.6 + Vector3(rng.randf_range(-1.5, 1.5), rng.randf_range(0, 1.5), rng.randf_range(-1.5, 1.5)), base * 0.85)


## A piece cracking under too much load: a little dust and grit falling from underneath it.
func crack(pos: Vector3, mat: String) -> void:
	var base: Color = DUST_COLORS.get(mat, Color(0.7, 0.68, 0.64))
	for k in 3:
		_emit(dust, pos + Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6)), Vector3(rng.randf_range(-0.3, 0.3), -0.4, rng.randf_range(-0.3, 0.3)), base)
	for k in 4:
		_emit(_chips_for(mat), pos + Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5)), Vector3(rng.randf_range(-0.5, 0.5), -1.0, rng.randf_range(-0.5, 0.5)), base * 0.85)


## Haze and grit where things break, so a broken edge or a tumbling chunk sits in a little dust rather than showing
## clean box faces. Three parts, all inside the particle budget:
## - a pocket of lit haze (a small fog volume) lingering a few seconds round each break, nearby breaks feeding one
##   pocket rather than making more;
## - a puff of dust and a few falling grains where each piece tears free (at most POCKET_GRAINS a frame, so a whole
##   storey letting go doesn't flood the budget);
## - a thin trail of dust off chunks still tumbling, a handful sampled each frame.
const MAX_POCKETS := 24
const POCKET_LIFE := 3.5
const POCKET_MERGE := 3.0
const POCKET_GRAINS := 48
var pockets: Array = []            # [FogVolume, FogMaterial, age, strength, where]
var _grains_left := POCKET_GRAINS
var frags: Fragments               # set by main.gd, for dust off tumbling chunks


func break_face(pos: Vector3, size: Vector3, mat: String) -> void:
	if mat == "glass" or Structure.family(mat) == "steel":
		return
	var base: Color = DUST_COLORS.get(mat, Color(0.7, 0.68, 0.64))
	if _grains_left > 0:
		_grains_left -= 1
		for k in 3:
			var a := rng.randf() * TAU
			_emit(dust, pos + _jitter(size) * 0.8, Vector3(cos(a) * 0.6, rng.randf_range(-0.2, 0.4), sin(a) * 0.6), base.lightened(0.1))
		for k in 2:
			_emit(_chips_for(mat), pos + _jitter(size), Vector3(rng.randf_range(-0.4, 0.4), -0.6, rng.randf_range(-0.4, 0.4)), base * 0.85)
	_pocket(pos, clampf(0.3 + size.x * size.y * size.z * 0.5, 0.3, 0.8), base)


func _pocket(at: Vector3, strength: float, base: Color) -> void:
	for p in pockets:
		if (p[4] as Vector3).distance_to(at) < POCKET_MERGE:
			p[3] = minf(p[3] + strength * 0.25, 1.6)
			p[2] = minf(p[2], 1.2)          # fed again: lingers longer
			return
	if pockets.size() >= MAX_POCKETS:
		var old: Array = pockets.pop_front()
		old[0].queue_free()
	var fv := FogVolume.new()
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	fv.size = Vector3(2.6, 2.0, 2.6)
	fv.position = at
	var fm := FogMaterial.new()
	fm.density = 0.0
	var earth := base.lerp(DUST_EARTH, 0.5)
	fm.albedo = earth.lightened(0.3)
	# Fine dust scatters light into itself: enough light of its own that a pocket in a wall's shadow stays a pale
	# grey-brown haze, not a sooty smear, without glowing white in the sun.
	fm.emission = earth * 0.45
	fm.edge_fade = 0.8
	fm.density_texture = noise_pool[rng.randi() % noise_pool.size()]
	fv.material = fm
	add_child(fv)
	pockets.append([fv, fm, 0.0, strength, at])


func _step_pockets(dt: float) -> void:
	for p in pockets.duplicate():
		p[2] += dt
		var t: float = p[2]
		if t > POCKET_LIFE:
			p[0].queue_free()
			pockets.erase(p)
			continue
		# Up fast, then thinning out as it spreads and drifts off on the breeze.
		# Thick enough to swallow the broken edges: the breaking storeys sit in it, soft-edged, and it sinks and
		# spreads into the street cloud below.
		# A light softening round the break (the puffs carry the dust you see): it was thick enough to swallow whole
		# storeys, and two dozen of them together turned a collapse into a bank of fog.
		(p[1] as FogMaterial).density = (0.22 + 0.22 * p[3]) * dust_amount * clampf(t * 4.0, 0.0, 1.0) * (1.0 - smoothstep(1.2, POCKET_LIFE, t))
		var fv: FogVolume = p[0]
		var grow: float = (1.0 + t * 0.35) * (0.8 + 0.4 * float(p[3]))
		fv.size = Vector3(2.6, 2.0, 2.6) * grow
		fv.position = (p[4] as Vector3) + WIND * t * 0.6 + Vector3(0, -t * 0.15, 0)


func _chunk_dust() -> void:
	var awake: Array = frags.awake_list
	if awake.is_empty():
		return
	for n in mini(6, awake.size()):
		var f: Dictionary = awake[rng.randi() % awake.size()]
		# A chunk retired to make room for new ones (Fragments.MAX_ALIVE) stays in the list until the next physics
		# step, with no body.
		if f.still or not (f.body as RID).is_valid():
			continue
		var v: Vector3 = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		if v.length() < 1.5:
			continue
		var tr: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var mat: String = (f.key as String).get_slice(":", 0)
		var base: Color = DUST_COLORS.get(mat, Color(0.7, 0.68, 0.64))
		_emit(dust, tr.origin, -v * 0.08 + Vector3(0, 0.25, 0), base)


## Charges going off together: each one gives a sharp white-yellow pop and throws a ring of dust and grey puffs out
## round the foot of what it stands against, and every group of charges close together gets one brief flash of light
## on the street and one billowing cloud. No flame: a charge is over in a blink, and what stays is the dust.
func charges(list: Array) -> void:
	quiet_until = clock + 1.2
	var groups: Array = []   # [centre, count]
	var marks := 0
	for at in list:
		_pop(at)
		# Spall thrown hard off what the charge sat against: fast, low, far.
		for k in 6:
			var ang := rng.randf() * TAU
			var up := rng.randf_range(0.1, 0.7)
			var sp := rng.randf_range(9.0, 22.0)
			throw_debris(at, Vector3(0.4, 0.4, 0.4), "concrete", Vector3(cos(ang) * (1.0 - up * 0.5), up, sin(ang) * (1.0 - up * 0.5)) * sp, 1, 1.5)
		hit_hydrants(at, 5.0)
		if marks < MAX_SCORCH:
			scorch_mark(at, 1)
			marks += 1
		var joined := false
		for g in groups:
			if (g[0] / g[1]).distance_to(at) < GROUP_RADIUS:
				g[0] += at
				g[1] += 1
				joined = true
				break
		if not joined:
			groups.append([at, 1])
	groups.sort_custom(func(a, b): return a[1] > b[1])
	world.dust_haze = minf(world.dust_haze + 0.0025 * list.size(), HAZE_MAX)
	for k in groups.size():
		var centre: Vector3 = groups[k][0] / groups[k][1]
		_flash(centre, groups[k][1], k < SHADOWED_FLASHES)
		if volumes:
			_cloud(centre, groups[k][1])


## A single charge going off.
func charge(at: Vector3) -> void:
	charges([at])


func _flash(at: Vector3, count: int, shadow: bool) -> void:
	while flashes.size() >= MAX_FLASHES:
		var old: Array = flashes.pop_front()
		old[0].queue_free()
	var l := OmniLight3D.new()
	# White with a touch of yellow, and very bright for its moment: it lights the street for a blink, not a glow.
	l.light_color = Color(1.0, 0.93, 0.78)
	l.light_energy = 22.0 * sqrt(float(count))
	l.omni_range = 24.0 + 4.0 * sqrt(float(count - 1))
	l.omni_attenuation = 1.4
	l.shadow_enabled = shadow
	l.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
	l.light_volumetric_fog_energy = 4.0
	l.position = at + Vector3(0, 1.0, 0)
	add_child(l)
	flashes.append([l, 0.0, l.light_energy])


## What one charge throws: a few hot dots of light that are gone in a fifth of a second, the fast ring of dust
## skimming out along the ground, and grey puffs bursting out low round the base. A moment later a second, slower
## round of darker grey puffs rolls out after them (PUFF_DELAY), so the pop is followed by smoke that billows and
## drifts rather than all of it appearing in one frame.
const POP_DOTS := 5
const RING_PUFFS := 26
const LOW_PUFFS := 8
const LATE_PUFFS := 6
const PUFF_DELAY := 0.12
const MAX_LATE := 96
var late_puffs: Array = []       # [where, seconds until it rolls out]

func _pop(at: Vector3) -> void:
	for k in POP_DOTS:
		var v := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 0.8), rng.randf_range(-1, 1)) * rng.randf_range(0.5, 2.0)
		_emit(pop, at + _jitter(Vector3(0.4, 0.3, 0.4)), v, Color.WHITE)
	for k in RING_PUFFS:
		var a := float(k) / RING_PUFFS * TAU + rng.randf() * 0.2
		_emit(roll, at + Vector3(0, 0.4, 0), Vector3(cos(a), rng.randf_range(0.05, 0.4), sin(a)) * rng.randf_range(2.5, 11), Color(0.76, 0.73, 0.68))
	var foot := Vector3(at.x, maxf(at.y - 0.3, 0.3), at.z)
	for k in LOW_PUFFS:
		var a := rng.randf() * TAU
		_emit(roll, foot + Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(0.2, 0.7),
			Vector3(cos(a), rng.randf_range(0.1, 0.45), sin(a)) * rng.randf_range(1.8, 4.0), _grey(0.68, 0.8))
	if late_puffs.size() < MAX_LATE:
		late_puffs.append([foot, PUFF_DELAY])


## A dust grey somewhere between pale grey and grey-brown, as bright as light..dark allows.
func _grey(dark: float, light: float) -> Color:
	var v := rng.randf_range(dark, light)
	var brown := rng.randf()
	return Color(v, v * lerpf(0.99, 0.93, brown), v * lerpf(0.97, 0.84, brown))


func _step_late_puffs(dt: float) -> void:
	for e in late_puffs:
		e[1] -= dt
		if e[1] > 0.0:
			continue
		for k in LATE_PUFFS:
			var a := rng.randf() * TAU
			_emit(dust, (e[0] as Vector3) + Vector3(cos(a), 0.2, sin(a)) * rng.randf_range(0.3, 1.0),
				Vector3(cos(a) * rng.randf_range(0.8, 2.0), rng.randf_range(0.4, 1.3), sin(a) * rng.randf_range(0.8, 2.0)), _grey(0.5, 0.66))
	late_puffs = late_puffs.filter(func(e): return e[1] > 0.0)


## Dust drifts on a light breeze along the street.
const WIND := Vector3(0.45, 0.0, 0.2)

func _cloud(at: Vector3, count := 1, push := Vector3.ZERO, flat := 1.0) -> void:
	while clouds.size() >= MAX_CLOUDS:
		var old: Array = clouds.pop_front()
		old[0].queue_free()
	var fv := FogVolume.new()
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	fv.size = Vector3.ONE
	fv.position = at + Vector3(0, 1.0, 0)
	var fm := FogMaterial.new()
	fm.density = 0.0
	fm.albedo = Color(0.64, 0.58, 0.5)
	fm.height_falloff = 0.25     # thickest low down, where the dust is
	fm.edge_fade = 0.7
	fm.density_texture = noise_pool[rng.randi() % noise_pool.size()]
	fv.material = fm
	add_child(fv)
	# A bigger group throws up a bigger cloud.
	var grow := rng.randf_range(5.5, 8.0) * (1.0 + 0.3 * log(float(count)))
	if flat < 1.0:
		fm.height_falloff = 0.5      # thick at the ground, thin above: it hugs the street
		fm.albedo = Color(0.66, 0.61, 0.54)
	clouds.append([fv, fm, 0.0, grow, at, push, flat])


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_draw(dt)
	Perf.add("fx.draw", Time.get_ticks_usec() - t0)


func _frame_draw(dt: float) -> void:
	clock += dt
	_frame_ms = lerpf(_frame_ms, dt * 1000.0 / maxf(Engine.time_scale, 0.01), 0.1)
	throttle = 1.0 if steady or _frame_ms < 20.0 else (0.6 if _frame_ms < 33.0 else 0.3)
	_spray(dt)
	if not recent_landings.is_empty() or not surges.is_empty():
		_check_surge(dt)
	_step_trails(dt)
	if not late_puffs.is_empty():
		_step_late_puffs(dt)
	_grains_left = POCKET_GRAINS
	if not pockets.is_empty():
		_step_pockets(dt)
	if frags != null:
		_chunk_dust()
	if not scorches.is_empty():
		_step_scorch(dt)
	for t in trickles:
		t[2] -= dt
		if rng.randf() < 0.5 * t[2]:
			var a := rng.randf() * TAU
			_emit(dust, t[0] + Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(0.3, 1.5) * sqrt(t[1]),
				Vector3(cos(a) * 0.4, rng.randf_range(0.1, 0.5), sin(a) * 0.4), Color(0.78, 0.74, 0.68))
	if not trickles.is_empty():
		trickles = trickles.filter(func(t): return t[2] > 0.0)
	for d in dust_decals:
		d[1] += dt
		(d[0] as Decal).albedo_mix = clampf(d[1] / 6.0, 0.0, 1.0) * 0.7 * d[2]
	# While things are breaking the height field is drawn again every frame (one small depth view from above); once
	# the rubble has been still for a while it keeps the last one. (Nudging it doesn't redraw it: Godot only does
	# that when it moves by more than a texel.)
	if busy > 0.0:
		busy -= dt
		if height.update_mode != GPUParticlesCollisionHeightField3D.UPDATE_MODE_ALWAYS:
			height.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_ALWAYS
	elif height.update_mode != GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED:
		height.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	for f in flashes.duplicate():
		f[1] += dt
		var l: OmniLight3D = f[0]
		# Gone in about a quarter of a second: bright for a blink, then nothing.
		l.light_energy = f[2] * exp(-f[1] * 18.0)
		if l.shadow_enabled and f[1] > SHADOW_FOR:
			l.shadow_enabled = false
		if f[1] > 0.3:
			l.queue_free()
			flashes.erase(f)
	for c in clouds.duplicate():
		c[2] += dt
		if c[2] > CLOUD_LIFE:
			c[0].queue_free()
			clouds.erase(c)
			continue
		var t: float = c[2]
		var s := lerpf(2.0, c[3], 1.0 - exp(-t * 0.7))
		var fv: FogVolume = c[0]
		var flat: float = c[6]
		fv.size = Vector3(s * 1.4, s * 0.75 * flat, s * 1.4)
		# Pushed out at first by whatever threw it up, then carried on the breeze.
		var push: Vector3 = c[5]
		var drift := push * (1.0 - exp(-t * 0.6)) / 0.6 + WIND * t
		# Rises a little at first, then sinks as the dust in it settles out.
		fv.position = c[4] + drift + Vector3(0, (s * 0.22 + minf(t, 3.0) * 0.12 - maxf(t - 3.0, 0.0) * 0.08) * flat, 0)
		var fm: FogMaterial = c[1]
		# Thin from the start and thinning fast after the first few seconds: a soft haze inside the puffs, not a wall.
		fm.density = (0.2 if flat >= 1.0 else 0.15) * dust_amount * clampf(t * 4.0, 0.0, 1.0) * exp(-maxf(t - 2.5, 0.0) * 0.3)
