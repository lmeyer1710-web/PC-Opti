class_name InteriorDebris
extends Node3D
## What the insides break into. A partition smashed by a charge or a falling floor comes apart the way plasterboard on
## studs does: a few sheets of board and the studs they were screwed to. A wardrobe or a cabinet falls apart into its
## side, top and back panels, a desk top or a door snaps across, a ceiling tile breaks in two, a sofa or a mattress
## splits into lumps. Each part is a thin box in the piece's own material and colour, so the rubble left in a room
## reads as the room's things broken up, not as dust.
##
## They are kept cheap three ways:
##   - Loose, they sit on the insides' collision layer (PieceWorld.INTERIOR_LAYER): they land on the structure, the
##     ground and the rubble but never on each other, so a heap of them costs no contacts between them.
##   - They are heavily damped and lie still within a fraction of a second (SETTLE); a part lying still gives up its
##     body altogether and is only drawn. Nothing collides with the insides' layer, so a drawn part is never missed.
##   - Only so many are made in a physics step (PER_STEP) and kept at once (MAX_DRAWN); past that the oldest still
##     ones are taken away.
## A part lying still is woken again (it gets a body back) when what it lies on goes (wake_boxes) or a charge goes off
## near it (blast), so nothing is left hanging in the air.

const PER_STEP := 64              # parts made in one physics step at most
const MAX_DRAWN := 1600           # parts drawn at once; the oldest lying still go past this
const PER_MAT := 1200             # instances each material's multimesh holds
const SETTLE := 0.3               # s lying still before a part gives up its body
const SETTLE_SPEED := 0.3
const MAX_AGE := 6.0              # a part still rocking after this long is made still where it is
const CELL := 2.0                 # the grid still parts are looked up in when what is under them goes
const MATS := ["plaster", "wood", "fabric", "ceiling_tile", "fixture", "steel", "aluminium"]

## Plasterboard and studs: how thick a sheet is drawn (a real board is 12.5 mm; this reads at a distance) and the
## size of a stud's cross-section.
const SHEET := 0.025
const STUD := Vector2(0.045, 0.09)
## The widest a sheet of board is (boards come 1.2 m wide).
const BOARD_W := 1.2

var world: World
var pw: PieceWorld
var space: RID
var mms := {}                     # material -> MultiMesh of unit boxes
var free_slots := {}              # material -> PackedInt32Array
var shapes := {}                  # quantised size -> box shape RID
var parts: Array = []             # every drawn part, oldest first: {body, mat, slot, size, xf, calm, age, still, cell}
var awake: Array = []             # the parts with a body
var grid := {}                    # Vector2i -> Array of still parts
var rng := RandomNumberGenerator.new()
var stats := {"made": 0, "awake": 0, "woken": 0}
var _step := -1
var _made := 0
var _draw_step := -1


func setup(w: World) -> void:
	world = w
	space = get_world_3d().space
	rng.seed = 4321
	var cube := BoxMesh.new()
	for m in MATS:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = cube
		mm.instance_count = PER_MAT
		var slots := PackedInt32Array()
		for i in PER_MAT:
			mm.set_instance_transform(i, PieceWorld.HIDDEN)
			slots.append(PER_MAT - 1 - i)
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = world.mats.get(m, world.mats.plaster)
		# Thin boards and lumps on a floor: their shadows are lost under the slab above, so they cast none.
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mms[m] = mm
		free_slots[m] = slots


## An interior piece broken: `xf` is where it was (its rotation too, if it was already falling), `size` its size,
## `color` its colour as drawn. `vel` is how it was moving or how the blast threw it.
func smash(xf: Transform3D, size: Vector3, mat: String, color: Color, vel: Vector3) -> void:
	var step := Engine.get_physics_frames()
	if step != _step:
		_step = step
		_made = 0
	if _made >= PER_STEP:
		return
	var list := _recipe(size, mat, color)
	# Short of room this step: the biggest parts only.
	var room := PER_STEP - _made
	if list.size() > room:
		list.sort_custom(func(a, b): return a[1].x * a[1].y * a[1].z > b[1].x * b[1].y * b[1].z)
		list.resize(room)
	for e in list:
		var local: Vector3 = e[0]
		var psize: Vector3 = e[1]
		var pmat: String = e[2] if mms.has(e[2]) else "plaster"
		var tilt := Basis(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(), rng.randf_range(-0.25, 0.25))
		var at := xf * local
		var out := (at - xf.origin)
		out.y = 0.0
		var v := vel * rng.randf_range(0.35, 0.8) + out.normalized() * rng.randf_range(0.4, 1.6) + Vector3(0, rng.randf_range(0.0, 1.2), 0)
		_make(pmat, psize, Transform3D(xf.basis * tilt, at), e[3], v, xf.origin)
		_made += 1


## The parts a piece breaks into, in its own frame: [centre, size, material, colour].
func _recipe(size: Vector3, mat: String, color: Color) -> Array:
	var out: Array = []
	var t := 0 if size.x <= size.y and size.x <= size.z else (1 if size.y <= size.z else 2)   # thinnest axis
	var l := 0 if size.x >= size.y and size.x >= size.z else (1 if size.y >= size.z else 2)   # longest
	if l == t:
		l = (t + 1) % 3
	var m := 3 - t - l
	var T := size[t]
	var L := size[l]
	var M := size[m]
	match mat:
		"plaster":
			if T > 0.06 and L > 0.5:
				# A partition: sheets of board off either face and the studs between them.
				var n := clampi(ceili(L / BOARD_W), 1, 3)
				var w := L / n
				for k in n:
					var along := -L / 2 + (k + 0.5) * w
					for side in [-1.0, 1.0]:
						if side > 0 and rng.randf() < 0.45:
							continue
						var h := M * rng.randf_range(0.4, 0.85)
						var c := Vector3.ZERO
						c[l] = along + rng.randf_range(-0.1, 0.1) * w
						c[m] = rng.randf_range(-0.5, 0.5) * (M - h)
						c[t] = side * (T / 2 - SHEET / 2)
						out.append([c, _axes(t, l, m, SHEET, w * rng.randf_range(0.7, 0.95), h), "plaster", color])
				for k in n + 1:
					if rng.randf() < 0.35:
						continue
					var c := Vector3.ZERO
					c[l] = clampf(-L / 2 + k * w, -L / 2 + 0.05, L / 2 - 0.05)
					var h := M * rng.randf_range(0.55, 0.95)
					c[m] = rng.randf_range(-0.5, 0.5) * (M - h)
					out.append([c, _axes(t, l, m, minf(STUD.y, T * 0.8), STUD.x, h), "wood", Color(0.86, 0.78, 0.62)])
				return out
			return _snap(size, t, l, m, mat, color, 2)
		"ceiling_tile", "fixture":
			return _snap(size, t, l, m, mat, color, 2 if rng.randf() < 0.7 else 3)
		"fabric":
			if size.x * size.y * size.z > 0.12:
				return _snap(size, t, l, m, mat, color, 2)
			# A cushion or a seat: it falls whole, a little squashed.
			return [[Vector3.ZERO, size * Vector3(0.95, 0.85, 0.95), mat, color]]
		_:
			if T < 0.09 or (M < 0.12 and T < 0.12):
				# A board, a door leaf, a shelf, a table leg: it snaps across.
				return _snap(size, t, l, m, mat, color, 2 if L < 1.2 else 3)
			# A cabinet, a wardrobe, a bed base: its panels come apart.
			var p := 0.025
			var faces := [
				[Vector3(-size.x / 2 + p / 2, 0, 0), Vector3(p, size.y, size.z)],
				[Vector3(size.x / 2 - p / 2, 0, 0), Vector3(p, size.y, size.z)],
				[Vector3(0, size.y / 2 - p / 2, 0), Vector3(size.x, p, size.z)],
				[Vector3(0, -size.y / 2 + p / 2, 0), Vector3(size.x, p, size.z)],
				[Vector3(0, 0, -size.z / 2 + p / 2), Vector3(size.x, size.y, p)],
			]
			for f in faces:
				if rng.randf() < 0.8:
					out.append([f[0], f[1] * Vector3(rng.randf_range(0.85, 1.0), rng.randf_range(0.85, 1.0), rng.randf_range(0.85, 1.0)), mat, color])
			if out.is_empty():
				out.append([faces[2][0], faces[2][1], mat, color])
			return out


## A size with `thin` along axis t, `long` along l and `mid` along m.
static func _axes(t: int, l: int, m: int, thin: float, long: float, mid: float) -> Vector3:
	var s := Vector3.ZERO
	s[t] = thin
	s[l] = long
	s[m] = mid
	return s


## Snaps a piece across its length into n parts at uneven places, each a little shorter than its share (the break eats
## the edges) and narrower now and then (a corner came off with it).
func _snap(size: Vector3, t: int, l: int, m: int, mat: String, color: Color, n: int) -> Array:
	var out: Array = []
	var cuts: Array[float] = [0.0]
	for k in n - 1:
		cuts.append((k + 1) / float(n) + rng.randf_range(-0.12, 0.12) / n)
	cuts.append(1.0)
	var L := size[l]
	for k in n:
		var a := cuts[k] * L - L / 2
		var b := cuts[k + 1] * L - L / 2
		var c := Vector3.ZERO
		c[l] = (a + b) / 2
		var s := size
		s[l] = (b - a) * rng.randf_range(0.88, 0.97)
		if rng.randf() < 0.35:
			s[m] *= rng.randf_range(0.6, 0.9)
		out.append([c, s, mat, color])
	return out


func _shape(size: Vector3) -> RID:
	# Thin parts get a thicker collision box than they are drawn (2.5 cm board through a 25 cm slab in one step is
	# what continuous collision is for, but a body thinner than 6 cm still tends to snag on edges).
	var half := (size * 0.5).max(Vector3.ONE * 0.03)
	var key := Vector3i((half * 50).round())
	if shapes.has(key):
		return shapes[key]
	var s := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(s, Vector3(key) / 50.0)
	shapes[key] = s
	return s


func _make(mat: String, size: Vector3, xf: Transform3D, color: Color, vel: Vector3, origin: Vector3) -> void:
	var slots: PackedInt32Array = free_slots[mat]
	if slots.is_empty() or parts.size() >= MAX_DRAWN:
		_retire_oldest()
		slots = free_slots[mat]
		if slots.is_empty():
			return
	var slot := slots[slots.size() - 1]
	slots.resize(slots.size() - 1)
	free_slots[mat] = slots
	var f := {"body": RID(), "mat": mat, "slot": slot, "size": size, "xf": xf, "calm": 0.0, "age": 0.0, "still": false, "cell": null}
	_body(f, vel, Vector3(rng.randf_range(-4, 4), rng.randf_range(-4, 4), rng.randf_range(-4, 4)))
	var mm: MultiMesh = mms[mat]
	var shade := rng.randf_range(0.82, 1.0)
	# Broken edges show a little damage (the piece shader reads it from the colour's alpha).
	mm.set_instance_color(slot, Color(color.r * shade, color.g * shade, color.b * shade, 0.7))
	# Textured as if it still stood where the piece stood, as the pieces are; a light fitting stays dark.
	mm.set_instance_custom_data(slot, Color(origin.x, origin.y, origin.z, 0.0 if mat == "fixture" else 0.35))
	mm.set_instance_transform(slot, Transform3D(xf.basis.scaled_local(size), xf.origin))
	parts.append(f)
	stats.made += 1


## Gives a part a body (new, or again after lying still) moving with `vel`.
func _body(f: Dictionary, vel: Vector3, spin: Vector3) -> void:
	var b := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_add_shape(b, _shape(f.size))
	var s: Vector3 = f.size
	var dens: float = Structure.MATERIALS.get(f.mat, Structure.MATERIALS.plaster).density
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, clampf(dens * s.x * s.y * s.z * 4.0, 0.1, 1.5))
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, 0.9)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
	# Boards and cushions: air and their own floppiness take the energy out of them fast.
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.35)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 1.6)
	PhysicsServer3D.body_set_collision_layer(b, PieceWorld.INTERIOR_LAYER)
	PhysicsServer3D.body_set_collision_mask(b, 1)
	PhysicsServer3D.body_set_max_contacts_reported(b, 0)
	PhysicsServer3D.body_set_enable_continuous_collision_detection(b, minf(s.x, minf(s.y, s.z)) < 0.08)
	PhysicsServer3D.body_set_space(b, space)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, f.xf)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, vel)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, spin)
	f.body = b
	f.still = false
	f.calm = 0.0
	# Woken after lying still: a few more seconds to fall before MAX_AGE makes it still where it is (left at its age,
	# a part woken past MAX_AGE would be made still again the next step, in the air).
	f.age = minf(f.age, MAX_AGE - 3.0)
	f.erase("prev")
	f.erase("cur")
	awake.append(f)


func _retire_oldest() -> void:
	# The oldest lying still goes first; failing that, the oldest of all.
	var pick := -1
	for k in mini(parts.size(), 200):
		if parts[k].still:
			pick = k
			break
	if pick < 0:
		if parts.is_empty():
			return
		pick = 0
	var f: Dictionary = parts[pick]
	parts.remove_at(pick)
	f.gone = true
	_unlist(f)
	if f.body.is_valid():
		PhysicsServer3D.free_rid(f.body)
		f.body = RID()
		awake.erase(f)
	f.still = true
	(mms[f.mat] as MultiMesh).set_instance_transform(f.slot, PieceWorld.HIDDEN)
	var slots: PackedInt32Array = free_slots[f.mat]
	slots.append(f.slot)
	free_slots[f.mat] = slots


func _unlist(f: Dictionary) -> void:
	if f.cell != null and grid.has(f.cell):
		(grid[f.cell] as Array).erase(f)
	f.cell = null


## Parts that came to rest are looked at a few times in the next two seconds, in case what they landed on was still
## moving (see Support).
var _audit: Array = []            # [part, step due, looks left]


func _run_audit() -> void:
	var now := Engine.get_physics_frames()
	var space := get_world_3d().direct_space_state
	var n := 0
	var later: Array = []
	while not _audit.is_empty() and n < 16:
		var e: Array = _audit[0]
		if e[1] > now:
			break
		_audit.pop_front()
		var f: Dictionary = e[0]
		if not f.still or f.get("gone", false):
			continue
		n += 1
		if Support.hangs(space, f.xf, f.size, []):
			f.audit_woken = f.get("audit_woken", 0) + 1
			_unlist(f)
			_body(f, Vector3(0, -0.5, 0), Vector3.ZERO)
			stats.woken += 1
		elif e[2] > 1:
			later.append([f, now + 20, e[2] - 1])
		elif PieceWorld._audit_more(e, space, f.xf, f.size, []):
			# Lying on something still moving (a slab creeping down): looked at for as long as it moves.
			later.append([f, now + 20, 1, e[3] - 1 if e.size() > 3 else PieceWorld.AUDIT_RIDE])
	_audit.append_array(later)


func _physics_process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_phys(dt)
	Perf.add("debris.phys", Time.get_ticks_usec() - t0)


func _frame_phys(dt: float) -> void:
	if not _audit.is_empty():
		_run_audit()
	var keep: Array = []
	for f in awake:
		if not f.body.is_valid():
			continue
		var st := PhysicsServer3D.body_get_direct_state(f.body)
		if st == null:
			continue
		f.age += dt
		var t := st.transform
		f.prev = f.get("cur", t)
		f.cur = t
		if st.sleeping or st.linear_velocity.length() + st.angular_velocity.length() * 0.2 < SETTLE_SPEED:
			f.calm += dt
		else:
			f.calm = 0.0
		if t.origin.y < -8.0:
			f.calm = 99.0
		if f.calm >= SETTLE or f.age >= MAX_AGE:
			# Lying still: no body any more, only drawn where it came to rest.
			PhysicsServer3D.free_rid(f.body)
			f.body = RID()
			f.xf = t
			f.still = true
			(mms[f.mat] as MultiMesh).set_instance_transform(f.slot, Transform3D(t.basis.scaled_local(f.size), t.origin))
			var c := Vector2i(floori(t.origin.x / CELL), floori(t.origin.z / CELL))
			if not grid.has(c):
				grid[c] = []
			grid[c].append(f)
			f.cell = c
			# Looked at each time it comes to rest, unless the looks have woken it twice already (balanced on an edge
			# the probes miss, it would only be woken over and over).
			if f.get("audit_woken", 0) < 2:
				_audit.append([f, Engine.get_physics_frames() + 20, 3])
			continue
		keep.append(f)
	awake = keep
	stats.awake = awake.size()


func _process(_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_draw(_dt)
	Perf.add("debris.draw", Time.get_ticks_usec() - t0)


func _frame_draw(_dt: float) -> void:
	# Drawn between their last two physics places, as the pieces and the chunks are.
	var frac := Engine.get_physics_interpolation_fraction()
	for f in awake:
		if not f.has("cur"):
			continue
		var tt: Transform3D = (f.prev as Transform3D).interpolate_with(f.cur, frac)
		(mms[f.mat] as MultiMesh).set_instance_transform(f.slot, Transform3D(tt.basis.scaled_local(f.size), tt.origin))


## What held these places up has gone (PieceWorld.support_gone): every part lying still inside one of the boxes gets
## a body again and falls.
func wake_boxes(boxes: Array) -> void:
	for box in boxes:
		var a: AABB = box
		var lo := Vector2i(floori(a.position.x / CELL), floori(a.position.z / CELL))
		var hi := Vector2i(floori(a.end.x / CELL), floori(a.end.z / CELL))
		for x in range(lo.x, hi.x + 1):
			for z in range(lo.y, hi.y + 1):
				var c := Vector2i(x, z)
				if not grid.has(c):
					continue
				for f in (grid[c] as Array).duplicate():
					if f.still and a.has_point(f.xf.origin):
						_unlist(f)
						_body(f, Vector3(0, -0.5, 0), Vector3.ZERO)
						stats.woken += 1


## A charge going off: parts lying near it are thrown again.
func blast(at: Vector3, power := 1.0) -> void:
	var r := 5.0 * power
	wake_boxes([AABB(at - Vector3.ONE * r, Vector3.ONE * r * 2)])
	for f in awake:
		var t: Transform3D = f.get("cur", f.xf)
		var d := t.origin.distance_to(at)
		if d < r:
			var dir := (t.origin - at).normalized() + Vector3(0, 0.4, 0)
			PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, dir * 9.0 * (1.0 - d / r))


## The block is rebuilt: every part goes.
func clear() -> void:
	for f in parts:
		if f.body.is_valid():
			PhysicsServer3D.free_rid(f.body)
		(mms[f.mat] as MultiMesh).set_instance_transform(f.slot, PieceWorld.HIDDEN)
		var slots: PackedInt32Array = free_slots[f.mat]
		slots.append(f.slot)
		free_slots[f.mat] = slots
	parts.clear()
	awake.clear()
	grid.clear()
	_audit.clear()


func _exit_tree() -> void:
	for f in parts:
		if f.body.is_valid():
			PhysicsServer3D.free_rid(f.body)
	for s in shapes.values():
		PhysicsServer3D.free_rid(s)
