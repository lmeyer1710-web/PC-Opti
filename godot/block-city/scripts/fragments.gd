class_name Fragments
extends Node3D
## Jagged broken chunks. When a charge or a hard landing smashes a piece of concrete, brick or stone, it breaks into a
## few rough, sharp-edged lumps instead of vanishing into dust: each one a real Jolt body that tumbles, piles up and
## then hardens into still rubble like everything else.
##
## The shapes are made once when the game starts (pre-fractured, so breaking costs nothing at the time): a box with
## a handful of random flat cuts taken off it, the way concrete spalls. Each shape is drawn with one multimesh per
## material and uses the same painted textures as the pieces.

const SHAPES := 12
const MAX_ALIVE := 900            # fragments kept at once; the oldest shrink away past this
const SETTLE_SPEED := 0.22
const SETTLE_TIME := 0.7
const MAX_AGE := 10.0             # a chunk still rocking after this long is made still where it is
## The most chunks made in one physics step. A hundred charges at once smash a thousand pieces; past this the rest
## turn to dust and chips only, which costs nothing on the processor.
const SPAWN_PER_STEP := 90
const MATS := ["concrete", "brick", "stone", "wood", "brick_buff", "brick_dark", "sandstone", "granite", "precast"]
## Wood breaks across the grain into long splinters: the same chunk shapes stretched along one axis.
const SPLINTER := Vector3(0.38, 0.38, 2.4)

var world: World
var space: RID
var hulls: Array = []             # [points (PackedVector3Array), mesh]
var shape_cache := {}             # "shape:scale" -> RID
var mms := {}                     # "mat:shape" -> MultiMesh
var rebar_mms := {}               # "concrete:shape" -> MultiMesh of the bars sticking out of that shape
const REBAR_SHAPES := 5
var free_slots := {}              # "mat:shape" -> PackedInt32Array of unused instances
var live: Array = []              # {body, key, slot, scale, calm, still, age}
var awake_list: Array = []        # the entries of live still moving (checked on alternate steps, half at a time)
var spawned_step := 0
var spawned_this_step := 0
var rng := RandomNumberGenerator.new()
var stats := {"spawned": 0, "awake": 0, "hits": 0}
## The block's pieces, for chunks flying into them (set by main.gd whenever the block is built).
var pw: PieceWorld
## A chunk faster than this (m/s) reports what it hits: flying debris cracks and knocks loose what it strikes and
## breaks windows across the street. Slower than HIT_STOP it stops reporting (it can't hurt anything any more).
const HIT_SPEED := 5.0
const HIT_STOP := 3.0


## Brick comes apart along its mortar: whole bricks and small clusters of them, nearly square-edged (only their
## corners chipped). These hulls follow the jagged ones in `hulls`.
func hull_of(mat: String, k: int) -> int:
	return k + SHAPES if Structure.family(mat) == "brick" else k


func setup(w: World) -> void:
	world = w
	space = get_world_3d().space
	rng.seed = 1234
	for k in SHAPES:
		hulls.append(_make_hull())
	for k in SHAPES:
		hulls.append(_make_hull(true))
	var per := int(MAX_ALIVE / float(SHAPES)) + 40
	for m in MATS:
		for k in SHAPES:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = hulls[hull_of(m, k)][1]
			mm.instance_count = per
			var slots := PackedInt32Array()
			for i in per:
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
				slots.append(per - 1 - i)
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = world.mats[m]
			add_child(mi)
			mms["%s:%d" % [m, k]] = mm
			free_slots["%s:%d" % [m, k]] = slots
			# Broken concrete shows its reinforcing bars: some of the chunk shapes have a few bent steel rods
			# sticking out, drawn in their own multimesh that follows the chunks.
			if Structure.family(m) == "concrete" and k < REBAR_SHAPES:
				var rm := MultiMesh.new()
				rm.transform_format = MultiMesh.TRANSFORM_3D
				rm.mesh = _make_rebar()
				rm.instance_count = per
				for i in per:
					rm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
				var ri := MultiMeshInstance3D.new()
				ri.multimesh = rm
				ri.material_override = _rebar_material()
				add_child(ri)
				rebar_mms["%s:%d" % [m, k]] = rm


## Two or three thin rods poking out of a chunk at random angles, each with a kink where it bent as the concrete
## broke away from it.
func _make_rebar() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in rng.randi_range(2, 3):
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 0.6), rng.randf_range(-1, 1)).normalized()
		var bend := (dir + Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(-0.8, 0.2), rng.randf_range(-0.8, 0.8))).normalized()
		var a := dir * 0.1
		var b := dir * rng.randf_range(0.5, 0.75)
		var c := b + bend * rng.randf_range(0.2, 0.45)
		_rod(st, a, b, 0.018)
		_rod(st, b, c, 0.018)
	st.generate_normals()
	return st.commit()


func _rod(st: SurfaceTool, a: Vector3, b: Vector3, r: float) -> void:
	var d := (b - a).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized() * r
	var v := d.cross(u).normalized() * r
	var ring := [u, v, -u, -v]
	for k in 4:
		var p0: Vector3 = ring[k]
		var p1: Vector3 = ring[(k + 1) % 4]
		for q in [a + p0, b + p0, b + p1, a + p0, b + p1, a + p1]:
			st.add_vertex(q)


func _rebar_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.22, 0.13, 0.08)   # rusty steel
	m.metallic = 0.6
	m.roughness = 0.65
	return m


## A unit box with 4 to 7 random cuts: the planes of the box plus cutting planes facing out at random, then the corners
## of what is left, and a mesh of its faces (each face's corners sorted round its middle and fanned into triangles).
func _make_hull(squared := false) -> Array:
	var planes: Array[Plane] = []
	for ax in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		planes.append(Plane(ax, 0.5))
		planes.append(Plane(-ax, 0.5))
	if squared:
		# A brick or a cluster of bricks: the box with two or three corners knocked off.
		for c in rng.randi_range(2, 3):
			var nrm := Vector3(rng.randf_range(0.5, 1) * (1 if rng.randf() < 0.5 else -1), rng.randf_range(0.5, 1) * (1 if rng.randf() < 0.5 else -1), rng.randf_range(0.5, 1) * (1 if rng.randf() < 0.5 else -1)).normalized()
			planes.append(Plane(nrm, rng.randf_range(0.62, 0.74)))
	else:
		for c in rng.randi_range(4, 7):
			var nrm := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
			planes.append(Plane(nrm, rng.randf_range(0.22, 0.42)))
	var pts := Geometry3D.compute_convex_mesh_points(planes)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for pl in planes:
		var on: Array = []
		for p in pts:
			if absf(pl.distance_to(p)) < 0.002:
				on.append(p)
		if on.size() < 3:
			continue
		var mid := Vector3.ZERO
		for p in on:
			mid += p
		mid /= on.size()
		var u: Vector3 = (on[0] - mid).normalized()
		var v := pl.normal.cross(u)
		on.sort_custom(func(a, b): return atan2((a - mid).dot(v), (a - mid).dot(u)) < atan2((b - mid).dot(v), (b - mid).dot(u)))
		for t in range(1, on.size() - 1):
			for p in [on[0], on[t + 1], on[t]]:
				st.set_normal(pl.normal)
				st.add_vertex(p)
	var mesh := st.commit()
	return [pts, mesh]


func _shape(k: int, s: float, stretch := Vector3.ONE) -> RID:
	# k is an index into hulls (see hull_of).
	var key := "%d:%d:%s" % [k, roundi(s * 20), stretch]
	if shape_cache.has(key):
		return shape_cache[key]
	var scaled := PackedVector3Array()
	for p in hulls[k][0]:
		scaled.append(p * stretch * (roundi(s * 20) / 20.0) * 0.97)
	var rid := PhysicsServer3D.convex_polygon_shape_create()
	PhysicsServer3D.shape_set_data(rid, scaled)
	shape_cache[key] = rid
	return rid


## A piece of size `size` at `pos` smashed: breaks it into a few chunks flying off with `vel`.
func smash(pos: Vector3, size: Vector3, mat: String, vel: Vector3, debris := 1.0) -> void:
	if not mat in MATS or debris < 0.3:
		return
	var volume := size.x * size.y * size.z
	if volume < 0.02:
		return
	var step := Engine.get_physics_frames()
	if step != spawned_step:
		spawned_step = step
		spawned_this_step = 0
	if spawned_this_step >= SPAWN_PER_STEP:
		return
	var n := clampi(int(volume * 6 * debris), 1 if debris < 1.0 else 2, 4)
	# Brick breaks into more, smaller pieces than concrete: bricks and clusters of a few.
	var fam := Structure.family(mat)
	if fam == "brick":
		n = clampi(int(volume * 10 * debris), 2, 6)
	spawned_this_step += n
	var s0 := clampf(pow(volume / n, 1.0 / 3.0) * 1.15, 0.12, 0.9)
	for c in n:
		var s := s0
		var stretch := SPLINTER if mat == "wood" else Vector3.ONE
		var k := rng.randi_range(0, SHAPES - 1)
		if fam == "brick":
			# A run of bricks in one course, two courses, or a short stack: brick-shaped, about a brick deep.
			stretch = [Vector3(1.6, 0.45, 0.7), Vector3(1.3, 0.8, 0.65), Vector3(0.9, 0.9, 0.6)][rng.randi_range(0, 2)]
			s = clampf(s0, 0.2, 0.55)
		elif fam == "concrete":
			# Concrete cracks into slabs held together by their bars, and spalls in thin flakes off the faces.
			var roll := rng.randf()
			if roll < 0.35:
				stretch = Vector3(1.5, 0.45, 1.25)
				k = rng.randi_range(0, REBAR_SHAPES - 1)          # slabs keep their bars
			elif roll < 0.55:
				stretch = Vector3(1.0, 0.22, 0.9)
				s = clampf(s0 * 0.6, 0.12, 0.4)
				k = rng.randi_range(REBAR_SHAPES, SHAPES - 1)     # a flake has none
		var key := "%s:%d" % [mat, k]
		var slots: PackedInt32Array = free_slots[key]
		if slots.is_empty() or live.size() >= MAX_ALIVE:
			_retire_oldest()
			slots = free_slots[key]
			if slots.is_empty():
				continue
		var slot := slots[slots.size() - 1]
		slots.resize(slots.size() - 1)
		free_slots[key] = slots
		var at := pos + Vector3(rng.randf_range(-0.4, 0.4) * size.x, rng.randf_range(-0.4, 0.4) * size.y, rng.randf_range(-0.4, 0.4) * size.z)
		var b := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
		PhysicsServer3D.body_add_shape(b, _shape(hull_of(mat, k), s, stretch))
		# Weight from the material: a hull fills about 0.6 of its box. Tonnes, kept in a range the solver handles.
		var heft := clampf(Structure.MATERIALS[mat].density * 0.6 * s * s * s * stretch.x * stretch.y * stretch.z, 0.08, 6.0)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, heft)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, 0.9)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.4)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.06)
		PhysicsServer3D.body_set_enable_continuous_collision_detection(b, s < 0.3)
		PhysicsServer3D.body_set_max_contacts_reported(b, 2)
		PhysicsServer3D.body_set_space(b, space)
		var basis := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(basis, at))
		var v0 := vel * rng.randf_range(0.4, 1.0) + Vector3(rng.randf_range(-2, 2), rng.randf_range(0, 3), rng.randf_range(-2, 2))
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v0)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), rng.randf_range(-6, 6)))
		var mm: MultiMesh = mms[key]
		var shade := rng.randf_range(0.8, 1.0)
		# Broken surfaces: cracked and spalled (the piece shader draws damage from the colour's alpha).
		mm.set_instance_color(slot, Color(shade, shade, shade, 1.0 - rng.randf_range(0.45, 0.8)))
		mm.set_instance_custom_data(slot, Color(at.x, at.y, at.z, 0.0))
		var f := {"body": b, "key": key, "slot": slot, "scale": s, "stretch": stretch, "hitting": true, "mass": heft, "calm": 0.0, "still": false, "age": 0.0, "drawn": false}
		live.append(f)
		awake_list.append(f)
		stats.spawned += 1
		if v0.length() > FLING_SPEED:
			flung.emit(f, mat)


## A chunk thrown fast (by a charge, mostly): the effects may draw a streak of dust behind it.
signal flung(f: Dictionary, mat: String)
const FLING_SPEED := 9.0


func _retire_oldest() -> void:
	if live.is_empty():
		return
	var f: Dictionary = live.pop_front()
	PhysicsServer3D.free_rid(f.body)
	f.still = true
	f.body = RID()
	var mm: MultiMesh = mms[f.key]
	mm.set_instance_transform(f.slot, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
	if rebar_mms.has(f.key):
		rebar_mms[f.key].set_instance_transform(f.slot, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
	var slots: PackedInt32Array = free_slots[f.key]
	slots.append(f.slot)
	free_slots[f.key] = slots


func _physics_process(dt: float) -> void:
	# Half the moving chunks are looked at on even steps, the other half on odd ones.
	var parity := Engine.get_physics_frames() & 1
	var keep: Array = []
	for n in awake_list.size():
		var f: Dictionary = awake_list[n]
		if f.still:
			continue
		keep.append(f)
		if (n & 1) != parity:
			continue
		var step := dt * 2.0
		f.age += step
		var st := PhysicsServer3D.body_get_direct_state(f.body)
		if st == null:
			continue
		var speed := st.linear_velocity.length()
		if f.hitting:
			if speed < HIT_STOP:
				f.hitting = false
				PhysicsServer3D.body_set_max_contacts_reported(f.body, 0)
			elif speed > HIT_SPEED and pw and is_instance_valid(pw):
				for c in st.get_contact_count():
					var j: int = pw.rid_to_piece.get(st.get_contact_collider(c), -1)
					if j >= 0:
						pw.debris_hit(j, st.linear_velocity, f.mass)
						stats.hits += 1
		if st.sleeping or speed + st.angular_velocity.length() * 0.2 < SETTLE_SPEED:
			f.calm += step
		else:
			f.calm = 0.0
		var t := st.transform
		if t.origin.y < -10:
			f.calm = 99.0
		# Settle and harden, as the pieces do: a chunk lying still becomes a still body and costs nothing more.
		if f.calm > SETTLE_TIME or f.age > MAX_AGE:
			PhysicsServer3D.body_set_mode(f.body, PhysicsServer3D.BODY_MODE_STATIC)
			PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
			f.still = true
			_just_still.append(f)
	awake_list = keep
	var awake := 0
	for f in awake_list:
		if not f.still:
			awake += 1
	stats.awake = awake


var _step := -1

func _process(_dt: float) -> void:
	# Drawn between their last two physics places, as the pieces are (smooth at any refresh rate).
	var step := Engine.get_physics_frames()
	var refresh := step != _step
	_step = step
	var frac := Engine.get_physics_interpolation_fraction()
	for f in awake_list:
		if not f.body.is_valid() or f.still:
			continue
		if refresh or not f.has("cur"):
			var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
			f["prev"] = f.get("cur", t)
			f["cur"] = t
		var tt: Transform3D = (f.prev as Transform3D).interpolate_with(f.cur, frac)
		var mm: MultiMesh = mms[f.key]
		var q: float = roundi(f.scale * 20) / 20.0
		mm.set_instance_transform(f.slot, Transform3D(tt.basis.scaled_local(f.stretch * q), tt.origin))
		if rebar_mms.has(f.key):
			rebar_mms[f.key].set_instance_transform(f.slot, Transform3D(tt.basis.scaled_local(Vector3.ONE * q), tt.origin))
	# Chunks that went still since the last frame are drawn once more where they came to rest.
	for f in _just_still:
		_draw_one(f)
	_just_still.clear()


var _just_still: Array = []

func _draw_one(f: Dictionary) -> void:
	if not f.body.is_valid():
		return
	var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var mm: MultiMesh = mms[f.key]
	var q: float = roundi(f.scale * 20) / 20.0
	mm.set_instance_transform(f.slot, Transform3D(t.basis.scaled_local(f.stretch * q), t.origin))
	if rebar_mms.has(f.key):
		rebar_mms[f.key].set_instance_transform(f.slot, Transform3D(t.basis.scaled_local(Vector3.ONE * q), t.origin))


## A blast wakes the still chunks near it so they are thrown again.
func blast(at: Vector3, power := 1.0) -> void:
	for f in live:
		var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var d := t.origin.distance_to(at)
		if d < 5.0 * power:
			if f.still:
				PhysicsServer3D.body_set_mode(f.body, PhysicsServer3D.BODY_MODE_RIGID)
				f.still = false
				f.calm = 0.0
				f.age = 0.0
				f.erase("cur")
				awake_list.append(f)
			var dir := (t.origin - at).normalized() + Vector3(0, 0.4, 0)
			PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, dir * (12.0 * (1.0 - d / (5.0 * power))))


func _exit_tree() -> void:
	for f in live:
		PhysicsServer3D.free_rid(f.body)
	for r in shape_cache.values():
		PhysicsServer3D.free_rid(r)
