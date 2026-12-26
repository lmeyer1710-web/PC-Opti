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
const MAX_ALIVE := 1200           # fragments kept at once; the oldest shrink away past this
const SETTLE_SPEED := 0.15
const SETTLE_TIME := 1.0
const MATS := ["concrete", "brick", "stone"]

var world: World
var space: RID
var hulls: Array = []             # [points (PackedVector3Array), mesh]
var shape_cache := {}             # "shape:scale" -> RID
var mms := {}                     # "mat:shape" -> MultiMesh
var free_slots := {}              # "mat:shape" -> PackedInt32Array of unused instances
var live: Array = []              # {body, key, slot, scale, calm, still, rest}
var rng := RandomNumberGenerator.new()
var stats := {"spawned": 0, "awake": 0}


func setup(w: World) -> void:
	world = w
	space = get_world_3d().space
	rng.seed = 1234
	for k in SHAPES:
		hulls.append(_make_hull())
	var per := int(MAX_ALIVE / float(SHAPES)) + 40
	for m in MATS:
		for k in SHAPES:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = hulls[k][1]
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


## A unit box with 4 to 7 random cuts: the planes of the box plus cutting planes facing out at random, then the corners
## of what is left, and a mesh of its faces (each face's corners sorted round its middle and fanned into triangles).
func _make_hull() -> Array:
	var planes: Array[Plane] = []
	for ax in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		planes.append(Plane(ax, 0.5))
		planes.append(Plane(-ax, 0.5))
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


func _shape(k: int, s: float) -> RID:
	var key := "%d:%d" % [k, roundi(s * 20)]
	if shape_cache.has(key):
		return shape_cache[key]
	var scaled := PackedVector3Array()
	for p in hulls[k][0]:
		scaled.append(p * (roundi(s * 20) / 20.0) * 0.97)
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
	var n := clampi(int(volume * 6 * debris), 1 if debris < 1.0 else 2, 4)
	var s := clampf(pow(volume / n, 1.0 / 3.0) * 1.15, 0.12, 0.9)
	for c in n:
		var k := rng.randi_range(0, SHAPES - 1)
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
		PhysicsServer3D.body_add_shape(b, _shape(k, s))
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, clampf(s * s * s * 2.0, 0.25, 4.0))
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, 0.9)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.4)
		PhysicsServer3D.body_set_enable_continuous_collision_detection(b, s < 0.3)
		PhysicsServer3D.body_set_space(b, space)
		var basis := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(basis, at))
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, vel * rng.randf_range(0.4, 1.0) + Vector3(rng.randf_range(-2, 2), rng.randf_range(0, 3), rng.randf_range(-2, 2)))
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), rng.randf_range(-6, 6)))
		var mm: MultiMesh = mms[key]
		var shade := rng.randf_range(0.8, 1.0)
		mm.set_instance_color(slot, Color(shade, shade, shade))
		mm.set_instance_custom_data(slot, Color(at.x, at.y, at.z, 0.0))
		live.append({"body": b, "key": key, "slot": slot, "scale": s, "calm": 0.0, "still": false, "age": 0.0})
		stats.spawned += 1


func _retire_oldest() -> void:
	if live.is_empty():
		return
	var f: Dictionary = live.pop_front()
	PhysicsServer3D.free_rid(f.body)
	var mm: MultiMesh = mms[f.key]
	mm.set_instance_transform(f.slot, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
	var slots: PackedInt32Array = free_slots[f.key]
	slots.append(f.slot)
	free_slots[f.key] = slots


func _physics_process(dt: float) -> void:
	var awake := 0
	for f in live:
		if f.still:
			continue
		f.age += dt
		var b: RID = f.body
		var v: Vector3 = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		var w: Vector3 = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
		if v.length() + w.length() * 0.2 < SETTLE_SPEED:
			f.calm += dt
		else:
			f.calm = 0.0
		var t: Transform3D = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM)
		if t.origin.y < -10:
			f.calm = 99.0
		# Settle and harden, as the pieces do: a chunk lying still becomes a still body and costs nothing more.
		if f.calm > SETTLE_TIME or f.age > 20.0:
			PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
			PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
			f.still = true
		else:
			awake += 1
	stats.awake = awake


func _process(_dt: float) -> void:
	for f in live:
		if f.still and f.get("drawn", false):
			continue
		var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var mm: MultiMesh = mms[f.key]
		var q: float = roundi(f.scale * 20) / 20.0
		mm.set_instance_transform(f.slot, Transform3D(t.basis.scaled_local(Vector3.ONE * q), t.origin))
		if f.still:
			f["drawn"] = true


## A blast wakes the still chunks near it so they are thrown again.
func blast(at: Vector3, power := 1.0) -> void:
	for f in live:
		var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var d := t.origin.distance_to(at)
		if d < 5.0 * power:
			if f.still:
				PhysicsServer3D.body_set_mode(f.body, PhysicsServer3D.BODY_MODE_RIGID)
				f.still = false
				f.drawn = false
				f.calm = 0.0
				f.age = 0.0
			var dir := (t.origin - at).normalized() + Vector3(0, 0.4, 0)
			PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, dir * (12.0 * (1.0 - d / (5.0 * power))))


func _exit_tree() -> void:
	for f in live:
		PhysicsServer3D.free_rid(f.body)
	for r in shape_cache.values():
		PhysicsServer3D.free_rid(r)
