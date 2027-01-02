class_name Cables
extends Node3D
## Electrical infrastructure, ported from src/stress/cables.ts of the web version: power lines strung between the
## wooden poles round the square and down to the buildings (the wiring inside the buildings is not drawn: wiring.gd
## follows it through the structure). A cable is tied to two pieces and follows them. It sags between them while they stay put; when
## they move apart further than the cable can stretch, or one of them is blown away, it rips with a blue-white arc, and
## the loose end swings down and lies on the ground, still crackling for a while. A pole's transformer that comes down
## goes up in a bigger flash.
##
## Cables don't take part in the rigid-body physics: an intact one is a sagging curve between its two ends, and a broken
## one is a short chain of points moved by gravity and kept at its length (Verlet), which is cheap and swings
## convincingly. All of them are drawn as thin cylinders in one multimesh; only the cables whose ends are moving (and the
## swinging ropes) are worked out again each frame, the rest keep the shape they were given when the block was built.

## Segments an intact cable is drawn with, and points in a broken one.
const SEG := 12
const ROPE := 9
## How far past its slack length a cable stretches before it rips.
const STRETCH := 1.12
## Height of the crossarm on a pole.
const ARM_Y := 7.6
## The ropes move in fixed steps of this long, however fast frames come, so they swing the same at any frame rate.
const STEP := 1.0 / 60.0

## Spans between poles (indices into Buildings.POLES), each strung with three wires.
const SPANS := [[0, 1], [1, 2], [0, 3], [3, 4]]
## Service drops from a pole's crossarm to a building: the pole, and a point on the building's face.
const DROPS := [
	{"pole": 0, "at": Vector3(-16, 8, -8.9)}, {"pole": 1, "at": Vector3(8, 7, -18.5)}, {"pole": 2, "at": Vector3(19.1, 6, -2)},
	{"pole": 3, "at": Vector3(-19.6, 5, 13)}, {"pole": 4, "at": Vector3(2, 11, 22.6)},
]


## Where one end of a cable is tied: a piece (its index in the piece world), and the point on it relative to its centre
## as built, before it turned.
class End:
	var i: int
	var off: Vector3

	func _init(index: int, offset: Vector3) -> void:
		i = index
		off = offset


## After a cable rips: the chain of points from the end still tied (if any) to the free end. q holds where each point
## was a step ago, so the difference is its speed.
class Rope:
	var p := PackedVector3Array()
	var q := PackedVector3Array()
	var pinned: End = null
	var crackle := 0.2
	var until := 0.0
	var still := 0          # steps in a row it has barely moved
	var asleep := false
	var drawn := false      # a draped conduit: drawn where it hangs, and the pin it was drawn from
	var last_pin := Vector3.ZERO


class Cable:
	var a: End
	var b: End
	var kind := ""          ## "span", "drop" or "conduit"
	var rest := 0.0         ## its length when slack: a little more than the distance between its ends as built
	var thick := 0.0
	var broken := false
	var rope: Rope = null
	var slot := 0           ## its first instance in the multimesh (each cable owns SEG of them)
	var stale := false      ## an end was moving last frame: draw it once more after it comes to rest
	var building := -1      ## the structure it feeds (a service drop) or runs through (conduit), or -1


var pw: PieceWorld
var fx: Fx                  # the block's effects, for the transformer's smoke (found beside us; may be null)
var fire: Fire              # what burns (main.gd sets it; may be null): arcs can set fabric and timber alight
var cables: Array[Cable] = []
var mm: MultiMesh
var buf := PackedFloat32Array()
var _live := false          # true once the block's cables are built and drawn the first time
var sparks: GPUParticles3D
var glow: GPUParticles3D
var lights: Array = []      # [OmniLight3D, age, peak energy], used in turn
var next_light := 0
var transformer := -1       # index of the transformer piece, or -1
var transformer_gone := false
var clock := 0.0
var acc := 0.0
var rng := RandomNumberGenerator.new()
## How many cables have ripped since the block was built.
var ripped := 0
## Buildings still on the grid: fed by an intact service drop from a pole whose transformer still stands. Broken
## wiring in a live building keeps arcing in the rubble (wiring.gd); when its drop rips or the transformer goes, the
## building goes dark (its lights and lit windows flicker out) and the sparks stop.
var live := {}              # structure index -> true while it has power
var _live_check := 0.0
signal power_lost(building: int)


## Strings the cables for a newly built block. plan, for a seeded map (generator.gd), gives its spans, service drops
## and which pole carries the transformer; empty, the classic block's.
var transformer_pole := Buildings.TRANSFORMER_POLE
var transformer_at := Buildings.POLES[Buildings.TRANSFORMER_POLE]

func build(world: PieceWorld, plan := {}) -> void:
	pw = world
	rng.seed = 11
	cables.clear()
	ripped = 0
	transformer = -1
	transformer_gone = false
	# The block's effects live beside us (main.gd adds both); the transformer's smoke goes on its dust.
	if get_parent():
		for c in get_parent().get_children():
			if c is Fx:
				fx = c
	var poles: Array[Structure] = []
	for s in pw.structures:
		if s.name == "pole":
			poles.append(s)
	_dress_poles(poles)
	var all := pw.pieces
	# The point on top of a pole's crossarm, `along` metres from its middle.
	var arm := func(k: int, along: float) -> End:
		if k >= poles.size():
			return null
		for p in poles[k].pieces:
			if p.kind == "beam":
				return _tie(poles[k].pieces, p.pos + Vector3(along, p.size.y / 2 + 0.02, 0))
		return null
	var spans: Array = plan.get("spans", SPANS)
	var drops: Array = plan.get("drops", DROPS)
	transformer_pole = plan.get("transformer", Buildings.TRANSFORMER_POLE)
	var pole_at: Array = plan.get("poles", Buildings.POLES)
	if transformer_pole < pole_at.size():
		transformer_at = pole_at[transformer_pole]
	for sp in spans:
		for along in [-0.95, 0.0, 0.95]:
			_add(arm.call(sp[0], along), arm.call(sp[1], along), 1.03, 0.022, "span")
	for d in drops:
		var end: End = _tie(all, d.at)
		var drop := _add(arm.call(d.pole, 0.5), end, 1.06, 0.03, "drop")
		if drop:
			drop.building = pw.owner_of[end.i]
	if transformer_pole < poles.size():
		for p in poles[transformer_pole].pieces:
			if p.mat == "steel":
				transformer = pw.index_of_id[p.id]
				break
	_make_drawing()
	_make_effects()
	# Draw every cable once in the shape it has as built; after this only the ones that move are drawn again.
	_live = false
	for c in cables:
		_draw_intact(c)
	mm.buffer = buf
	_live = true
	_update_power()


## The piece nearest a point, from a list, and the point relative to it (or null when none is within reach).
func _tie(list: Array[Structure.Piece], at: Vector3) -> End:
	var best: Structure.Piece = null
	var d := INF
	for p in list:
		var o := ((at - p.pos).abs() - p.size / 2).max(Vector3.ZERO)
		var k := o.length_squared()
		if k < d:
			d = k
			best = p
	if best == null or d >= 1.5:
		return null
	return End.new(pw.index_of_id[best.id], at - best.pos)


func _add(a: End, b: End, slack: float, thick: float, kind: String) -> Cable:
	if a == null or b == null:
		return null
	var len := (pw.pieces[a.i].pos + a.off).distance_to(pw.pieces[b.i].pos + b.off)
	if len < 0.5:
		return null
	var c := Cable.new()
	c.a = a
	c.b = b
	c.rest = len * slack
	c.thick = thick
	c.kind = kind
	c.slot = cables.size() * SEG
	cables.append(c)
	return c


## How many cables of a kind are strung (for tests).
func count(kind := "") -> int:
	var n := 0
	for c in cables:
		if kind == "" or c.kind == kind:
			n += 1
	return n


func broken_count() -> int:
	var n := 0
	for c in cables:
		if c.broken:
			n += 1
	return n


func _make_drawing() -> void:
	# An open-ended five-sided tube one metre long and one metre in radius; each instance squeezes it to the cable's
	# thickness and stretches it to the segment's length. Five sides are plenty for something a few centimetres across.
	var tube := CylinderMesh.new()
	tube.top_radius = 1.0
	tube.bottom_radius = 1.0
	tube.height = 1.0
	tube.radial_segments = 5
	tube.rings = 1
	tube.cap_top = false
	tube.cap_bottom = false
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.055, 0.052, 0.05)   # dark rubber sheathing
	mat.roughness = 0.5
	mat.metallic = 0.1
	tube.material = mat
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = tube
	mm.instance_count = cables.size() * SEG
	# A fixed box round the whole block, so Godot doesn't work out the bounds again every time the cables move.
	mm.custom_aabb = AABB(Vector3(-200, -10, -200), Vector3(400, 120, 400))
	buf.resize(mm.instance_count * 12)
	buf.fill(0.0)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)


func _make_effects() -> void:
	# Sparks: tiny white-hot dots thrown out fast, falling under gravity and bouncing off the street (the collision box
	# in fx.gd), shrinking to nothing in a fraction of a second.
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	pm.scale_curve = _curve([Vector2(0, 1), Vector2(0.6, 0.8), Vector2(1, 0)])
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.35
	pm.collision_friction = 0.4
	pm.lifetime_randomness = 0.75     # lifetimes of 0.15 to 0.6 s, as in the web version
	sparks = _system(1500, 0.6, pm, 0.07, Color(3.0, 3.0, 3.0))
	sparks.collision_base_size = 0.02
	# The white-hot core of an arc: a few soft blobs of light that are gone in a blink.
	var gm := ParticleProcessMaterial.new()
	gm.gravity = Vector3.ZERO
	gm.scale_min = 0.6
	gm.scale_max = 1.0
	gm.scale_curve = _curve([Vector2(0, 1), Vector2(1, 0.2)])
	gm.lifetime_randomness = 0.5
	glow = _system(200, 0.16, gm, 0.7, Color(2.0, 2.2, 2.6))
	# The flashes that light the street: three lights used in turn, like the web version's.
	for k in 3:
		var l := OmniLight3D.new()
		l.light_color = Color(0.62, 0.77, 1.0)
		l.light_energy = 0.0
		l.omni_range = 16.0
		l.omni_attenuation = 1.4
		l.light_volumetric_fog_energy = 0.5     # a glint in the dust, not a blue glow through all of it
		l.visible = false
		add_child(l)
		lights.append([l, 1.0, 0.0])


func _system(amount: int, life: float, pm: ParticleProcessMaterial, size: float, bright: Color) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.interpolate = true
	p.process_material = pm
	p.visibility_aabb = AABB(Vector3(-200, -10, -200), Vector3(400, 120, 400))
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	# Emit nothing by itself: every particle comes from emit_particle() where a cable arcs (as in fx.gd).
	p.amount_ratio = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	# Unshaded, added on top of what is behind, and far brighter than white, so the glow pass makes them bloom.
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	m.albedo_color = bright
	q.material = m
	p.draw_pass_1 = q
	add_child(p)
	return p


func _curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for pt in points:
		c.add_point(pt)
	var t := CurveTexture.new()
	t.curve = c
	return t


func _soft_dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	return t


## An electric arc: a burst of fast blue-white sparks and a white-hot core (the web version's fx.arc()).
func arc(at: Vector3, n: int) -> void:
	if fire:
		fire.spark(at, n)
	var flags := GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY | GPUParticles3D.EMIT_FLAG_COLOR
	for k in n:
		var a := rng.randf() * TAU
		var up := rng.randf() * 1.2 - 0.2
		var sp := 4.0 + rng.randf() * 9.0
		var w := 0.7 + rng.randf() * 0.3
		sparks.emit_particle(Transform3D(Basis(), at), Vector3(cos(a) * sp, up * sp, sin(a) * sp), Color(0.7 * w, 0.85 * w, 1.0), Color(), flags)
	# A bigger arc has a bigger core: more blobs, spread further.
	var spread := 0.3 + n / 200.0
	for k in maxi(2, roundi(n / 10.0)):
		var j := Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5) * spread
		glow.emit_particle(Transform3D(Basis(), at + j), Vector3.ZERO, Color(0.85, 0.92, 1.0), Color(), flags)


## Steel scraping and striking concrete or steel: a spray of orange sparks, without an electric arc's glow.
func grind(at: Vector3, n: int, dir := Vector3.ZERO) -> void:
	var flags := GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY | GPUParticles3D.EMIT_FLAG_COLOR
	for k in n:
		var a := rng.randf() * TAU
		var sp := 3.0 + rng.randf() * 7.0
		var w := 0.7 + rng.randf() * 0.3
		var v := Vector3(cos(a) * sp, rng.randf_range(0.2, 1.0) * sp, sin(a) * sp) + dir * 0.4
		sparks.emit_particle(Transform3D(Basis(), at), v, Color(1.0 * w, 0.55 * w, 0.18 * w), Color(), flags)


## A flash of blue-white light that lights the street for a moment.
func flash(at: Vector3, color: Color, energy: float, reach: float, shadows := false) -> void:
	var f: Array = lights[next_light % lights.size()]
	next_light += 1
	var l: OmniLight3D = f[0]
	l.position = at
	l.light_color = color
	l.omni_range = reach
	l.shadow_enabled = shadows
	l.light_energy = energy
	l.visible = true
	f[1] = 0.0
	f[2] = energy


## Whether a piece is still there and not moving: never knocked loose, or fallen and come to rest (Jolt put it to sleep).
func _at_rest(i: int) -> bool:
	if not pw.alive[i]:
		return false
	return not pw.moving[i] or PhysicsServer3D.body_get_state(pw.bodies[i], PhysicsServer3D.BODY_STATE_SLEEPING)


## Where a point on a piece is now, or null when the piece is gone.
func _end_at(e: End) -> Variant:
	if not pw.alive[e.i]:
		return null
	return pw.transform_of(e.i) * e.off


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_draw(dt)
	Perf.add("cables.draw", Time.get_ticks_usec() - t0)


func _frame_draw(dt: float) -> void:
	if pw == null or not is_instance_valid(pw):
		return
	clock += dt
	var changed := false
	for c in cables:
		if c.broken:
			continue
		var ia := c.a.i
		var ib := c.b.i
		# Both ends at rest: nothing can have changed since it was last drawn (once more after they settle, so it
		# ends up exactly where they came to rest).
		var resting := _at_rest(ia) and _at_rest(ib)
		if resting and not c.stale:
			continue
		c.stale = not resting
		var pa = _end_at(c.a)
		var pb = _end_at(c.b)
		var len := INF if pa == null or pb == null else (pa as Vector3).distance_to(pb)
		if len > c.rest * STRETCH:
			_rip(c, pa, pb)
		else:
			_draw_intact(c, pa, pb)
		changed = true
	# The ropes move in fixed steps; a long frame takes a few (at most four, so a stall doesn't snowball).
	acc = minf(acc + dt, STEP * 4)
	var steps := 0
	while acc >= STEP:
		acc -= STEP
		steps += 1
	for c in cables:
		if c.broken and _swing(c, steps, dt):
			changed = true
	_watch_transformer()
	_live_check -= dt
	if _live_check <= 0.0:
		_live_check = 0.25
		_update_power()
	for f in lights:
		if f[1] > 0.5:
			continue
		f[1] += dt
		var l: OmniLight3D = f[0]
		l.light_energy = f[2] * exp(-f[1] * 10.0)
		if f[1] > 0.5:
			l.light_energy = 0.0
			l.visible = false


func _update_power() -> void:
	var now := {}
	if not transformer_gone:
		for c in cables:
			if c.kind == "drop" and not c.broken and c.building >= 0 and pw.alive[c.a.i]:
				now[c.building] = true
	for k in live:
		if not now.has(k):
			power_lost.emit(k)
	live = now


## A transformer knocked off its pole, or blown apart, goes up in a big flash and smokes.
func _watch_transformer() -> void:
	if transformer < 0 or transformer_gone:
		return
	var at := Vector3.ZERO
	if not pw.alive[transformer]:
		var P: Vector2 = transformer_at
		at = Vector3(P.x, ARM_Y - 1.2, P.y)
	elif pw.moving[transformer]:
		at = pw.transform_of(transformer).origin
		if at.y >= ARM_Y - 1.6:
			return
	else:
		return
	transformer_gone = true
	arc(at, 160)
	if fire:
		# The oil and insulation in it go up in a ball of flame as it bursts.
		fire.fireball(at, 0.6)
	flash(at, Color(0.62, 0.77, 1.0), 40.0, 30.0, true)
	if fx:
		# Smoke from the burst oil and insulation: dark grey puffs on the effects' dust (fx.gd draws and moves them).
		for k in 18:
			var g := rng.randf_range(0.16, 0.3)
			var v := Vector3(rng.randf_range(-0.75, 0.75), rng.randf_range(1.0, 3.5), rng.randf_range(-0.75, 0.75))
			fx._emit(fx.dust, at + Vector3(rng.randf_range(-0.75, 0.75), rng.randf(), rng.randf_range(-0.75, 0.75)), v, Color(g, g * 0.97, g * 0.93))


## A cable rips: sparks where it let go, and the rest hangs from whichever end is still tied, as a swinging chain.
func _rip(c: Cable, pa, pb) -> void:
	c.broken = true
	ripped += 1
	# It lets go at the end that moved (or was blown away); the other end keeps hold.
	var ok_a := pa != null
	var ok_b := pb != null
	var keep_a := ok_a and (not ok_b or rng.randf() < 0.5)
	var held: End = c.a if keep_a else (c.b if ok_b else null)
	# A gone end has no place now: use where it was as built, which is near enough for where the chain starts.
	var a: Vector3 = pa if ok_a else pw.pieces[c.a.i].pos + c.a.off
	var b: Vector3 = pb if ok_b else pw.pieces[c.b.i].pos + c.b.off
	var from := a if keep_a else b
	var to := b if keep_a else a
	var r := Rope.new()
	r.p.resize(ROPE)
	r.q.resize(ROPE)
	for k in ROPE:
		var t := float(k) / (ROPE - 1)
		r.p[k] = from + (to - from) * t * 0.92
		r.q[k] = r.p[k]
	r.pinned = held
	r.until = clock + 5.0 + rng.randf() * 5.0
	c.rope = r
	var tip := r.p[ROPE - 1]
	arc(tip, 40)
	if rng.randf() < 0.5:
		flash(tip, Color(0.66, 0.8, 1.0), 10.0, 14.0)


## Moves a broken cable's chain on and draws it. Its free end crackles for a few seconds after it rips. Returns whether
## it was drawn again.
func _swing(c: Cable, steps: int, dt: float) -> bool:
	var r := c.rope
	if r.pinned and not pw.alive[r.pinned.i]:
		r.pinned = null
		r.asleep = false
		r.still = 0
	# A rope lying still sleeps, until the piece it hangs from starts moving.
	if r.asleep and r.pinned and not _at_rest(r.pinned.i):
		r.asleep = false
		r.still = 0
	# Live: wiring inside a building still on the grid, or a downed line still hanging from a pole (its loose end
	# lies in the street, live, until the transformer goes).
	var powered: bool = (c.kind == "conduit" and live.has(c.building)) or (c.kind != "conduit" and not transformer_gone
		and r.pinned != null and pw.alive[r.pinned.i] and pw.structures[pw.owner_of[r.pinned.i]].name == "pole")
	if clock < r.until or powered:
		r.crackle -= dt
		if r.crackle <= 0:
			if powered and clock >= r.until:
				# Live wiring lying in the rubble: a burst of sparks every so often, now and then a blue-white flash.
				r.crackle = 0.4 + rng.randf() * 2.2
				var tip := r.p[ROPE - 1]
				arc(tip, 8 + rng.randi() % 18)
				if rng.randf() < 0.25:
					flash(tip, Color(0.66, 0.8, 1.0), 3.0 + rng.randf() * 3.0, 7.0)
			else:
				r.crackle = 0.15 + rng.randf() * 0.8
				arc(r.p[ROPE - 1], 6 + rng.randi() % 10)
	if c.kind == "conduit":
		return _drape(c)
	if r.asleep:
		return false
	var seg := c.rest / (ROPE - 1)
	var g := 9.8 * STEP * STEP
	var pin = _end_at(r.pinned) if r.pinned else null
	var moved := 0.0
	# Conduit inside a building swings out of sight under the rubble: fewer passes are plenty for it. A slow frame
	# moves a rope two steps at most (a rope swinging a little slower for a moment can't be seen; the time can).
	var passes := 3 if c.kind == "conduit" else 6
	for s in mini(steps, 2):
		for k in ROPE:
			if k == 0 and pin != null:
				r.p[0] = pin
				r.q[0] = pin
				continue
			var x := r.p[k]
			r.p[k] = x + (x - r.q[k]) * 0.985 + Vector3(0, -g, 0)
			r.q[k] = x
		# Keep each link at its length: nudge both ends of it together (only the free one, at the tied end).
		for it in passes:
			for k in ROPE - 1:
				var d := r.p[k + 1] - r.p[k]
				var l := maxf(d.length(), 1e-6)
				var f := d * ((l - seg) / l)
				var wa := 0.0 if k == 0 and pin != null else 0.5
				r.p[k] += f * wa
				r.p[k + 1] -= f * (1.0 - wa)
		# Lying on the ground: no lower than its own thickness, and the ground holds it back.
		for k in ROPE:
			var p := r.p[k]
			if p.y < 0.04:
				p.y = 0.04
				r.p[k] = p
				var q := r.q[k]
				r.q[k] = Vector3(p.x * 0.4 + q.x * 0.6, q.y, p.z * 0.4 + q.z * 0.6)
		for k in ROPE:
			moved = maxf(moved, r.p[k].distance_squared_to(r.q[k]))
	# Once it has barely moved (under 2 mm a step) for half a second, it lies still for good: this
	# also stops the slow creep of a chain whose hanging part keeps tugging the part lying on the street.
	if steps > 0:
		r.still = r.still + steps if moved < 4e-6 else 0
		if r.still >= 30 and (r.pinned == null or _at_rest(r.pinned.i)):
			r.asleep = true
	for k in SEG:
		if k < ROPE - 1:
			_segment(c.slot + k, r.p[k], r.p[k + 1], c.thick)
		else:
			_hide(c.slot + k)
	return true


## Conduit torn inside a building isn't swung like an outside line (there are dozens at once, mostly out of sight
## under the rubble, and swinging them all cost more than a tenth of each frame): it hangs straight down from the end
## still tied, lies along the ground past that, and is drawn again only when that end moves.
func _drape(c: Cable) -> bool:
	var r := c.rope
	var pin = _end_at(r.pinned) if r.pinned else null
	if pin == null:
		if r.drawn:
			return false
		for k in ROPE:
			var q := r.p[k]
			q.y = 0.04
			r.p[k] = q
	else:
		var at: Vector3 = pin
		if r.drawn and at.distance_to(r.last_pin) < 0.05:
			return false
		r.last_pin = at
		var dir := Vector3(r.p[ROPE - 1].x - r.p[0].x, 0, r.p[ROPE - 1].z - r.p[0].z)
		dir = dir.normalized() if dir.length() > 0.01 else Vector3.RIGHT
		var seg := c.rest / (ROPE - 1)
		var drop := maxf(at.y - 0.04, 0.0)
		for k in ROPE:
			var l := seg * k
			if l <= drop:
				r.p[k] = at + Vector3(0, -l, 0) + dir * l * 0.12
			else:
				r.p[k] = Vector3(at.x, 0.04, at.z) + dir * (drop * 0.12 + (l - drop))
	r.drawn = true
	for k in SEG:
		if k < ROPE - 1:
			_segment(c.slot + k, r.p[k], r.p[k + 1], c.thick)
		else:
			_hide(c.slot + k)
	return true


## Draws an intact cable: a parabola that sags so its arc is as long as the cable's slack length.
func _draw_intact(c: Cable, pa = null, pb = null) -> void:
	var a: Vector3 = pa if pa != null else pw.transform_of(c.a.i) * c.a.off
	var b: Vector3 = pb if pb != null else pw.transform_of(c.b.i) * c.b.off
	var len := a.distance_to(b)
	# Sag of a parabola whose arc is the cable's slack length over the gap: s = √(3·L·(R − L) / 8).
	var sag := sqrt(maxf(0.0, 3.0 * len * (c.rest - len) / 8.0))
	var prev := a
	for k in range(1, SEG + 1):
		var t := float(k) / SEG
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		_segment(c.slot + k - 1, prev, p, c.thick)
		prev = p


## One straight piece of cable from one point to the next, as a thin cylinder, written straight into the multimesh's
## buffer (twelve numbers an instance: the three rows of its basis, each followed by one coordinate of its position).
func _segment(s: int, a: Vector3, b: Vector3, thick: float) -> void:
	var d := b - a
	var l := d.length()
	if l < 1e-4:
		_hide(s)
		return
	var y := d / l
	# Two directions across the cable, at right angles to it and to each other.
	var u := y.cross(Vector3.UP if absf(y.y) < 0.99 else Vector3.RIGHT).normalized()
	var w := u.cross(y)
	var X := u * thick
	var Y := y * (l * 1.02)
	var Z := w * thick
	var o := (a + b) * 0.5
	if _live:
		# After the block is built, only the segments that change are sent, one by one: sending the whole buffer
		# again every frame (3,000 segments) was most of what the cables cost while things fell.
		mm.set_instance_transform(s, Transform3D(Basis(X, Y, Z), o))
		return
	var i := s * 12
	buf[i] = X.x; buf[i + 1] = Y.x; buf[i + 2] = Z.x; buf[i + 3] = o.x
	buf[i + 4] = X.y; buf[i + 5] = Y.y; buf[i + 6] = Z.y; buf[i + 7] = o.y
	buf[i + 8] = X.z; buf[i + 9] = Y.z; buf[i + 10] = Z.z; buf[i + 11] = o.z


## An unused instance: squeezed to nothing.
func _hide(s: int) -> void:
	if _live:
		mm.set_instance_transform(s, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		return
	var i := s * 12
	for k in 12:
		buf[i + k] = 0.0


## The poles drawn in their own material: one weathered round log (the painted "pole" surface, World.mats.pole), with
## its grain running up the post and its edges rounded so far that the square physics box reads round, where the
## building timber's boards would run across a post and show a few huge, stretched planks. The poles' slots move to a
## MultiMesh of their own; everything that moves or tints a piece goes through slot_mm and slot_i, so the poles fall
## and break just as before.
func _dress_poles(poles: Array[Structure]) -> void:
	if pw.world == null or not pw.world.mats.has("pole"):
		return
	var idx := PackedInt32Array()
	for s in poles:
		for p in s.pieces:
			var i: int = pw.index_of_id.get(p.id, -1)
			if i >= 0 and p.mat == "wood" and pw.slot_mm[i] != null:
				idx.append(i)
	if idx.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = idx.size()
	for k in idx.size():
		var i := idx[k]
		var old: MultiMesh = pw.slot_mm[i]
		var j: int = pw.slot_i[i]
		mm.set_instance_transform(k, old.get_instance_transform(j))
		mm.set_instance_color(k, old.get_instance_color(j))
		mm.set_instance_custom_data(k, old.get_instance_custom_data(j))
		# The old slot shrinks to nothing out of sight.
		old.set_instance_transform(j, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
		pw.slot_mm[i] = mm
		pw.slot_i[i] = k
	var was := pw.get_node_or_null("PolePosts")
	if was:
		was.name = "PolePostsOld"
		was.queue_free()
	var mi := MultiMeshInstance3D.new()
	mi.name = "PolePosts"
	mi.multimesh = mm
	mi.material_override = pw.world.mats.pole
	pw.add_child(mi)
