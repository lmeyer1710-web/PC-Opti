class_name PieceWorld
extends Node3D
## Every piece of every building: drawn with one multimesh per material, and each one a Jolt body. Pieces stand still
## (static bodies) until something frees them: a charge, losing what held them up, or a hard knock from falling rubble.
## Then they become rigid bodies and Jolt moves them; the drawing follows.

signal piece_destroyed(index: int, pos: Vector3, size: Vector3, mat: String, vel: Vector3)
signal piece_freed(index: int)

## How much of a material's span (Structure.MATERIALS) a piece may reach out from what holds it up before it falls.
const SPAN_K := 1.0
## A knock harder than a material's safe_impact (m/s) times this frees the piece it hits.
const IMPACT_K := 1.35
## The most pieces knocks may free in one physics step (keeps a big collapse from stalling one frame).
const MAX_KNOCKS_PER_STEP := 40

var world: World
var pieces: Array[Structure.Piece] = []
var structures: Array[Structure] = []
var bodies: Array[RID] = []
var alive: PackedByteArray
var moving: PackedByteArray        # 1 while a piece is a rigid body
var hardened: PackedByteArray      # 1 once fallen rubble has settled and turned back into a still body
var calm: PackedFloat32Array       # seconds a moving piece has been nearly still
var moving_list: PackedInt32Array = PackedInt32Array()
var slot_mm: Array = []            # piece -> MultiMesh
var slot_i: PackedInt32Array
var rid_to_piece := {}
var index_of_id := {}          # piece id -> index into pieces
var shapes := {}
var space: RID
var support_dirty := false
var support_wait := 0.0
var settle_timer := 0.0
var shrinking: Array = []          # [index, age]: destroyed pieces shrinking away under the dust
var stats := {"freed": 0, "destroyed": 0, "hardened": 0, "awake": 0, "physics_ms": 0.0, "support_ms": 0.0}

## Settle and harden: a fallen piece that has stayed nearly still for this long stops being simulated and becomes a
## still body where it lies (so a whole block of rubble costs almost nothing). A new blast or a hard hit wakes it.
const SETTLE_SPEED := 0.12
const SETTLE_TIME := 1.2
## The most rigid bodies awake at once; past this the slowest are hardened first.
const AWAKE_BUDGET := 2200
## How often the structural check may run while things are falling (seconds).
const SUPPORT_EVERY := 0.1
var debug_support := false
var last_parent := PackedInt32Array()
var last_best := PackedFloat64Array()
var last_load := PackedFloat64Array()


func build(w: World, list: Array[Structure]) -> void:
	world = w
	structures = list
	space = get_world_3d().space
	for s in structures:
		for p in s.pieces:
			index_of_id[p.id] = pieces.size()
			pieces.append(p)
	# Neighbours were stored per structure; shift them to indices into the flat list.
	var base := 0
	for s in structures:
		for p in s.pieces:
			var nb := PackedInt32Array()
			for j in p.neighbours:
				nb.append(j + base)
			p.neighbours = nb
		base += s.pieces.size()
	var n := pieces.size()
	alive.resize(n)
	alive.fill(1)
	moving.resize(n)
	moving.fill(0)
	hardened.resize(n)
	hardened.fill(0)
	calm.resize(n)
	slot_i.resize(n)
	slot_mm.resize(n)
	bodies.resize(n)
	_make_meshes()
	_make_bodies()


static func lit(id: int) -> bool:
	return ((id * 2246822519) & 0xFFFFFFFF) % 100 < 26


static func jitter(id: int) -> float:
	return 0.88 + (((id * 2654435761) & 0xFFFFFFFF) % 1000) / 1000.0 * 0.22


func _make_meshes() -> void:
	var by_mat := {}
	for i in pieces.size():
		var m := pieces[i].mat
		if not by_mat.has(m):
			by_mat[m] = PackedInt32Array()
		by_mat[m].append(i)
	var cube := BoxMesh.new()
	for m in by_mat.keys():
		var idx: PackedInt32Array = by_mat[m]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = cube
		mm.instance_count = idx.size()
		for k in idx.size():
			var i := idx[k]
			var p := pieces[i]
			slot_mm[i] = mm
			slot_i[i] = k
			mm.set_instance_transform(k, Transform3D(Basis.from_scale(p.size), p.pos))
			var c := Color(1, 1, 1)
			var glow := 0.0
			if p.paint >= 0:
				c = Color.hex((p.paint << 8) | 0xff)
			elif m == "glass":
				if lit(p.id):
					glow = 0.75 + (((p.id * 40503) & 0xFFFFFFFF) % 100) / 100.0 * 0.5
			else:
				var j := jitter(p.id)
				c = Color(j, j, j)
			mm.set_instance_color(k, c)
			mm.set_instance_custom_data(k, Color(p.pos.x, p.pos.y, p.pos.z, glow))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = world.mats.get(m, world.mats.concrete)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if m == "glass" else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)


func _shape_for(size: Vector3) -> RID:
	var key := Vector3i((size * 1000).round())
	if shapes.has(key):
		return shapes[key]
	var s := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(s, (size * 0.5 - Vector3.ONE * 0.003).max(Vector3.ONE * 0.01))
	shapes[key] = s
	return s


func _make_bodies() -> void:
	for i in pieces.size():
		var p := pieces[i]
		var b := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_add_shape(b, _shape_for(p.size))
		PhysicsServer3D.body_set_space(b, space)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), p.pos))
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, 0.8)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
		bodies[i] = b
		rid_to_piece[b] = i


func transform_of(i: int) -> Transform3D:
	if (moving[i] or hardened[i]) and alive[i]:
		return PhysicsServer3D.body_get_state(bodies[i], PhysicsServer3D.BODY_STATE_TRANSFORM)
	return Transform3D(Basis(), pieces[i].pos)


## Turns a still piece into a rigid body, with a starting velocity.
func free_piece(i: int, vel := Vector3.ZERO, spin := Vector3.ZERO) -> void:
	if not alive[i] or moving[i]:
		return
	var p := pieces[i]
	if p.bolted:
		return
	hardened[i] = 0
	calm[i] = 0.0
	if p.mat == "glass":
		destroy(i, vel)
		return
	moving[i] = 1
	moving_list.append(i)
	var b := bodies[i]
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	# Mass ratios past about 40 to 1 between touching bodies make stacks jitter, so masses are kept within that.
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, clampf(p.mass, 0.25, 10.0))
	# Small pieces moving fast could pass through a floor between steps; continuous collision stops that.
	var small := minf(p.size.x, minf(p.size.y, p.size.z)) < 0.25
	PhysicsServer3D.body_set_enable_continuous_collision_detection(b, small)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.02)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.15)
	PhysicsServer3D.body_set_max_contacts_reported(b, 4)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, vel)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, spin)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_SLEEPING, false)
	stats.freed += 1
	support_dirty = true
	piece_freed.emit(i)


## Takes a piece out altogether (blown to bits or shattered): its body goes and the effects take over.
func destroy(i: int, vel := Vector3.ZERO) -> void:
	if not alive[i]:
		return
	var t := transform_of(i)
	alive[i] = 0
	PhysicsServer3D.body_set_space(bodies[i], RID())
	# Wake whatever was resting on it, or it would hang in the air (Jolt doesn't wake neighbours of a removed body).
	for j in pieces[i].neighbours:
		if alive[j] and moving[j]:
			PhysicsServer3D.body_set_state(bodies[j], PhysicsServer3D.BODY_STATE_SLEEPING, false)
		elif alive[j] and hardened[j]:
			_wake(j)
	# It shrinks away over a quarter of a second under the dust instead of vanishing in one frame.
	shrinking.append([i, 0.0, t])
	stats.destroyed += 1
	support_dirty = true
	piece_destroyed.emit(i, t.origin, pieces[i].size, pieces[i].mat, vel)


## A charge going off at `at`. Pieces right next to it are destroyed, pieces near it are thrown, and glass further out
## shatters. Then whatever lost its support falls.
func blast(at: Vector3, power := 1.0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(at.x * 1000 + at.z * 7)
	for i in pieces.size():
		if not alive[i]:
			continue
		var p := pieces[i]
		var c := transform_of(i).origin
		var q := (at - c).abs() - p.size / 2
		var d := Vector3(maxf(q.x, 0), maxf(q.y, 0), maxf(q.z, 0)).length()
		var reach: float = Structure.MATERIALS[p.mat].reach * power
		var dir := (c - at).normalized()
		if d < 0.55 * reach:
			destroy(i, dir * 16.0 * (1.0 - d / (0.55 * reach) * 0.5))
		elif d < 2.4 * reach:
			var k := 1.0 - d / (2.4 * reach)
			var push := (dir + Vector3(0, 0.35, 0)).normalized() * (3.0 + 11.0 * k) / sqrt(maxf(p.mass, 0.3))
			free_piece(i, push, Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 4.0 * k)
		elif p.mat == "glass" and d < 7.0 * power:
			destroy(i, dir * (8.0 * (1.0 - d / (7.0 * power)) + 1.0))
	# The structural check runs on the next physics step, once for all the charges set off together.
	support_dirty = true
	support_wait = 0.0


## Works out what still stands. Weight flows down from every still piece to the ground: straight down through what
## it stands on, or sideways through what it is joined to, the way a real building carries its loads (slabs on
## columns, walls on slabs, bricks over a window on a steel lintel). A piece falls when there is no way down to the
## ground without reaching out sideways further than its material spans, or when the weight hanging off a sideways
## joint bends it past what that material can hold (concrete has its reinforcing bars, so it holds a lot; brick and
## stone hold little). Failures are taken out and the check runs again, so a collapse spreads the way it would.
func check_support() -> void:
	support_dirty = false
	for pass_n in 6:
		var failed := _support_pass()
		if failed.is_empty():
			break
		for i in failed:
			free_piece(i, Vector3(0, -0.3, 0))


func _support_pass() -> PackedInt32Array:
	var n := pieces.size()
	var best := PackedFloat64Array()
	best.resize(n)
	best.fill(INF)
	var parent := PackedInt32Array()
	parent.resize(n)
	parent.fill(-1)
	var order := PackedInt32Array()
	var heap: Array = []   # [cost, index], a binary heap
	for i in n:
		if _still(i) and (pieces[i].anchored or pieces[i].bolted):
			best[i] = 0.0
			_push(heap, [0.0, i])
	var done := PackedByteArray()
	done.resize(n)
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var cost: float = top[0]
		var i: int = top[1]
		if done[i]:
			continue
		done[i] = 1
		order.append(i)
		var a := pieces[i]
		for j in a.neighbours:
			if done[j] or not _still(j):
				continue
			var b := pieces[j]
			var stacked := b.pos.y > a.pos.y and absf(absf(a.pos.y - b.pos.y) - (a.size.y + b.size.y) / 2) < 0.04
			var step := 0.0 if stacked else Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length()
			var c2 := cost + step
			var span: float = Structure.MATERIALS[b.mat].span * SPAN_K
			if b.bearing:
				span = maxf(span, 1.0)
			if c2 > maxf(span, 0.6 if stacked else 0.0) + 0.01:
				continue
			# Prefer standing on something (cost 0) over hanging off a neighbour.
			if c2 < best[j] - 1e-6:
				best[j] = c2
				parent[j] = i
				_push(heap, [c2, j])
	last_parent = parent
	last_best = best
	var failed := PackedInt32Array()
	for i in n:
		if _still(i) and not done[i]:
			failed.append(i)
	# Weight: each piece passes its own weight and everything resting on it down to what holds it up. A piece standing
	# on several others shares its load among them by how much of it rests on each (a slab on three columns puts a
	# third on each); a piece hanging off the side passes it to the one it hangs from. Going through the pieces in
	# reverse of the order they were reached means every piece is done before the ones holding it.
	var rank := PackedInt32Array()
	rank.resize(n)
	rank.fill(-1)
	for k in order.size():
		rank[order[k]] = k
	var load := PackedFloat64Array()
	load.resize(n)
	var carried := PackedFloat64Array()   # load arriving at a piece from above, for the crushing check
	carried.resize(n)
	for k in range(order.size() - 1, -1, -1):
		var i := order[k]
		load[i] += pieces[i].mass
		var b := pieces[i]
		var under: Array = []
		var total := 0.0
		for j in b.neighbours:
			if rank[j] < 0 or rank[j] >= k:
				continue
			var a := pieces[j]
			if b.pos.y > a.pos.y and absf(absf(a.pos.y - b.pos.y) - (a.size.y + b.size.y) / 2) < 0.04:
				var share := _face_area(a, b)
				under.append([j, share])
				total += share
		if not under.is_empty():
			for u in under:
				var part: float = load[i] * u[1] / total
				load[u[0]] += part
				carried[u[0]] += part
		elif parent[i] >= 0:
			load[parent[i]] += load[i]
	last_load = load
	for k in order.size():
		var i := order[k]
		var h := parent[i]
		if h < 0:
			continue
		var a := pieces[h]
		var b := pieces[i]
		# Glass is held in its frame and carries nothing; it only breaks when hit or blasted.
		if a.mat == "glass" or b.mat == "glass":
			continue
		var stacked := b.pos.y > a.pos.y and absf(absf(a.pos.y - b.pos.y) - (a.size.y + b.size.y) / 2) < 0.04
		if stacked:
			# Crushing: everything standing on a piece against its own cross-section.
			var area := a.size.x * a.size.z
			var crush: float = STRENGTH[a.mat].crush * area
			if carried[h] > crush:
				failed.append(h)
				if debug_support: print("crush ", pieces[h].mat, " ", pieces[h].kind, " load ", carried[h], " cap ", crush, " at ", pieces[h].pos)
		else:
			# Bending: the weight hanging off a sideways joint times how far it reaches out.
			var lever := Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length()
			var face := _face_area(a, b)
			var hold: float = STRENGTH[b.mat].bend * face
			if load[i] * lever * 0.5 > hold:
				failed.append(i)
				if debug_support: print("bend ", a.mat, "-", b.mat, " ", b.kind, " load ", load[i], " lever ", lever, " hold ", hold, " face ", face, " at ", b.pos)
	return failed


## How strong each material is, in game units tuned so the buildings stand with room to spare and fail the way real
## ones do. crush: tonnes per square metre of cross-section a piece carries straight down. bend: tonne-metres per
## square metre of joint face a sideways joint holds (concrete's reinforcing bars make it many times brick's).
const STRENGTH := {
	"concrete": {"crush": 1800.0, "bend": 55.0},
	"steel": {"crush": 6000.0, "bend": 220.0},
	"wood": {"crush": 450.0, "bend": 30.0},
	"brick": {"crush": 950.0, "bend": 5.0},
	"stone": {"crush": 750.0, "bend": 6.0},
	"glass": {"crush": 60.0, "bend": 0.6},
}


func _face_area(a: Structure.Piece, b: Structure.Piece) -> float:
	var lo := Vector3(maxf(a.pos.x - a.size.x / 2, b.pos.x - b.size.x / 2), maxf(a.pos.y - a.size.y / 2, b.pos.y - b.size.y / 2), maxf(a.pos.z - a.size.z / 2, b.pos.z - b.size.z / 2))
	var hi := Vector3(minf(a.pos.x + a.size.x / 2, b.pos.x + b.size.x / 2), minf(a.pos.y + a.size.y / 2, b.pos.y + b.size.y / 2), minf(a.pos.z + a.size.z / 2, b.pos.z + b.size.z / 2))
	var e := (hi - lo).abs()
	# The face is the two largest extents of the overlap (the third is about zero where they touch).
	var v := [e.x, e.y, e.z]
	v.sort()
	return maxf(v[1] * v[2], 0.01)


func _still(i: int) -> bool:
	return alive[i] and not moving[i] and not hardened[i]


func _push(h: Array, e: Array) -> void:
	h.append(e)
	var k := h.size() - 1
	while k > 0:
		var p := (k - 1) >> 1
		if h[p][0] <= h[k][0]:
			break
		var t = h[p]; h[p] = h[k]; h[k] = t
		k = p


func _pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if not h.is_empty():
		h[0] = last
		var k := 0
		while true:
			var l := 2 * k + 1
			var r := l + 1
			var m := k
			if l < h.size() and h[l][0] < h[m][0]: m = l
			if r < h.size() and h[r][0] < h[m][0]: m = r
			if m == k: break
			var t = h[m]; h[m] = h[k]; h[k] = t
			k = m
	return top


func _physics_process(_dt: float) -> void:
	# Hard knocks from moving rubble free (or, for glass, shatter) the still pieces they hit.
	var knocked := 0
	for i in moving_list:
		if not alive[i]:
			continue
		var b := bodies[i]
		var st := PhysicsServer3D.body_get_direct_state(b)
		if st == null or st.sleeping:
			continue
		var v := st.linear_velocity
		var speed := v.length()
		if speed < 1.0:
			continue
		for c in st.get_contact_count():
			var other: RID = st.get_contact_collider(c)
			if not rid_to_piece.has(other):
				continue
			var j: int = rid_to_piece[other]
			if not alive[j] or moving[j]:
				continue
			var q := pieces[j]
			var safe: float = Structure.MATERIALS[q.mat].safe_impact * IMPACT_K
			# A light piece can't knock a heavy one loose however fast it goes.
			var heft := clampf(pieces[i].mass / maxf(q.mass, 0.05), 0.0, 2.0)
			if speed * sqrt(heft) > safe:
				free_piece(j, v * 0.3)
				knocked += 1
		if knocked >= MAX_KNOCKS_PER_STEP:
			break
		# Pieces that fall out of the world are tidied away.
		if st.transform.origin.y < -20:
			destroy(i)
	support_wait -= _dt
	if support_dirty and support_wait <= 0.0:
		var t0 := Time.get_ticks_usec()
		check_support()
		stats.support_ms = (Time.get_ticks_usec() - t0) / 1000.0
		support_wait = SUPPORT_EVERY
	settle_timer += _dt
	if settle_timer >= 0.25:
		_settle(settle_timer)
		settle_timer = 0.0


## Hardens pieces that have come to rest, and keeps the number awake within the budget.
func _settle(dt: float) -> void:
	var keep := PackedInt32Array()
	var awake: Array = []
	for i in moving_list:
		if not alive[i] or not moving[i]:
			continue
		var b := bodies[i]
		var sleeping: bool = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_SLEEPING)
		var v: Vector3 = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		var w: Vector3 = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
		var speed := v.length() + w.length() * 0.3
		if sleeping or speed < SETTLE_SPEED:
			calm[i] += dt
		else:
			calm[i] = 0.0
		var pos: Vector3 = (PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).origin
		# Only rubble lying low (on the ground or on other rubble) hardens: a piece still up in a building keeps going.
		if calm[i] >= SETTLE_TIME and (sleeping or pos.y < 6.0 or calm[i] >= SETTLE_TIME * 4):
			_harden(i)
			continue
		keep.append(i)
		if not sleeping:
			awake.append([speed, i])
	moving_list = keep
	stats.awake = awake.size()
	if awake.size() > AWAKE_BUDGET:
		awake.sort_custom(func(x, y): return x[0] < y[0])
		for k in awake.size() - AWAKE_BUDGET:
			_harden(awake[k][1])
		var still := PackedInt32Array()
		for i in moving_list:
			if moving[i]:
				still.append(i)
		moving_list = still


func _harden(i: int) -> void:
	var b := bodies[i]
	var t: Transform3D = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM)
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	moving[i] = 0
	hardened[i] = 1
	stats.hardened += 1
	var mm: MultiMesh = slot_mm[i]
	mm.set_instance_transform(slot_i[i], Transform3D(t.basis.scaled_local(pieces[i].size), t.origin))


## Hardened rubble becomes a rigid body again (a blast nearby, a hard hit, or what it rests on going).
func _wake(i: int) -> void:
	if not alive[i] or not hardened[i]:
		return
	hardened[i] = 0
	moving[i] = 1
	calm[i] = 0.0
	moving_list.append(i)
	var b := bodies[i]
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_SLEEPING, false)


func _process(dt: float) -> void:
	for e in shrinking.duplicate():
		e[1] += dt
		var k: float = 1.0 - clampf(e[1] / 0.25, 0.0, 1.0)
		var i: int = e[0]
		var t: Transform3D = e[2]
		var mm: MultiMesh = slot_mm[i]
		mm.set_instance_transform(slot_i[i], Transform3D(t.basis.scaled_local(pieces[i].size * maxf(k, 0.0001)), t.origin))
		if k <= 0.0:
			shrinking.erase(e)
	# The drawing follows the moving pieces (sleeping ones keep their last place).
	for i in moving_list:
		if not alive[i]:
			continue
		var b := bodies[i]
		if PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_SLEEPING):
			continue
		var t: Transform3D = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var mm: MultiMesh = slot_mm[i]
		mm.set_instance_transform(slot_i[i], Transform3D(t.basis.scaled_local(pieces[i].size), t.origin))


## Bearing pieces at the foot of a building, for scripted demolitions (the web version's script()).
func ground_columns(building: String, test: Callable, n := 8) -> Array:
	var out: Array = []
	var base := 0
	for s in structures:
		if s.name == building:
			break
		base += s.pieces.size()
	for i in pieces.size():
		var p := pieces[i]
		if not p.bearing or p.pos.y - p.size.y / 2 > 0.05:
			continue
		if i < base or i >= base + _count(building):
			continue
		if test.call(p):
			out.append(i)
	out.sort_custom(func(a, b): return pieces[a].pos.x < pieces[b].pos.x or (pieces[a].pos.x == pieces[b].pos.x and pieces[a].pos.z < pieces[b].pos.z))
	return out.slice(0, n)


func _count(building: String) -> int:
	for s in structures:
		if s.name == building:
			return s.pieces.size()
	return 0


func _exit_tree() -> void:
	for b in bodies:
		if b.is_valid():
			PhysicsServer3D.free_rid(b)
	for s in shapes.values():
		PhysicsServer3D.free_rid(s)
