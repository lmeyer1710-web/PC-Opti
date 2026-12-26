class_name PieceWorld
extends Node3D
## Every piece of every building: drawn with one multimesh per material, and each one a Jolt body. Pieces stand still
## (static bodies) until something frees them: a charge, losing what held them up, or a hard knock from falling rubble.
## Then they become rigid bodies and Jolt moves them; the drawing follows.

signal piece_destroyed(index: int, pos: Vector3, size: Vector3, mat: String, vel: Vector3)
signal piece_freed(index: int)

## How much of a material's span (Structure.MATERIALS) a piece may reach out from what holds it up before it falls.
const SPAN_K := 1.0
## How much of a support's reach a piece standing squarely on it takes back (metres).
const STACK_RELIEF := 0.8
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
var owner_of: PackedInt32Array      # piece -> index of its structure
var ranges: Array = []           # structure -> [first piece, count]
var dirty := {}                  # structures to check again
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
var dbg_parent := PackedInt32Array()
var dbg_best := PackedFloat64Array()

## Clusters: a run of pieces that loses its support together (a stretch of floor, a section of wall) falls as one
## body, the way a real slab comes down in one piece, instead of as a shower of separate bricks. If it is still
## joined to standing structure along one side, it first swings down on that edge like a hinge (the floor sagging and
## tearing), and lets go once it has bent too far. When it hits something hard enough, it breaks into its pieces.
## Fewer bodies while things fall, and a collapse that reads as heavy.
const CLUSTER_MIN := 6
const CELL := 4.0
const SHATTER_SPEED := 2.2
const HINGE_BREAK := 0.26          # radians (about 15 degrees) a hinged section bends before it tears away
const HINGE_MAX_TIME := 3.0
var clusters: Array = []           # {body, members, offsets, joint, age, last_speed, calm}
var cluster_of: PackedInt32Array


func build(w: World, list: Array[Structure]) -> void:
	world = w
	structures = list
	space = get_world_3d().space
	for k in structures.size():
		ranges.append([pieces.size(), structures[k].pieces.size()])
		for p in structures[k].pieces:
			index_of_id[p.id] = pieces.size()
			owner_of.append(k)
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
	cluster_of.resize(n)
	cluster_of.fill(-1)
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
	if cluster_of[i] >= 0:
		var c: Dictionary = clusters[cluster_of[i]]
		var t: Transform3D = PhysicsServer3D.body_get_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		return t * c.offsets[c.members.find(i)]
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
	dirty[owner_of[i]] = true
	piece_freed.emit(i)


## Takes a piece out altogether (blown to bits or shattered): its body goes and the effects take over.
func destroy(i: int, vel := Vector3.ZERO) -> void:
	if not alive[i]:
		return
	if cluster_of[i] >= 0:
		_shatter(cluster_of[i])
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
	dirty[owner_of[i]] = true
	piece_destroyed.emit(i, t.origin, pieces[i].size, pieces[i].mat, vel)


## A charge going off at `at`. Pieces right next to it are destroyed, pieces near it are thrown, and glass further out
## shatters. Then whatever lost its support falls.
func blast(at: Vector3, power := 1.0) -> void:
	for k in clusters.size():
		var c: Dictionary = clusters[k]
		if c.body.is_valid():
			var t: Transform3D = PhysicsServer3D.body_get_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
			if t.origin.distance_to(at) < 8.0 * power:
				_shatter(k)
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
	var which := dirty.keys()
	dirty.clear()
	if which.is_empty():
		return
	_fall(_structural_failures(which, _still_mask()))


## Lets go of the pieces the structural check found unsupported: connected runs of them fall as clusters, odd
## pieces on their own.
func _fall(failed: PackedInt32Array) -> void:
	var is_failed := {}
	for i in failed:
		is_failed[i] = true
	var seen := {}
	for i in failed:
		if seen.has(i) or not _still(i):
			continue
		var group := PackedInt32Array()
		var stack := [i]
		seen[i] = true
		while not stack.is_empty():
			var a: int = stack.pop_back()
			group.append(a)
			for j in pieces[a].neighbours:
				if is_failed.has(j) and not seen.has(j) and _still(j):
					seen[j] = true
					stack.append(j)
		var solid := PackedInt32Array()
		for a in group:
			if pieces[a].mat == "glass":
				destroy(a, Vector3(0, -1, 0))
			else:
				solid.append(a)
		# A big run is cut into sections about a storey high and a few metres across, so a falling building comes
		# down floor by floor and wall by wall instead of as one rigid block.
		var cells := {}
		for a in solid:
			var c := Vector3i((pieces[a].pos / Vector3(CELL, 3.6, CELL)).floor())
			if not cells.has(c):
				cells[c] = PackedInt32Array()
			cells[c].append(a)
		for part in cells.values():
			if part.size() >= CLUSTER_MIN:
				_make_cluster(part)
			else:
				for a in part:
					free_piece(a, Vector3(0, -0.3, 0))


var _last_check_ms := 0.0

func _still_mask() -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(pieces.size())
	for i in pieces.size():
		m[i] = 1 if _still(i) else 0
	return m


## Runs the check over the given buildings until nothing more fails (a collapse spreading), on a copy of which
## pieces are still standing. Safe to run on a worker thread: it only reads the pieces.
func _structural_failures(which: Array, mask: PackedByteArray) -> PackedInt32Array:
	var t0 := Time.get_ticks_usec()
	var all := PackedInt32Array()
	for pass_n in 6:
		var failed := PackedInt32Array()
		for k in which:
			failed.append_array(_support_pass(ranges[k][0], ranges[k][1], mask))
		if failed.is_empty():
			break
		for i in failed:
			if mask[i]:
				mask[i] = 0
				all.append(i)
	_last_check_ms = (Time.get_ticks_usec() - t0) / 1000.0
	return all


func _support_pass(first: int, count: int, mask: PackedByteArray) -> PackedInt32Array:
	var n := pieces.size()
	var last := n if count < 0 else first + count
	# 1. Can each piece reach the ground? A search outwards from the pieces on the ground. Standing on something
	#    (its centre over what is under it) costs nothing; hanging off a neighbour costs the distance between them,
	#    added up along a run of hanging pieces and limited by the hanging piece's material span.
	var best := PackedFloat64Array()
	best.resize(n)
	best.fill(INF)
	var done := PackedByteArray()
	done.resize(n)
	var rank := PackedInt32Array()
	rank.resize(n)
	rank.fill(-1)
	var order := PackedInt32Array()
	var parent := PackedInt32Array()
	parent.resize(n)
	parent.fill(-1)
	var heap: Array = []   # [cost, index], a binary heap
	for i in range(first, last):
		if mask[i] and (pieces[i].anchored or pieces[i].bolted):
			best[i] = 0.0
			_push(heap, [0.0, i])
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var cost: float = top[0]
		var i: int = top[1]
		if done[i]:
			continue
		done[i] = 1
		rank[i] = order.size()
		order.append(i)
		var a := pieces[i]
		# Glass is held by its frame and holds nothing up itself.
		if a.mat == "glass":
			continue
		for j in a.neighbours:
			if done[j] or not mask[j]:
				continue
			var b := pieces[j]
			# Nothing is held up by what rests on top of it: a floor can't hang from the wall standing on it.
			if b.pos.y + b.size.y / 2 <= a.pos.y - a.size.y / 2 + 0.03:
				continue
			# A column or bearing wall has to land on something that is itself held up squarely (another column,
			# a wall, a beam on columns, the ground), as in a real building: not on a floor that is only hanging.
			if b.bearing and _on_top(a, b) and cost > 99.0:
				continue
			# Standing on something takes back only part of how far the support has reached out: a wall on a
			# well-held floor is fine, but weight can't zig-zag sideways for free, wall to lintel to wall to lintel.
			var c2 := maxf(cost - STACK_RELIEF, 0.0) if _on_top(a, b) else cost + Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length()
			if not _on_top(a, b):
				var span: float = Structure.MATERIALS[b.mat].span * SPAN_K
				if b.bearing:
					span = maxf(span, 1.0)
				if c2 > span + 0.01:
					continue
			if c2 < best[j] - 1e-6:
				best[j] = c2
				parent[j] = i
				_push(heap, [c2, j])
	if debug_support:
		dbg_parent = parent
		dbg_best = best
	var failed := PackedInt32Array()
	for i in range(first, last):
		if mask[i] and not done[i]:
			failed.append(i)
	# 2. Weight. Each piece passes its own weight and everything resting on it down to the pieces holding it: shared
	#    among everything it stands on, by how much of it rests on each (a slab on three columns puts a third on
	#    each), or, if it stands on nothing, among the neighbours it hangs off. Going through the pieces in reverse
	#    of the order they were reached means each is done before the pieces holding it.
	var load := PackedFloat64Array()
	load.resize(n)
	var carried := PackedFloat64Array()   # weight arriving from above, for crushing
	carried.resize(n)
	# Weight moves downwards, so the pieces are taken from the top down (and, at one height, furthest from a
	# support first), which gives every piece all its load before it passes it on.
	var seq: Array = Array(order)
	seq.sort_custom(func(x, y):
		var hx := pieces[x].pos.y - pieces[x].size.y / 2
		var hy := pieces[y].pos.y - pieces[y].size.y / 2
		if absf(hx - hy) > 0.01:
			return hx > hy
		return best[x] > best[y])
	var at := PackedInt32Array()
	at.resize(n)
	at.fill(-1)
	for k in seq.size():
		at[seq[k]] = k
	for k in seq.size():
		var i: int = seq[k]
		var b := pieces[i]
		load[i] += b.mass
		if b.anchored or b.bolted:
			continue   # standing on the ground: the ground takes it
		# Everything it rests on or is joined to on the sides shares its weight: most to what it stands squarely
		# on, less to what it rests on off-centre, least to side joints (a floor slab is held mostly by its columns
		# but also by the slab around it). Off-centre and side shares bend the joint they go through.
		var holders: Array = []   # [index, weight, kind: 0 on top, 1 off-centre, 2 side, section]
		var total := 0.0
		for j in b.neighbours:
			if at[j] <= k:
				continue
			var a := pieces[j]
			if a.mat == "glass":
				continue
			var resting := b.pos.y > a.pos.y and absf(absf(a.pos.y - b.pos.y) - (a.size.y + b.size.y) / 2) < 0.04
			var f := _face_area(a, b)
			var w := 0.0
			var kind := 0
			if resting and _on_top(a, b):
				w = f
			elif resting:
				w = f * 0.5; kind = 1
			elif a.pos.y - a.size.y / 2 < b.pos.y + b.size.y / 2 - 0.02:
				w = f * 0.3; kind = 2
			else:
				continue
			# A hanging piece only leans on neighbours nearer to a support than itself, so weight flows towards the
			# columns and walls, never away from them.
			if kind > 0 and best[j] >= best[i] - 1e-6:
				continue
			holders.append([j, w, kind])
			total += w
		if holders.is_empty():
			continue
		# Something standing squarely on supports gives them all its weight (a brick on the course below doesn't
		# hang off the bricks beside it); only what has nothing squarely under it leans on the rest.
		var square := holders.filter(func(u): return u[2] == 0)
		if not square.is_empty():
			holders = square
			total = 0.0
			for u in holders:
				total += u[1]
		var bent := false
		for u in holders:
			var j: int = u[0]
			var part: float = load[i] * u[1] / total
			load[j] += part
			if u[2] < 2:
				carried[j] += part
			if u[2] == 0 or b.mat == "glass" or pieces[j].mat == "glass":
				continue
			var a := pieces[j]
			var lever := 0.0
			var hold := 0.0
			if u[2] == 1:
				# Off-centre: how far its centre sits beyond the edge of what it rests on, bending its own section.
				lever = Vector2(maxf(absf(b.pos.x - a.pos.x) - a.size.x / 2, 0.0), maxf(absf(b.pos.z - a.pos.z) - a.size.z / 2, 0.0)).length() * 2.0
				hold = STRENGTH[b.mat].bend * minf(b.size.x, b.size.z) * b.size.y * b.size.y / 6.0 * 3.0
			else:
				lever = Vector2(a.pos.x - b.pos.x, a.pos.z - b.pos.z).length()
				hold = STRENGTH[b.mat].bend * _section(a, b)
			if part * lever * 0.5 > hold:
				bent = true
				if debug_support: print("bend ", a.mat, "-", b.mat, " ", b.kind, " kind ", u[2], " part ", part, " lever ", lever, " hold ", hold, " at ", b.pos)
		if bent:
			failed.append(i)
	# 4. Crushing: everything standing on a piece against its own cross-section.
	for i in order:
		var a := pieces[i]
		if a.mat == "glass" or carried[i] <= 0.0:
			continue
		var crush: float = STRENGTH[a.mat].crush * a.size.x * a.size.z
		if carried[i] > crush:
			failed.append(i)
			if debug_support: print("crush ", a.mat, " ", a.kind, " load ", carried[i], " cap ", crush, " at ", a.pos)
	return failed


## Whether b stands on a: resting on its top face, with b's centre over it (give or take a quarter metre).
func _on_top(a: Structure.Piece, b: Structure.Piece) -> bool:
	if b.pos.y <= a.pos.y or absf(absf(a.pos.y - b.pos.y) - (a.size.y + b.size.y) / 2) > 0.04:
		return false
	return absf(b.pos.x - a.pos.x) <= a.size.x / 2 + 0.25 and absf(b.pos.z - a.pos.z) <= a.size.z / 2 + 0.25


## How strong each material is, in game units tuned so the buildings stand with room to spare and fail the way real
## ones do. crush: tonnes per square metre of cross-section a piece carries straight down. bend: how hard a sideways
## joint resists bending, per unit of its section (width times depth squared over six, as for a real beam), so a deep
## joint holds far more than a thin one. Concrete's reinforcing bars make it many times brick or stone.
const STRENGTH := {
	"concrete": {"crush": 1800.0, "bend": 1500.0},
	"steel": {"crush": 6000.0, "bend": 90000.0},
	"wood": {"crush": 450.0, "bend": 3200.0},
	"brick": {"crush": 950.0, "bend": 160.0},
	"stone": {"crush": 750.0, "bend": 320.0},
	"glass": {"crush": 60.0, "bend": 5.0},
}


func _face_area(a: Structure.Piece, b: Structure.Piece) -> float:
	var lo := Vector3(maxf(a.pos.x - a.size.x / 2, b.pos.x - b.size.x / 2), maxf(a.pos.y - a.size.y / 2, b.pos.y - b.size.y / 2), maxf(a.pos.z - a.size.z / 2, b.pos.z - b.size.z / 2))
	var hi := Vector3(minf(a.pos.x + a.size.x / 2, b.pos.x + b.size.x / 2), minf(a.pos.y + a.size.y / 2, b.pos.y + b.size.y / 2), minf(a.pos.z + a.size.z / 2, b.pos.z + b.size.z / 2))
	var e := (hi - lo).abs()
	# The face is the two largest extents of the overlap (the third is about zero where they touch).
	var v := [e.x, e.y, e.z]
	v.sort()
	return maxf(v[1] * v[2], 0.01)


## The bending section of the joint between two pieces: width times depth squared over six. Depth is the joint's
## height (a slab bends over its thickness), width the other way along the face.
func _section(a: Structure.Piece, b: Structure.Piece) -> float:
	var lo := (a.pos - a.size / 2).max(b.pos - b.size / 2)
	var hi := (a.pos + a.size / 2).min(b.pos + b.size / 2)
	var e := (hi - lo).abs()
	var depth := e.y
	var width := maxf(e.x, e.z)
	return maxf(width * depth * depth / 6.0, 0.0005)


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
	_step_clusters(_dt)
	support_wait -= _dt
	if support_dirty and support_wait <= 0.0:
		check_support()
		stats.support_ms = _last_check_ms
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


func _make_cluster(members: PackedInt32Array) -> void:
	var total := 0.0
	var com := Vector3.ZERO
	for i in members:
		total += pieces[i].mass
		com += pieces[i].pos * pieces[i].mass
	com /= maxf(total, 1e-6)
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	var offsets: Array = []
	var k := clusters.size()
	for i in members:
		var off := Transform3D(Basis(), pieces[i].pos - com)
		PhysicsServer3D.body_add_shape(body, _shape_for(pieces[i].size), off)
		offsets.append(off)
		PhysicsServer3D.body_set_space(bodies[i], RID())
		moving[i] = 1
		hardened[i] = 0
		cluster_of[i] = k
		dirty[owner_of[i]] = true
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, clampf(total * 0.5, 2.0, 40.0))
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_FRICTION, 0.8)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.3)
	PhysicsServer3D.body_set_max_contacts_reported(body, 8)
	PhysicsServer3D.body_set_space(body, space)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), com))
	rid_to_cluster[body] = k
	# Still joined to standing structure? Then it hinges down on that edge first.
	var contacts: Array = []
	var holder := -1
	for i in members:
		for j in pieces[i].neighbours:
			if _still(j) and pieces[j].mat != "glass":
				contacts.append((pieces[i].pos + pieces[j].pos) * 0.5)
				holder = j
	var joint := RID()
	if not contacts.is_empty() and holder >= 0:
		var pivot := Vector3.ZERO
		for c in contacts:
			pivot += c
		pivot /= contacts.size()
		var out := Vector3(com.x - pivot.x, 0, com.z - pivot.z)
		if out.length() > 0.3:
			var axis := out.normalized().cross(Vector3.UP).normalized()
			var basis := Basis(axis.cross(Vector3.UP), Vector3.UP, axis).orthonormalized()
			joint = PhysicsServer3D.joint_create()
			PhysicsServer3D.joint_make_hinge(joint, body, Transform3D(basis, pivot - com), bodies[holder], Transform3D(basis, pivot - pieces[holder].pos))
	clusters.append({"body": body, "members": members, "offsets": offsets, "joint": joint, "age": 0.0, "last_speed": 0.0, "calm": 0.0, "mass": total})
	stats.freed += members.size()
	support_dirty = true


var rid_to_cluster := {}

func _step_clusters(dt: float) -> void:
	for k in clusters.size():
		var c: Dictionary = clusters[k]
		if not c.body.is_valid():
			continue
		c.age += dt
		var st := PhysicsServer3D.body_get_direct_state(c.body)
		if st == null:
			continue
		var speed := st.linear_velocity.length() + st.angular_velocity.length() * 2.0
		if c.joint.is_valid():
			var bent := st.transform.basis.get_rotation_quaternion().get_angle()
			if bent > HINGE_BREAK or c.age > HINGE_MAX_TIME:
				PhysicsServer3D.free_rid(c.joint)
				c.joint = RID()
				hinge_torn.emit(st.transform.origin)
		# A hard landing breaks it into its pieces; so does coming to rest (then the pieces harden as rubble).
		var hit := false
		for n in st.get_contact_count():
			var other: RID = st.get_contact_collider(n)
			if rid_to_piece.has(other):
				var j: int = rid_to_piece[other]
				if alive[j] and not moving[j]:
					var q := pieces[j]
					var heft := clampf(c.mass / maxf(q.mass, 0.05), 0.0, 4.0)
					if c.last_speed * sqrt(heft) > Structure.MATERIALS[q.mat].safe_impact * IMPACT_K:
						free_piece(j, st.linear_velocity * 0.3)
			hit = true
		if hit and c.last_speed > SHATTER_SPEED and not c.joint.is_valid():
			_shatter(k)
			continue
		if speed < 0.2:
			c.calm += dt
			if c.calm > 0.6:
				_shatter(k)
				continue
		else:
			c.calm = 0.0
		c.last_speed = st.linear_velocity.length()


signal hinge_torn(pos: Vector3)

## Breaks a cluster into its pieces, each moving as the cluster was.
func _shatter(k: int) -> void:
	var c: Dictionary = clusters[k]
	if not c.body.is_valid():
		return
	var st := PhysicsServer3D.body_get_direct_state(c.body)
	var t: Transform3D = st.transform
	var v := st.linear_velocity
	var w := st.angular_velocity
	if c.joint.is_valid():
		PhysicsServer3D.free_rid(c.joint)
	for n in c.members.size():
		var i: int = c.members[n]
		cluster_of[i] = -1
		if not alive[i]:
			continue
		var pt: Transform3D = t * c.offsets[n]
		var b := bodies[i]
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, pt)
		PhysicsServer3D.body_set_space(b, space)
		moving[i] = 0
		free_piece(i, v + w.cross(pt.origin - t.origin), w)
		stats.freed -= 1
	rid_to_cluster.erase(c.body)
	PhysicsServer3D.free_rid(c.body)
	c.body = RID()
	c.joint = RID()


func _process(dt: float) -> void:
	for c in clusters:
		if not c.body.is_valid():
			continue
		var t: Transform3D = PhysicsServer3D.body_get_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		for n in c.members.size():
			var i: int = c.members[n]
			var pt: Transform3D = t * c.offsets[n]
			var mm: MultiMesh = slot_mm[i]
			mm.set_instance_transform(slot_i[i], Transform3D(pt.basis.scaled_local(pieces[i].size), pt.origin))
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
	for c in clusters:
		if c.joint.is_valid():
			PhysicsServer3D.free_rid(c.joint)
		if c.body.is_valid():
			PhysicsServer3D.free_rid(c.body)
	for b in bodies:
		if b.is_valid():
			PhysicsServer3D.free_rid(b)
	for s in shapes.values():
		PhysicsServer3D.free_rid(s)
