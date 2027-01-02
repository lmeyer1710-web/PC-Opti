class_name PieceWorld
extends Node3D
## Every piece of every building: drawn with one multimesh per material, and each one a Jolt body. Pieces stand still
## (static bodies) until something frees them: a charge, losing what held them up, or a hard knock from falling rubble.
## Then they become rigid bodies and Jolt moves them; the drawing follows.

signal piece_destroyed(index: int, pos: Vector3, size: Vector3, mat: String, vel: Vector3, debris: float)
signal piece_freed(index: int)
## An interior piece broken (within the step's budget): the debris code breaks it into boards, studs and panels.
signal interior_broken(index: int, xform: Transform3D, size: Vector3, mat: String, color: Color, vel: Vector3)
## Once a physics step, the places where something that could hold things up started to fall or was destroyed: a box
## over each such piece, from its middle to a little above its top. Whatever lies still in them has lost what it lay on.
signal support_gone(boxes: Array)

## A knock harder than a material's safe_impact (m/s) times this frees the piece it hits.
const IMPACT_K := 1.35
## The most pieces knocks may free in one physics step (keeps a big collapse from stalling one frame).
const MAX_KNOCKS_PER_STEP := 40
## A brittle piece landing faster than this (m/s) breaks into jagged chunks.
const SMASH_SPEED := 11.0
## A ceiling tile landing faster than this (m/s) crumbles to dust: mineral fibre has next to no strength.
const TILE_SMASH_SPEED := 4.0
const MAX_SMASH_PER_STEP := 8

var world: World
var pieces: Array[Structure.Piece] = []
var structures: Array[Structure] = []
var bodies: Array[RID] = []
var alive: PackedByteArray
var moving: PackedByteArray        # 1 while a piece is a rigid body
var hardened: PackedByteArray      # 1 once fallen rubble has settled and turned back into a still body
## 1 for a foundation member that has given way in the ground (a pile that crushed, plunged or pulled out, a raft cell
## or pile cap that sank with it): it stays where it is, fixed in the ground and drawn sunk, but holds nothing up any
## more (see sink()).
var sunk: PackedByteArray
## How far (m) the ground has let a foundation member settle so far (Soil): drawn on it and on what stands on it.
var ground_settle := {}
## A foundation member gave way in the ground (sink()).
signal piece_sunk(index: int)
var calm: PackedFloat32Array       # seconds a moving piece has been nearly still
var landed_on: PackedByteArray     # 1 once a loose piece has come down on something (see RUBBLE_DRAG)
var creeping: PackedByteArray      # 1 while landed rubble creeps too slowly for rubble drag (see CREEP_DAMP)
var jit_at: PackedVector3Array     # where landed rubble was when it last moved more than JITTER_BOX (see JITTER_TIME)
var jit_t: PackedFloat32Array      # seconds since then, or -1 before it has landed
var slide_t: PackedFloat32Array    # seconds landed rubble has kept slower than SLIDE_SPEED (see SLIDE_TIME)
var damage: PackedFloat32Array     # 0 to 1: what a piece has taken (blasts near it, hard knocks); weakens it for good
var drawn_damage: PackedFloat32Array   # what its surface shows: its damage, or how hard it is working, whichever is more
var base_color: PackedColorArray
var reporting: PackedByteArray     # 1 while Jolt collects contacts for a piece (only while it moves fast enough to matter)
var moving_list: PackedInt32Array = PackedInt32Array()
var slot_mm: Array = []            # piece -> MultiMesh
## Standing pieces and fallen ones are drawn from two multimeshes per material, the same slots in each. The standing
## ones sit on their own render layer, which the particles' landing map (fx.gd's height field) leaves out: seen from
## above a standing building is its roof, and chips and glass breaking inside it took that roof for the ground and
## stopped in mid-air. Once a piece starts to move it is drawn from the rubble multimesh instead (_to_rubble).
const STANDING_LAYER := 1 << 10
var rubble_of := {}                # standing MultiMesh -> its rubble twin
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
var stats := {"freed": 0, "sunk": 0, "destroyed": 0, "hardened": 0, "awake": 0, "clumps": 0, "yielded": 0, "struck": 0, "toppled": 0, "crushed": 0, "local": 0, "physics_ms": 0.0, "support_ms": 0.0}

## Settle and harden: a fallen piece that has stayed nearly still for this long stops being simulated and becomes a
## still body where it lies (so a whole block of rubble costs almost nothing). A new blast or a hard hit wakes it.
const SETTLE_SPEED := 0.12
const SETTLE_TIME := 1.2
## The most rigid bodies awake at once; past this the slowest are hardened first.
const AWAKE_BUDGET := 2200
## Rubble that has landed settles sooner than a piece still up in the air: low down and nearly still for this long, it
## hardens where it lies, so a heap stops spreading once it has come to rest instead of creeping outwards for seconds.
const SETTLE_TIME_LOW := 0.75
## Rubble that has landed up in the wreck (on a floor still standing, a stair, a heap high in the building) hardens
## after SETTLE_TIME like rubble on the ground. It used to wait four times as long unless the physics engine had put it
## to sleep, and the engine keeps a whole heap awake while any one piece in it still moves: in the hotel bench the last
## seconds before everything was still were pieces lying at 7 to 9 m with no speed at all, awake for 3 to 4.5 s, waiting
## for SETTLE_TIME * 4. If what it lies on goes later, it is woken again (_lost, _run_audit), so hardening it early
## keeps nothing up that should fall.
## Creeping rubble: below REPORT_SPEED a landed piece is off the list of pieces given rubble drag each step, and on a
## heap's slope it used to slide and roll on at 0.3 to 1 m/s for two or three seconds (a beam working its way down a
## pile from 6 m to 3.5 m), where real broken concrete and brick, jagged and catching on everything, stops within a
## moment. So landed rubble creeping slower than REPORT_SPEED is damped this hard (per second, linear and turning) until
## it rests or is knocked to more than REPORT_SPEED * 1.25 again, when it gets its ordinary air drag back. A fall or a
## tumble off a ledge is faster than that and is not touched.
const CREEP_DAMP := 4.0
const CREEP_ANGULAR_DAMP := 4.0
## Jittering rubble: a piece wedged among still rubble (or half sunk into a heap that hardened round it) can be pushed
## to and fro by the physics engine for seconds without ever getting slow enough to count as calm, going nowhere. In
## the hotel bench, once creeping was damped, the last piece awake was a brick from a bearing wall lying at 0.5 m that
## shook at 0.2 to 0.9 m/s (turning at 0.5 to 1.8 rad/s) for over three seconds. So landed rubble slower than
## REST_SPEED that has stayed within JITTER_BOX (m) of one place for JITTER_TIME (s) has come to rest, however it shakes,
## and hardens where it is. Rubble really sliding or rolling down a heap leaves the box long before that.
const JITTER_BOX := 0.25
const JITTER_TIME := 1.5
## Sliding rubble: with creeping damped and shaking rubble hardened, the last piece awake in the hotel bench was usually
## one landed piece sliding steadily down a steep rubble slope at 0.4 to 0.7 m/s, too fast to count as calm and moving
## too far to count as shaking, for seconds after everything round it had stopped. Real broken concrete and brick on a
## heap catches and stops long before that. So landed loose rubble that has stayed slower than SLIDE_SPEED (m/s) for
## SLIDE_TIME (s) has come to rest wherever it has got to, however far it moved, and hardens there. A fall off a ledge
## or a tumble down the heap is faster than that and starts the count again. Pieces riding a falling section, a topple
## or a clump, steel hinge pairs and interior pieces keep their own rules; if what the piece lies on goes later, it is
## woken again (_lost, _run_audit).
const SLIDE_SPEED := 0.7
const SLIDE_TIME := 2.0
## Rubble keeps to a heap. Real rubble is jagged: broken slabs and bricks catch on each other and on the ground, and a
## heap of them barely slides, where smooth boxes would skate and topple outwards across the square. So once a loose
## piece (or a falling section) has come down on something, its sideways speed is taken off at this rate (per second)
## and kept below RUBBLE_SIDE_MAX (m/s), while its fall is left alone. It still tumbles and slumps, but stays close to
## where it came down.
const RUBBLE_DRAG := 2.5
const RUBBLE_SIDE_MAX := 3.0
## A falling section breaking up on a hard landing spends most of its sideways motion and spin in the impact: its
## pieces keep this much of them, rather than flying on as if the section had never hit anything.
const SHATTER_KEEP := 0.5
## How often the structural check may run while things are falling (seconds).
const SUPPORT_EVERY := 0.1
var solver: StructureSolver
## Which structural check runs: "classic" (StructureSolver: weight passed down piece by piece, a quick estimate) or
## "frame" (FrameSolver: a real frame analysis in C++, when its extension is there). Set before a block is built, or
## switched while it stands with set_check_kind. Main keeps the choice in the player's settings. The environment
## variable BLOCK_CITY_CHECK=frame starts every block with the frame check (to run the tests on it).
static var check_kind := "frame" if OS.get_environment("BLOCK_CITY_CHECK") == "frame" else "classic"
## Live structures (LiveFrame): every building is one physical structure in Jolt the whole time, held together by
## breakable joints, so it leans, rocks and goes over as a whole by the physics. Off, buildings stand still until the
## structural check lets pieces go, as before. Main keeps the choice in the player's settings; BLOCK_CITY_LIVE=1
## starts every block with it (tests).
static var live_mode := OS.get_environment("BLOCK_CITY_LIVE") != ""
var live: LiveFrame = null
## Frame check: how much the real sag is drawn larger than it is (it is centimetres, too little to see from the street
## until a floor nears failure), and the most drawn.
const FRAME_SAG_DRAW := 8.0
const FRAME_SAG_MAX := 0.35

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
var active: PackedInt32Array = PackedInt32Array()   # indices of clusters still falling (the rest are finished)
var cluster_of: PackedInt32Array

## The insides: partitions, ceiling tiles and what they hang from, furniture and light fixtures. They hold nothing of
## the structure up, so they stay still bodies, drawn but not simulated, until something hits them or what holds them
## goes. Loose, they don't collide with each other (they sit on their own collision layer and only look for the
## structure, the ground and the rubble), they come to rest quickly, and when they break they go mostly to dust.
var interior: PackedByteArray
const INTERIOR_LAYER := 2
## An interior piece knocked loose lies still for this long (s) before it hardens, far sooner than structural rubble.
const INTERIOR_SETTLE := 0.3
## The most interior pieces a physics step breaks with dust and chunks; past this they vanish under the dust already
## thrown up, which costs nothing.
const INTERIOR_DUST_PER_STEP := 24
var _dust_step := -1
var _dust_left := 0
## True while destroy() reports an interior piece breaking, so the chunks it leaves are few, small and short-lived
## (fragments.gd reads it).
var breaking_interior := false


static func is_interior(p: Structure.Piece) -> bool:
	return p.part == "furniture" or p.hangs or p.mat in ["plaster", "ceiling_tile", "fabric", "fixture"]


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
	sunk.resize(n)
	sunk.fill(0)
	calm.resize(n)
	landed_on.resize(n)
	creeping.resize(n)
	creeping.fill(0)
	jit_at.resize(n)
	jit_t.resize(n)
	jit_t.fill(-1.0)
	slide_t.resize(n)
	slide_t.fill(0.0)
	reporting.resize(n)
	damage.resize(n)
	drawn_damage.resize(n)
	ductility.resize(n)
	for i in n:
		var q := pieces[i]
		var fam := Structure.family(q.mat)
		var duct := 1.0
		if fam == "steel":
			duct = DUCTILITY.steel
		elif q.rebar > 0.0:
			duct = DUCTILITY.rebar
		elif fam == "wood":
			duct = DUCTILITY.wood
		elif fam in ["brick", "stone", "glass"] or q.rebar == 0.0:
			duct = DUCTILITY.brittle
		ductility[i] = duct
	base_color.resize(n)
	cluster_of.resize(n)
	cluster_of.fill(-1)
	interior.resize(n)
	for i in n:
		interior[i] = 1 if is_interior(pieces[i]) else 0
	# A piece held only by the insides is one of them too: a door leaf hung in a partition.
	var also := PackedInt32Array()
	for i in n:
		var p := pieces[i]
		if interior[i] or p.anchored or p.bolted or p.neighbours.is_empty():
			continue
		var only_inside := true
		for j in p.neighbours:
			if not interior[j]:
				only_inside = false
				break
		if only_inside:
			also.append(i)
	for i in also:
		interior[i] = 1
	slot_i.resize(n)
	slot_mm.resize(n)
	bodies.resize(n)
	_make_meshes()
	_make_bodies()
	solver = _make_solver()
	_prepare_sag()
	_prepare_drop()
	# The floors' sag as built (a floor carrying a lot already bends a little), drawn from the start.
	for k in structures.size():
		dirty[k] = true
	check_support()
	pending.clear()
	for i in sag_target:
		sag[i] = sag_target[i]
	# The blasts' lookup grid and each piece's size and material, made now rather than in the frame the first charge
	# goes off (on the diagrid towers that alone was a stutter).
	_near(Vector3.ZERO, 0.0)
	if live_mode:
		_go_live()


## Makes every building a live structure (see live_mode).
func _go_live() -> void:
	live = LiveFrame.new()
	live.build(self)
	_tell_solver_live()


func _tell_solver_live() -> void:
	solver.live_first.clear()
	if live == null:
		return
	for b in live.blocks:
		solver.live_first[ranges[b.owner][0]] = true


func _make_solver() -> StructureSolver:
	var s: StructureSolver
	if check_kind == "frame" and FrameSolver.available():
		s = FrameSolver.new(pieces, ranges, interior)
	else:
		s = StructureSolver.new(pieces, ranges, interior)
	s.delayed = true
	return s


## The structural check in use: "frame" or "classic" ("frame" only when its extension is there).
func check_in_use() -> String:
	return "frame" if solver is FrameSolver else "classic"


## Switches the structural check while the block stands: everything still standing is checked again by the new one,
## with what has torn and what is damaged kept. Returns the check now in use.
func set_check_kind(kind: String) -> String:
	check_kind = kind
	if solver == null:
		return check_in_use()
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	solver = _make_solver()
	_tell_solver_live()
	for k in structures.size():
		dirty[k] = true
	check_support()
	return check_in_use()


static func lit(id: int) -> bool:
	return ((id * 2246822519) & 0xFFFFFFFF) % 100 < 26


## How weathered the building that piece id belongs to is, 0.25 to 1 (the shader's grime and its slight shift of
## colour per building); 0 for loose scenery. Buildings number their pieces from their own base (20000 for the hotel
## and so on), so the base picks the building.
static func wear_of(id: int) -> float:
	var key := id / 10000 if id >= 10000 else id / 1000
	return 0.25 + (((key * 2246822519 + 374761393) & 0xFFFFFFFF) % 1000) / 1000.0 * 0.75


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
		mm.instance_count = idx.size() + (SPARE_STEEL if m == "steel" else 0)
		if m == "steel":
			steel_mm = mm
			for k in SPARE_STEEL:
				var slot := idx.size() + k
				spare_slots.append(slot)
				mm.set_instance_transform(slot, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
				mm.set_instance_color(slot, Color(1, 1, 1))
		for k in idx.size():
			var i := idx[k]
			var p := pieces[i]
			slot_mm[i] = mm
			slot_i[i] = k
			mm.set_instance_transform(k, Transform3D(p.look(), p.pos))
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
			base_color[i] = c
			mm.set_instance_color(k, c)
			# Glass: how brightly the room behind it is lit. Fixtures start dark; the wiring lights the ones with power.
			var w := glow if m == "glass" else (0.0 if m == "fixture" else wear_of(p.id))
			mm.set_instance_custom_data(k, Color(p.pos.x, p.pos.y, p.pos.z, w))
		var rm := MultiMesh.new()
		rm.transform_format = MultiMesh.TRANSFORM_3D
		rm.use_colors = true
		rm.use_custom_data = true
		rm.mesh = cube
		rm.instance_count = idx.size()
		for k in idx.size():
			rm.set_instance_transform(k, HIDDEN)
		rubble_of[mm] = rm
		# Glass casts no shadow; nor do ceiling tiles and light fittings, which sit under a slab that already does, so
		# the sun's shadow maps skip a few thousand boxes nobody would see the shadows of.
		var no_shadow: bool = m in ["glass", "ceiling_tile", "fixture"]
		for pair in [[mm, STANDING_LAYER], [rm, 1]]:
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = pair[0]
			mi.layers = pair[1]
			mi.material_override = world.mats.get(m, world.mats.concrete)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if no_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mi)


static var HIDDEN := Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0))

## Moves a piece's drawing from the standing multimesh to the rubble one (once; later calls do nothing).
func _to_rubble(i: int) -> void:
	var mm: MultiMesh = slot_mm[i]
	if not rubble_of.has(mm):
		return
	var rm: MultiMesh = rubble_of[mm]
	var k := slot_i[i]
	rm.set_instance_transform(k, mm.get_instance_transform(k))
	rm.set_instance_color(k, mm.get_instance_color(k))
	rm.set_instance_custom_data(k, mm.get_instance_custom_data(k))
	mm.set_instance_transform(k, HIDDEN)
	slot_mm[i] = rm


func _shape_for(size: Vector3) -> RID:
	var key := Vector3i((size * 1000).round())
	if shapes.has(key):
		return shapes[key]
	var s := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(s, (size * 0.5 - Vector3.ONE * 0.003).max(Vector3.ONE * 0.01))
	shapes[key] = s
	return s


## Adds piece i's collision shape to a body, at off in the body's frame: its box, or for a member drawn along a slope
## (Structure.Piece.axis) a box of its bar turned along its axis, a little short of each end so the bars of one
## member, and its ends against the gussets, don't start out pressed into each other once it falls.
func _add_shape(body: RID, i: int, off := Transform3D()) -> void:
	var p := pieces[i]
	if p.axis == Vector3.ZERO:
		PhysicsServer3D.body_add_shape(body, _shape_for(p.size), off)
		return
	var dims := Vector3(maxf(p.bar.x - p.bar.y, p.bar.x * 0.5), p.bar.y, p.bar.z)
	PhysicsServer3D.body_add_shape(body, _shape_for(dims), off * Transform3D(p.bar_frame(), Vector3.ZERO))


func _make_bodies() -> void:
	for i in pieces.size():
		var p := pieces[i]
		var b := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		_add_shape(b, i)
		PhysicsServer3D.body_set_space(b, space)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), p.pos))
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, 0.8)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
		if interior[i]:
			PhysicsServer3D.body_set_collision_layer(b, INTERIOR_LAYER)
			PhysicsServer3D.body_set_collision_mask(b, 1)
		bodies[i] = b
		rid_to_piece[b] = i


func transform_of(i: int) -> Transform3D:
	if live != null and live.block_of[i] >= 0:
		return live.xform(i)
	if cluster_of[i] >= 0:
		var c: Dictionary = clusters[cluster_of[i]]
		var t: Transform3D = PhysicsServer3D.body_get_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		return t * c.offsets[c.members.find(i)]
	if (moving[i] or hardened[i]) and alive[i]:
		return PhysicsServer3D.body_get_state(bodies[i], PhysicsServer3D.BODY_STATE_TRANSFORM)
	return Transform3D(Basis(), pieces[i].pos)


## Turns a still piece into a rigid body, with a starting velocity.
func free_piece(i: int, vel := Vector3.ZERO, spin := Vector3.ZERO, at: Variant = null) -> void:
	if not alive[i] or moving[i]:
		return
	var p := pieces[i]
	if p.bolted:
		return
	if live != null and live.block_of[i] >= 0:
		live.detach(i, p.mat != "glass")
	hardened[i] = 0
	calm[i] = 0.0
	landed_on[i] = 0
	creeping[i] = 0
	jit_t[i] = -1.0
	slide_t[i] = 0.0
	if p.mat == "glass":
		destroy(i, vel)
		return
	_lost(i, at if at != null else transform_of(i).origin)
	moving[i] = 1
	moving_list.append(i)
	_to_rubble(i)
	var b := bodies[i]
	_xf.erase(b)
	if sag_xform.has(i):
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, sag_xform[i])
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	# Mass ratios past about 40 to 1 between touching bodies make stacks jitter, so masses are kept within that.
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, clampf(p.mass, 0.25, 10.0))
	# Small pieces moving fast could pass through a floor between steps; continuous collision stops that.
	var small := minf(p.size.x, minf(p.size.y, p.size.z)) < 0.25
	PhysicsServer3D.body_set_enable_continuous_collision_detection(b, small)
	# A little air drag (the spec asks 0.05 to 0.1): enough to take the endless drift off a slow piece, not enough to
	# slow a fall you would notice.
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.06)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.15)
	if interior[i]:
		# Furniture and light fittings knocked loose: heavily damped, so they tumble a little and lie still.
		PhysicsServer3D.body_set_enable_continuous_collision_detection(b, false)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.5)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 2.0)
	_report(i, true)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, vel)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, spin)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_SLEEPING, false)
	if _can_yield(i):
		_yield(i, vel, spin)
	stats.freed += 1
	support_dirty = true
	dirty[owner_of[i]] = true
	piece_freed.emit(i)


## Takes a piece out altogether (blown to bits or shattered): its body goes and the effects take over.
## `debris` scales the chunks and dust it leaves (a clean cut leaves little, a shattered column a lot).
func destroy(i: int, vel := Vector3.ZERO, debris := 1.0, where: Variant = null) -> void:
	if not alive[i]:
		return
	if cluster_of[i] >= 0 and where == null:
		_shatter(cluster_of[i])
	var t: Transform3D = where if where != null else transform_of(i)
	if live != null and live.block_of[i] >= 0:
		live.detach(i, false)
	_lost(i, t.origin)
	alive[i] = 0
	PhysicsServer3D.body_set_space(bodies[i], RID())
	if twins.has(i):
		_unyield(i)
	# Wake whatever was resting on it, or it would hang in the air (Jolt doesn't wake neighbours of a removed body).
	# Nothing rests on the insides: loose interior pieces pass through each other, and the structure never stands
	# on them.
	if not interior[i]:
		for j in pieces[i].neighbours:
			if alive[j] and moving[j]:
				PhysicsServer3D.body_set_state(bodies[j], PhysicsServer3D.BODY_STATE_SLEEPING, false)
			elif alive[j] and hardened[j]:
				_wake(j)
	stats.destroyed += 1
	support_dirty = true
	dirty[owner_of[i]] = true
	if interior[i]:
		# The insides break mostly into dust: a light puff and a chunk or two, and only for so many in one step.
		var step := Engine.get_physics_frames()
		if step != _dust_step:
			_dust_step = step
			_dust_left = INTERIOR_DUST_PER_STEP
		if _dust_left <= 0:
			shrinking.append([i, 0.0, t])
			return
		_dust_left -= 1
		shrinking.append([i, 0.0, t])
		breaking_interior = true
		piece_destroyed.emit(i, t.origin, pieces[i].size, pieces[i].mat, vel, minf(debris, 0.45))
		breaking_interior = false
		interior_broken.emit(i, t, pieces[i].size, pieces[i].mat, base_color[i], vel)
		return
	smash_at = fail_point(i)
	breaking = i
	breaking_xform = t
	broke_locally = false
	piece_destroyed.emit(i, t.origin, pieces[i].size, pieces[i].mat, vel, debris)
	smash_at = null
	breaking = -1
	if broke_locally:
		# Broken only where it gave (Fragments.local_break): its whole parts are standing in its place already, so it
		# goes at once instead of shrinking under the dust.
		(slot_mm[i] as MultiMesh).set_instance_transform(slot_i[i], HIDDEN)
		stats.local += 1
	else:
		# It shrinks away over a quarter of a second under the dust instead of vanishing in one frame.
		shrinking.append([i, 0.0, t])


## The piece destroy() is breaking up right now and how it stood, while it reports it (piece_destroyed), so the chunks
## can break it only where it gave (Fragments.local_break), which sets broke_locally.
var breaking := -1
var breaking_xform := Transform3D()
var broke_locally := false


## Where a piece being broken up gave, for the steel that bends there (Fragments._smash_steel), in the piece's own
## frame at rest (offset from its centre): the point of a charge's blast nearest it while that blast is breaking it,
## or else the joint where the structural check last found it overloaded (gave_at). null when
## neither is known: the bend then falls somewhere along its middle.
var smash_at: Variant = null
var _blast_from: Variant = null

func fail_point(i: int) -> Variant:
	var p: Structure.Piece = pieces[i]
	if _blast_from != null:
		var lo := p.pos - p.size / 2
		var hi := p.pos + p.size / 2
		return (_blast_from as Vector3).clamp(lo, hi) - p.pos
	if gave_at.has(i):
		return (gave_at[i] as Vector3) - p.pos
	if hot_at.has(i):
		return hot_at[i]
	return null


## Where each damaged piece's cracks gather (an offset from its centre, in its own frame): the point nearest the charge
## that cracked it, the joint where the structural check found it overloaded, or, for an upright piece crushed by what it
## carries, a spot near its head or foot. Its cracks are drawn thickest there and fade along it (piece.gdshader), and when
## it breaks it breaks there (fail_point, Fragments.local_break), so a column cracks, then crumbles, in the same place.
var hot_at := {}

func _set_hot(i: int, local: Vector3) -> void:
	var p := pieces[i]
	if p.mat == "glass" or p.mat == "fixture" or interior[i]:
		return
	hot_at[i] = local.clamp(-p.size * 0.5, p.size * 0.5)
	var a := 0
	for k in 3:
		if p.size[k] > p.size[a]:
			a = k
	var t := clampf(0.5 + (hot_at[i] as Vector3)[a] / p.size[a], 0.0, 1.0)
	# INSTANCE_CUSTOM.w carries the building's weathering (0 to 1) plus twice the spot's place along the piece's
	# longest side in 32 steps (1 to 32); the shader takes them apart again.
	var w := wear_of(p.id) + 2.0 * (1 + roundi(t * 31.0))
	(slot_mm[i] as MultiMesh).set_instance_custom_data(slot_i[i], Color(p.pos.x, p.pos.y, p.pos.z, w))


## A charge going off at `at`. Pieces right next to it are destroyed, pieces near it are thrown, and glass further out
## shatters. Then whatever lost its support falls.
## Charges set off together are worked through a few per physics step (BLASTS_PER_STEP), so a hundred at once costs a
## few short frames instead of one long one. 24 a frame clears 152 charges in about a tenth of a second.
const BLASTS_PER_STEP := 24
var blast_queue: Array = []

func queue_blast(at: Vector3, power := 1.0, kind := "standard", payload := {}) -> void:
	blast_queue.append([at, power, kind, payload])


var _blast_frame := -1

func _run_blasts() -> void:
	# At most one batch a drawn frame (a slow frame runs several physics steps, and they shouldn't all take a batch).
	if Engine.get_process_frames() == _blast_frame:
		return
	_blast_frame = Engine.get_process_frames()
	# A batch is still up to BLASTS_PER_STEP charges together, as the structural check expects (it runs once after
	# them): spreading a building's charges over frames changed how it comes down. What changed is each blast's cost
	# (_near_bands and the quick look in blast()), which was what made the batch one long frame.
	var n := mini(blast_queue.size(), BLASTS_PER_STEP)
	for k in n:
		var b: Array = blast_queue[k]
		blast(b[0], b[1], b[2], b[3] if b.size() > 3 else {})
	blast_queue = blast_queue.slice(n)


## payload: the charge's payload settings (see Charges.PAYLOAD_DEFAULT). Its size comes in as power (main.gd passes
## Charges.power_of(payload)); its shape spreads the reach round the charge, and its mix moves the line between the
## zone it breaks and the zone it throws. An empty payload, or the default one, blasts exactly as before payloads.
func blast(at: Vector3, power := 1.0, kind := "standard", payload := {}) -> void:
	var info: Dictionary = Charges.KINDS.get(kind, Charges.KINDS.standard)
	var mode := Charges.mode_of(kind)
	var pl: Dictionary = Charges.clean_payload(payload)
	var mix: Vector3 = Charges.mix_factors(pl)
	var shaped: bool = str(pl.shape) != "round"
	var shape: Dictionary = Charges.SHAPES[str(pl.shape)]
	var throw: float = info.throw * mix.y
	var core: float = mix.x * float(shape.core)
	var lift: float = shape.lift
	if mode == "weaken":
		_start_weaken(at, power, kind, pl)
		return
	_blast_from = at
	if mode != "crack":
		for k in active.duplicate():
			var c: Dictionary = clusters[k]
			if c.body.is_valid():
				var t: Transform3D = PhysicsServer3D.body_get_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
				if t.origin.distance_to(at) < 8.0 * power:
					_shatter(k)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(at.x * 1000 + at.z * 7)
	# Nearest first, so what stands right by the charge is broken before it decides what shelters the pieces behind.
	# (Sorted as whole numbers, distance in millimetres above the piece's index: far quicker than sorting pairs.)
	var keys := PackedInt64Array()
	var limit := {}             # how far the blast does anything to each material
	# A shaped payload reaches further one way than another: look as far as its longest reach, then trim each piece by
	# its direction below.
	var most: float = Charges.shape_most(pl) * maxf(1.0, mix.x)
	var lim_no := PackedFloat32Array()   # the same by material number (_mat_no)
	for m in Structure.MATERIALS:
		var mr: float = Structure.MATERIALS[m].reach * power * Charges.reach_for(kind, m) * most
		limit[m] = 11.0 * mr / Structure.MATERIALS.glass.reach if m == "glass" else 4.0 * mr
		lim_no.append(limit[m])
	var radii := PackedFloat32Array([0.0, 0.0, 0.0])
	for m in Structure.MATERIALS:
		var b := reach_band(m)
		radii[b] = maxf(radii[b], limit[m])
	for i in _near_bands(at, radii):
		if not alive[i]:
			continue
		var still := _still(i) and cluster_of[i] < 0
		# Most of what is in reach of the blast's widest kind (glass) is solid and too far away for its own material:
		# its centre alone says so, without its size or its body's place.
		if still and _built_at[i].distance_to(at) - _half_diag[i] > lim_no[_mat_no[i]]:
			continue
		var p := pieces[i]
		var c := p.pos if still else transform_of(i).origin
		var q := (at - c).abs() - p.size / 2
		var dist := Vector3(maxf(q.x, 0), maxf(q.y, 0), maxf(q.z, 0)).length()
		if dist < limit[p.mat]:
			keys.append((int(dist * 1000.0) << 20) | i)
	keys.sort()
	# A ram throws one way: away from the charge, through the solid piece nearest it (the one it sits against).
	var ram := Vector3.ZERO
	if mode == "ram" or shaped:
		for key in keys:
			var i0: int = key & 0xFFFFF
			if pieces[i0].mat != "glass":
				ram = transform_of(i0).origin - at
				break
		ram.y = 0.0
		ram = ram.normalized() if ram.length() > 0.01 else Vector3(0, 0, -1)
	# Which way a shaped payload faces: into the solid piece it sits against (as a ram), flat.
	var facing := ram if shaped else Vector3.ZERO
	var space_state := get_world_3d().direct_space_state if is_inside_tree() else null
	var rays := 0
	for key in keys:
		var i: int = key & 0xFFFFF
		var d: float = (key >> 20) / 1000.0
		if not alive[i]:
			continue
		var c := transform_of(i).origin
		var p := pieces[i]
		var reach: float = Structure.MATERIALS[p.mat].reach * power * Charges.reach_for(kind, p.mat)
		var dir := (c - at).normalized()
		if shaped:
			reach *= Charges.shape_reach(pl, dir, facing)
		if d > 0.35 * reach and d < 4.0 * reach and p.mat != "glass" and rays < SHELTER_RAYS_EACH:
			rays += 1
			if _sheltered(space_state, at, i, c):
				reach *= SHELTER
		if mode == "crack":
			_crack_piece(i, d, reach, dir, mix.z)
			continue
		var hit := dir                # which way what it breaks flies
		var shove := (dir + Vector3(0, 0.35, 0)).normalized()
		if mode == "ram":
			# Behind the charge (the side it was placed from) a ram only cracks; past it, everything goes one way.
			if dir.dot(ram) < -0.2 and d > 0.15:
				if d < 2.4 * reach and p.mat != "glass":
					_hurt(i, 0.3 * (1.0 - d / (2.4 * reach)))
				continue
			hit = (ram + dir * 0.3).normalized()
			shove = (ram + Vector3(0, 0.15, 0)).normalized()
		elif mode == "pull":
			# Drawn in towards the charge and a little down, so a collapse folds in on itself and the pile stays tight.
			hit = -dir
			shove = (-dir + Vector3(0, -0.15, 0)).normalized()
		if lift > 0.0 and mode != "pull":
			# A heave sends what it frees up and over rather than out.
			hit = (hit + Vector3(0, lift, 0)).normalized()
			shove = (shove + Vector3(0, lift * 1.4, 0)).normalized()
		# The mix moves the line between breaking and throwing: shatter breaks further out and throws less, shove the
		# other way (and throws a little further out too, so a shove payload loosens a wider ring).
		var broken_out := 0.55 * reach * core
		var thrown_out := 2.4 * reach * (1.0 + 0.15 * maxf(mix.y - 1.0, 0.0))
		if d < broken_out:
			destroy(i, hit * 16.0 * (1.0 - d / broken_out * 0.5) * (0.5 if mode == "pull" else 1.0) * sqrt(mix.y))
		elif d < thrown_out:
			var k := 1.0 - d / thrown_out
			var push := shove * (3.0 + 11.0 * k) * throw / sqrt(maxf(p.mass, 0.3))
			if push.y > 0.0 and _held_down(i):
				# A piece with the building still standing on it (a column's upper length under its floor beam) can't be
				# thrown upward through that weight: it goes out sideways. Thrown up, the hotel's freed column lengths
				# struck its floor from below as the storeys began to turn, kicked the front up and split it off.
				push.y = 0.0
			if mode == "pull":
				# Never thrown further in than the charge itself.
				push = push.limit_length(d * 4.0 + 1.0)
			_hurt(i, minf((0.5 + 0.5 * k) * mix.z, 1.0))
			if Structure.family(p.mat) == "wood" and rng.randf() < 0.35 * k + 0.1:
				ignited.emit(i)
			free_piece(i, push, Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 4.0 * k)
		elif p.mat == "glass" and d < 7.0 * reach / Structure.MATERIALS.glass.reach * (1.0 + 0.5 * damage[i]):
			destroy(i, hit * (8.0 * (1.0 - d / (7.0 * power)) + 1.0))
		elif p.mat == "glass" and d < 11.0 * reach / Structure.MATERIALS.glass.reach:
			# Further out, glass cracks instead of bursting (and a cracked pane bursts more easily next time).
			var g := 7.0 * reach / Structure.MATERIALS.glass.reach
			_hurt(i, 0.7 * (1.0 - (d - g) / (4.0 * reach / Structure.MATERIALS.glass.reach)))
		elif d < 4.0 * reach and p.mat != "glass" and d >= thrown_out:
			# Further out the blast doesn't move a piece but cracks it, and it keeps only part of its strength.
			_hurt(i, minf(0.55 * mix.z * (1.0 - (d - thrown_out) / maxf(4.0 * reach - thrown_out, 0.1)), 1.0))
	_blast_from = null
	# The structural check runs on the next physics step, once for all the charges set off together.
	support_dirty = true
	support_wait = 0.0


## Whether something of the building still stands on piece i's top face (not glass, not the insides).
func _held_down(i: int) -> bool:
	var p := pieces[i]
	var top := p.pos.y + p.size.y / 2
	for j in p.neighbours:
		if alive[j] and _still(j) and not interior[j] and pieces[j].mat != "glass" and absf(pieces[j].pos.y - pieces[j].size.y / 2 - top) < 0.06:
			return true
	return false


## A crack field's touch on one piece: it cracks (most near the charge, fading to nothing at the edge of its reach)
## but is never knocked loose, so whatever then falls, falls because cracked pieces kept too little strength. Glass
## still shatters near it. CRACK_MOST is the most it takes in one go: two pieces both cracked that hard tear apart
## where they meet (TEAR_AT), so a crack field right on a joint can still part it.
const CRACK_MOST := 0.7

func _crack_piece(i: int, d: float, reach: float, dir: Vector3, harder := 1.0) -> void:
	var p := pieces[i]
	if p.mat == "glass":
		var g := 7.0 * reach / Structure.MATERIALS.glass.reach
		if d < g * 0.6:
			destroy(i, dir * 4.0)
		elif d < g * 1.5:
			_hurt(i, 0.8 * (1.0 - d / (g * 1.5)))
		return
	if d < 4.0 * reach:
		_hurt(i, minf(CRACK_MOST * harder, 0.95) * (1.0 - d / (4.0 * reach)))


## Weakeners at work: each eats away at the pieces right by it for Charges.WEAKEN_TIME seconds, a little at a time
## (four times a second, so the structural check isn't asked for every physics step), and a piece worn right through
## breaks where it stands. What it held up then falls the usual way.
const WEAKEN_TICK := 0.25
const WEAKEN_REACH := 0.9          # metres from the charge, times the material's reach and the kind's power
var weakening: Array = []          # {at, left, tick, pieces: PackedInt32Array, rate: PackedFloat32Array}

## A weakener's payload size (power) widens what it eats into; its shape and mix don't apply (it has no blast to shape).
func _start_weaken(at: Vector3, power: float, kind: String, _pl := Charges.PAYLOAD_DEFAULT) -> void:
	var ids := PackedInt32Array()
	var rate := PackedFloat32Array()
	for i in _near(at, 3.0 * maxf(power, 1.0)):
		if not alive[i] or pieces[i].mat == "glass":
			continue
		var p := pieces[i]
		var c := p.pos if _still(i) and cluster_of[i] < 0 else transform_of(i).origin
		var q := (at - c).abs() - p.size / 2
		var d := Vector3(maxf(q.x, 0), maxf(q.y, 0), maxf(q.z, 0)).length()
		var r: float = WEAKEN_REACH * Structure.MATERIALS[p.mat].reach * power * Charges.reach_for(kind, p.mat)
		if d < r:
			ids.append(i)
			# The piece it touches is worn through in four to six seconds (sooner the closer it sits); pieces further
			# off are only worn part way, and the ones at the edge only crack.
			rate.append(1.4 / Charges.WEAKEN_TIME * (1.0 - 0.6 * d / r))
	if not ids.is_empty():
		weakening.append({"at": at, "left": Charges.WEAKEN_TIME, "tick": 0.0, "pieces": ids, "rate": rate})


func _step_weaken(dt: float) -> void:
	for n in range(weakening.size() - 1, -1, -1):
		var w: Dictionary = weakening[n]
		w.left -= dt
		w.tick += dt
		if w.tick < WEAKEN_TICK and w.left > 0.0:
			continue
		var step: float = w.tick
		w.tick = 0.0
		var ids: PackedInt32Array = w.pieces
		var rate: PackedFloat32Array = w.rate
		var shown := false
		for k in ids.size():
			var i := ids[k]
			if not alive[i]:
				continue
			_hurt(i, rate[k] * step)
			if not shown:
				shown = true
				weakening_tick.emit(w.at, pieces[i].mat)
			if damage[i] >= 0.999 and _still(i):
				destroy(i, Vector3(0, -1.0, 0), 0.6)
		if w.left <= 0.0:
			weakening.remove_at(n)


## How far a kind of charge can reach anything at all: glass shattering, or damage to the material it works best on.
func _blast_radius(kind: String) -> float:
	var r := 11.0 * Charges.reach_for(kind, "glass")
	for m in Structure.MATERIALS:
		if m != "glass":
			r = maxf(r, 4.0 * Structure.MATERIALS[m].reach * Charges.reach_for(kind, m))
	return r


## A piece behind a solid piece (as seen from the charge) is sheltered by it: the blast reaches it only this far.
const SHELTER := 0.45
## Shelter is found with one ray from the charge to the piece. A hundred charges at once could ask for thousands, so
## there is a budget per physics step; past it, pieces count as open.
const SHELTER_RAYS := 900
const SHELTER_RAYS_EACH := 48      # the nearest pieces to a charge are the ones that matter
var _rays_step := -1
var _rays_left := 0
var _ray := PhysicsRayQueryParameters3D.new()
var _ray_hit := PhysicsIntersectRayResult3D.new()

func _sheltered(state: PhysicsDirectSpaceState3D, from: Vector3, i: int, to: Vector3) -> bool:
	if state == null:
		return false
	var step := Engine.get_physics_frames()
	if step != _rays_step:
		_rays_step = step
		_rays_left = SHELTER_RAYS
	if _rays_left <= 0:
		return false
	_rays_left -= 1
	# One query and one result, filled in again for every ray (Godot 4.8): no dictionary made per ray.
	_ray.from = from
	_ray.to = to
	if not state.intersect_ray_into(_ray, _ray_hit) or _ray_hit.collider_rid == bodies[i]:
		return false
	var j: int = rid_to_piece.get(_ray_hit.collider_rid, -1)
	if j < 0 and live != null:
		j = live.piece_at(_ray_hit.collider_rid, _ray_hit.position)
		if j == i:
			return false
	# Glass doesn't shelter what is behind it, and a piece moving through the blast hardly does.
	return j >= 0 and alive[j] and pieces[j].mat != "glass" and not moving[j]


## Where every piece is, in 4 m cells, so a blast only looks at the pieces round it instead of all of them. Still
## pieces never move, so their cells are worked out once; only the pieces that have come loose are sorted again, at
## most once a physics step, the first time a blast asks (a hundred charges set off together share one).
const GRID := 4.0
var _band_grid: Array = [{}, {}, {}]   # every piece where it was built, by band of blast reach (reach_band)
var _band_largest := PackedFloat32Array([0.0, 0.0, 0.0])
var _band_of := PackedByteArray()
## Per piece, for the knocks loop (which looks at every fast piece every other step): its mass, the speed past which a
## knock frees it (its material's safe_impact x IMPACT_K), and what it does when it hits (HIT_*), read from packed
## arrays instead of the piece and its material's dictionary each time.
var _mass := PackedFloat32Array()
var _safe_hit := PackedFloat32Array()
var _hit_kind := PackedByteArray()
const HIT_STEEL := 1
const HIT_BRITTLE := 2
const HIT_TILE := 4
var _fixed_count := -1
var _loose_grid := {}           # pieces that have come loose, where they are now
var _grid_step := -1
var _largest := 0.0
## Per piece, for the blasts' quick first look: where it was built, half its diagonal (no point of it is further than
## this from its centre) and the number of its material in Structure.MATERIALS, so a charge can pass over the hundreds
## of pieces in its reach that are too far away for their material without reading the piece itself.
var _built_at := PackedVector3Array()
var _half_diag := PackedFloat32Array()
var _mat_no := PackedInt32Array()

static func _cell(v: Vector3) -> int:
	var c := Vector3i((v / GRID).floor()) + Vector3i(512, 512, 512)
	return (c.x << 20) | (c.y << 10) | c.z

func _near(at: Vector3, radius: float) -> PackedInt32Array:
	return _near_bands(at, PackedFloat32Array([radius, radius, radius]))


## The pieces round `at`, each band of material (REACH_BAND) looked for only as far as `radii` says for that band:
## a blast's reach on glass is twice what it is on a column, so the glass is gathered from a wide box and the
## structure from a box an eighth of the size, instead of all of it from the widest.
func _near_bands(at: Vector3, radii: PackedFloat32Array) -> PackedInt32Array:
	if _fixed_count != pieces.size():
		_index()
	var step := Engine.get_physics_frames()
	if step != _grid_step:
		_grid_step = step
		_loose_grid.clear()
		for i in pieces.size():
			if alive[i] and (moving[i] or hardened[i] or cluster_of[i] >= 0):
				var k := _cell(transform_of(i).origin)
				if not _loose_grid.has(k):
					_loose_grid[k] = PackedInt32Array()
				_loose_grid[k].append(i)
	var out := PackedInt32Array()
	var widest := 0.0
	for b in 3:
		var grid: Dictionary = _band_grid[b]
		if grid.is_empty():
			continue
		widest = maxf(widest, radii[b])
		_gather(grid, at, radii[b] + _band_largest[b], true, out)
	_gather(_loose_grid, at, widest + _largest, false, out)
	return out


func _gather(grid: Dictionary, at: Vector3, r: float, still_only: bool, out: PackedInt32Array) -> void:
	var lo := Vector3i(((at - Vector3.ONE * r) / GRID).floor()) + Vector3i(512, 512, 512)
	var hi := Vector3i(((at + Vector3.ONE * r) / GRID).floor()) + Vector3i(512, 512, 512)
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var k := (x << 20) | (y << 10) | z
				if not grid.has(k):
					continue
				if not still_only:
					out.append_array(grid[k])
					continue
				for i in grid[k]:
					if _still(i) and cluster_of[i] < 0:
						out.append(i)


## The bands a material's blast reach puts it in: 0 the structure (a standard charge reaches it 5 m or less), 1 the
## light insides (plaster, ceiling tiles, fabric: up to 7 m), 2 glass (11 m).
static func reach_band(mat: String) -> int:
	if mat == "glass":
		return 2
	return 1 if 4.0 * float(Structure.MATERIALS[mat].reach) > 5.2 else 0


func _index() -> void:
	_fixed_count = pieces.size()
	_band_grid = [{}, {}, {}]
	_band_largest = PackedFloat32Array([0.0, 0.0, 0.0])
	_largest = 0.0
	_built_at.resize(pieces.size())
	_half_diag.resize(pieces.size())
	_mat_no.resize(pieces.size())
	_band_of.resize(pieces.size())
	_mass.resize(pieces.size())
	_safe_hit.resize(pieces.size())
	_hit_kind.resize(pieces.size())
	var mat_no := {}
	var band := {}
	for m in Structure.MATERIALS:
		mat_no[m] = mat_no.size()
		band[m] = reach_band(m)
	for i in pieces.size():
		var p := pieces[i]
		var b: int = band.get(p.mat, 0)
		var grid: Dictionary = _band_grid[b]
		var k := _cell(p.pos)
		if not grid.has(k):
			grid[k] = PackedInt32Array()
		grid[k].append(i)
		var hd := p.size.length() / 2
		_largest = maxf(_largest, hd)
		_band_largest[b] = maxf(_band_largest[b], hd)
		_built_at[i] = p.pos
		_half_diag[i] = hd
		_mat_no[i] = mat_no.get(p.mat, 0)
		_band_of[i] = b
		_mass[i] = p.mass
		_safe_hit[i] = Structure.MATERIALS[p.mat].safe_impact * IMPACT_K
		var fam := Structure.family(p.mat)
		_hit_kind[i] = (HIT_STEEL if fam == "steel" else 0) | (HIT_BRITTLE if fam in ["brick", "concrete", "stone", "plaster"] else 0) \
			| (HIT_TILE if p.mat == "ceiling_tile" else 0)


## Works out what still stands. Weight flows down from every still piece to the ground: straight down through what
## it stands on, or sideways through what it is joined to, the way a real building carries its loads (slabs on
## columns, walls on slabs, bricks over a window on a steel lintel). A piece falls when there is no way down to the
## ground without reaching out sideways further than its material spans, or when the weight hanging off a sideways
## joint bends it past what that material can hold (concrete has its reinforcing bars, so it holds a lot; brick and
## stone hold little). Failures are taken out and the check runs again, so a collapse spreads the way it would.
## The same check on a worker thread, so a big collapse never stalls a frame: which pieces still stand is copied,
## the solver runs on another core, and the pieces it finds unsupported are let go when it finishes.
## Off for screenshots made with a fixed frame rate, where Godot's main loop starves the worker threads.
var threaded := true
var _task := -1
var _task_result := PackedInt32Array()

func check_support_async() -> void:
	if _task >= 0:
		return
	support_dirty = false
	var which := dirty.keys()
	dirty.clear()
	if which.is_empty():
		return
	var mask := _still_mask()
	var sv := solver
	_task_which = which
	_task = WorkerThreadPool.add_task(sv.run.bind(which, mask, damage.duplicate(), impact_load.duplicate(), torn.duplicate()), true, "structural check")


func _poll_support() -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_adopt_broken()
	_last_check_ms = solver.last_ms
	_topple_all(solver.topples)
	var still := PackedInt32Array()
	for i in solver.result:
		if _still(i):
			still.append(i)
	if live != null and live.debug and not still.is_empty():
		print("live: structural check lets %d pieces go (%.2f s)" % [still.size(), _clock])
	_fall(still)
	_take_strain(_task_which)
	_check_drop(_task_which)


func check_support() -> void:
	support_dirty = false
	var which := dirty.keys()
	dirty.clear()
	if which.is_empty():
		return
	solver.damage = damage.duplicate()
	solver.impact = impact_load.duplicate()
	solver.torn = torn.duplicate()
	var failed := solver.failures(which, _still_mask())
	if live != null and live.debug and not failed.is_empty():
		print("live: structural check lets %d pieces go (%.2f s)" % [failed.size(), _clock])
	_adopt_broken()
	_topple_all(solver.topples)
	_fall(failed)
	_last_check_ms = solver.last_ms
	_take_strain(which)
	_check_drop(which)


## For tests and tools: lets every overloaded piece give now instead of after its delay, until nothing more fails.
func flush_pending() -> void:
	for round in 20:
		if pending.is_empty() and dirty.is_empty():
			return
		var now := PackedInt32Array()
		for i in pending:
			if _still(i):
				now.append(i)
		pending.clear()
		_fall(now)
		check_support()


## Overloaded pieces: a moment before they give, and floors that sag under the strain.
## A piece just over its limit holds for up to OVER_DELAY_MAX seconds; one far over goes almost at once. So a collapse
## spreads storey by storey as the load moves onto what is left, instead of everything letting go in one step.
const OVER_DELAY := 0.18
## Live buildings: a piece up to this far past its limit cracks (damage, LIVE_CRACK per unit over its limit each check)
## instead of giving.
const LIVE_CRACK_UNTIL := 1.6
const LIVE_CRACK := 0.12
const OVER_DELAY_MAX := 1.5
## How long a piece just past its limit hangs on, by how it gives (ductility): steel bends and yields, reinforced
## concrete cracks and hangs on its bars, timber creaks; plain concrete, masonry and glass snap. Scales its delay
## before it gives while the building is still standing, up to the same longest delay for all (once it is coming down,
## everything gives at once).
const DUCTILITY := {"steel": 1.3, "rebar": 1.25, "wood": 1.15, "brittle": 0.85}
var ductility := PackedFloat32Array()
## Floors draw a sag as they near their limit: none below SAG_FROM of their strength, SAG_MAX metres at the limit, and
## whatever stands on a sagging floor goes down with it. Drawing only: the bodies stay put, so it costs no physics.
const SAG_FROM := 0.55
const SAG_MAX := 0.16
var pending := {}                  # piece -> seconds left before it gives
## Weight resting on what still stands. Loose pieces and falling sections that have come to rest on a still piece put
## their weight on it, as the floors above did before they came loose: without this, a building whose front columns
## are gone could leave its upper storeys sitting on the back half, which held nothing but itself.
var rest_from := {}                # loose piece (or -1 - section) -> {still piece: tonnes}
var rest_on := {}                  # still piece -> tonnes resting on it
var rest_seen := {}                # still piece -> the resting weight the last structural check was told about
const REST_SPEED := 1.5            # m/s: slower than this, a loose piece is resting, not landing
## Once a building is coming down, what is left of it gives almost at once when overloaded, rather than each storey
## waiting out its own delay: real buildings drop in a second or two once they start.
const COLLAPSE_DELAY_MAX := 0.25
const COLLAPSE_WINDOW := 2.5       # s after the last piece of a structure fell that it counts as coming down
var _clock := 0.0
var last_fall := {}                # structure -> _clock when a piece of it last fell
## A building that has lost most of what stands on its ground drops its upper storeys as one mass, as real buildings
## do once their base goes: the storeys above can't stand on the few supports left, and they come down together within
## a second, breaking up where they land, not storey by storey over many seconds. Lose fewer supports (charges on one
## side, a few columns) and it doesn't apply: the structural check and the physics decide, and the building leans,
## sags or drops a part.
const DROP_WHEN_LEFT := 0.5        # fraction of a building's ground supports still standing at which the top drops
const DROP_ABOVE := 2.0            # m: what lies above this height drops; what is below is left to the check
var ground_supports := {}          # structure -> PackedInt32Array of its bearing pieces standing on the ground
var dropped := {}                  # structure -> true once its top has dropped
var impact_load := {}              # piece -> extra tonnes landing on it now (fades over about half a second)
## The share of a landing's blow (OuterLoads.blow: its weight times the dynamic amplification for its speed and the
## give of what it lands on) that the struck floor feels as extra load. Below one because a falling section is never
## one rigid block meeting the floor at every contact at once: its corners and the rubble under it meet it first.
const IMPACT_SHARE := 0.55
var sag_target := {}               # piece -> how far down it should be drawn (m)
var sag := {}                      # piece -> how far down it is drawn now
var sag_xform := {}                # piece -> where it is drawn now, so it lets go from there
var below: Array = []              # piece -> PackedInt32Array of the pieces it stands squarely on
var by_height: Array = []          # structure -> its pieces sorted by the height of their underside
var _task_which: Array = []
signal straining(pos: Vector3, mat: String)


func _prepare_drop() -> void:
	ground_supports.clear()
	dropped.clear()
	for i in pieces.size():
		var p := pieces[i]
		if p.bearing and not p.bolted and absf(p.pos.y - p.size.y / 2) < 0.05:   # at street level (not in a basement)
			var k := owner_of[i]
			if not ground_supports.has(k):
				ground_supports[k] = PackedInt32Array()
			ground_supports[k].append(i)


## Drops the top of each building in which that has lost most of its ground supports (see DROP_WHEN_LEFT).
func _check_drop(which: Array) -> void:
	if live != null:
		return       # a live building's top drops by the physics, when what holds it goes
	for k in which:
		if dropped.has(k) or not ground_supports.has(k):
			continue
		var list: PackedInt32Array = ground_supports[k]
		if list.size() < 4:
			continue
		var left := 0
		for i in list:
			if _still(i):
				left += 1
		if float(left) / list.size() >= DROP_WHEN_LEFT:
			continue
		dropped[k] = true
		var top := PackedInt32Array()
		for i in range(ranges[k][0], ranges[k][0] + ranges[k][1]):
			if _still(i) and not pieces[i].bolted and pieces[i].pos.y > DROP_ABOVE:
				top.append(i)
		if top.size() < CLUSTER_MIN:
			continue
		last_fall[k] = _clock
		# One body: stacked separate sections touch along whole floors and push each other apart. It falls free (no
		# hinge to what is left standing) and breaks into its pieces where it lands.
		var solid := PackedInt32Array()
		for i in top:
			if pieces[i].mat == "glass":
				destroy(i, Vector3(0, -1, 0))
			else:
				solid.append(i)
		# What stands up there may be only panes by now (the frame came down in sections already): nothing to drop as
		# one body, and a body of no pieces would fall for ever.
		if solid.size() < CLUSTER_MIN:
			for i in solid:
				free_piece(i, Vector3(0, -0.3, 0))
			continue
		_make_cluster(solid, false)


func _prepare_sag() -> void:
	below.resize(pieces.size())
	for i in pieces.size():
		var p := pieces[i]
		var list := PackedInt32Array()
		for j in p.neighbours:
			var q := pieces[j]
			if absf((q.pos.y + q.size.y / 2) - (p.pos.y - p.size.y / 2)) < 0.04 \
					and absf(p.pos.x - q.pos.x) <= q.size.x / 2 + 0.25 and absf(p.pos.z - q.pos.z) <= q.size.z / 2 + 0.25:
				list.append(j)
		below[i] = list
	for r in ranges:
		var idx: Array = range(r[0], r[0] + r[1])
		idx.sort_custom(func(a, b): return pieces[a].pos.y - pieces[a].size.y / 2 < pieces[b].pos.y - pieces[b].size.y / 2)
		by_height.append(PackedInt32Array(idx))


static func _flat(p: Structure.Piece) -> bool:
	return p.size.y <= 0.6 and minf(p.size.x, p.size.z) >= 0.8 and p.mat != "glass"


## Reads the strain the structural check found for the buildings it looked at: overloaded pieces get their delay (or
## are let off it, when the load on them has gone), and the floors' sag is worked out again.
func _take_strain(which: Array) -> void:
	var looked := {}
	for k in which:
		looked[k] = true
	for i in pending.keys():
		if looked.has(owner_of[i]) and not solver.over.has(i):
			pending.erase(i)
	for i in solver.over:
		if not _still(i):
			continue
		# In a live building a piece a little past its limit cracks first instead of letting go: it loses stiffness
		# and strength (damage), the load moves onto what is round it, and it goes only if that isn't enough. The
		# structure itself holds it in place meanwhile (LiveFrame), as a real frame holds a cracked wall.
		if live != null and live.block_of[i] >= 0 and solver.over[i] < LIVE_CRACK_UNTIL:
			_hurt(i, LIVE_CRACK * (solver.over[i] - 1.0) + 0.01)
			pending.erase(i)
			continue
		var duct: float = ductility[i] if ductility.size() > i else 1.0
		var cap := OVER_DELAY_MAX
		if _clock - last_fall.get(owner_of[i], -99.0) < COLLAPSE_WINDOW:
			cap = COLLAPSE_DELAY_MAX
			duct = 1.0
		var t := clampf(OVER_DELAY * duct / maxf(solver.over[i] - 1.0, 0.01), 0.05, cap)
		if not pending.has(i):
			straining.emit(pieces[i].pos - Vector3(0, pieces[i].size.y / 2, 0), pieces[i].mat)
		pending[i] = minf(pending.get(i, INF), t)
	for k in which:
		for i in by_height[k]:
			if solver.util[i] > 0.5 or drawn_damage[i] > 0.0:
				_show_damage(i)
			if not _still(i):
				sag_target.erase(i)
				continue
			var own := 0.0
			if solver is FrameSolver:
				# The frame check knows how far each piece really bows: draw that, made larger so it shows.
				own = minf((solver as FrameSolver).sag[i] * FRAME_SAG_DRAW, FRAME_SAG_MAX)
			elif _flat(pieces[i]):
				own = SAG_MAX * smoothstep(SAG_FROM, 1.0, solver.util[i])
			var from_below := 0.0
			var nb := 0
			for j in below[i]:
				if _still(j):
					from_below += sag_target.get(j, 0.0)
					nb += 1
			var d := own + (from_below / nb if nb > 0 else 0.0) + float(ground_settle.get(i, 0.0))
			if d > 0.002:
				sag_target[i] = d
				if not sag.has(i):
					sag[i] = 0.0
			else:
				sag_target.erase(i)


## A slow loose piece (or section, key -1 - its index) touching still pieces below it: its weight goes on them.
func _note_resting(key: int, st: PhysicsDirectBodyState3D, tonnes: float) -> void:
	var under := {}
	for n in st.get_contact_count():
		var other: RID = st.get_contact_collider(n)
		if rid_to_piece.has(other):
			var j: int = rid_to_piece[other]
			if _still(j) and st.get_contact_local_position(n).y < st.transform.origin.y - 0.05:
				under[j] = true
	var share := {}
	for j in under:
		share[j] = tonnes / under.size()
	_rest(key, share)


## Records what loose piece (or section) key rests on: {still piece: tonnes}. A still piece whose resting weight has
## grown by a quarter since the structural check last saw it is checked again.
func _rest(key: int, loads: Dictionary) -> void:
	var old: Dictionary = rest_from.get(key, {})
	if old == loads:
		return
	for j in old:
		rest_on[j] = rest_on.get(j, 0.0) - old[j]
	for j in loads:
		rest_on[j] = rest_on.get(j, 0.0) + loads[j]
		if rest_on[j] > rest_seen.get(j, 0.0) * 1.25 + 0.3:
			rest_seen[j] = rest_on[j]
			dirty[owner_of[j]] = true
			support_dirty = true
	if loads.is_empty():
		rest_from.erase(key)
	else:
		rest_from[key] = loads


func _tick_pending(dt: float) -> void:
	_clock += dt
	if not impact_load.is_empty():
		var fade := exp(-dt / 0.4)
		for j in impact_load.keys():
			impact_load[j] *= fade
			if impact_load[j] < 0.05:
				impact_load.erase(j)
	if not rest_from.is_empty():
		for key in rest_from.keys():
			if key >= 0 and not alive[key]:
				_rest(key, {})
		for j in rest_on.keys():
			if not _still(j) or rest_on[j] < 0.05:
				rest_on.erase(j)
				rest_seen.erase(j)
				continue
			impact_load[j] = maxf(impact_load.get(j, 0.0), rest_on[j])
	if pending.is_empty():
		return
	var due := PackedInt32Array()
	for i in pending.keys():
		if not _still(i):
			pending.erase(i)
			continue
		pending[i] -= dt
		if pending[i] <= 0.0:
			due.append(i)
			pending.erase(i)
	if not due.is_empty():
		_fall(due)
		support_dirty = true


## Eases every sagging piece towards its sag and draws it there, tilted with the floor around it.
func _draw_sag(dt: float) -> void:
	if sag.is_empty():
		return
	for i in sag.keys():
		if not _still(i) or (live != null and live.moved(i)):
			sag.erase(i)
			sag_xform.erase(i)
			continue
		var want: float = sag_target.get(i, 0.0)
		var now: float = sag[i]
		now = move_toward(now, want, dt * 0.12)
		if now <= 0.0005 and want == 0.0:
			sag.erase(i)
			sag_xform.erase(i)
			var mm0: MultiMesh = slot_mm[i]
			mm0.set_instance_transform(slot_i[i], Transform3D(pieces[i].look(), pieces[i].pos))
			continue
		sag[i] = now
		var p := pieces[i]
		var basis := Basis()
		if _flat(p):
			# Tilt with the floor: the slope of the sag between this piece and its neighbours at the same level.
			var g := Vector2.ZERO
			var w := 0.0
			for j in p.neighbours:
				var q := pieces[j]
				if absf(q.pos.y - p.pos.y) > 0.05:
					continue
				var d := Vector2(q.pos.x - p.pos.x, q.pos.z - p.pos.z)
				g += d * (sag.get(j, 0.0) - now)
				w += d.length_squared()
			if w > 0.0:
				g /= w
				var nrm := Vector3(g.x, 1.0, g.y).normalized()
				basis = Basis(Quaternion(Vector3.UP, nrm))
		var t := Transform3D(basis, p.pos - Vector3(0, now, 0))
		sag_xform[i] = t
		var mm: MultiMesh = slot_mm[i]
		mm.set_instance_transform(slot_i[i], Transform3D(basis * p.look(), t.origin))


## Lets go of the pieces the structural check found unsupported: connected runs of them fall as clusters, odd
## pieces on their own.
## A column or pier crushed by the weight on it (rather than bent off or sheared) breaks where it gave instead of
## coming down whole: its foot stays standing, the concrete or brick round the break crumbles, and what it held falls
## onto the stump at the next check (Fragments.local_break). At most CRUSH_PER_FALL in one go; past that, as before.
## Off unless something breaks pieces locally (main.gd turns it on with the fragments): with nothing to leave the stump,
## a crushed column would only vanish.
var crush_locally := false
const CRUSH_PER_FALL := 6

func _crushes(i: int) -> bool:
	var p := pieces[i]
	if interior[i] or p.trim or p.bolted or not _still(i) or cluster_of[i] >= 0:
		return false
	if solver.crush_r.size() <= i or solver.crush_r[i] <= 1.0 or solver.crush_r[i] < solver.bend_r[i]:
		return false
	if p.size.y < maxf(p.size.x, p.size.z) * 1.2:
		return false
	if not (p.role in ["column", "bearing_wall", "shear_wall", "stud"] or p.bearing):
		return false
	return Fracture.suits(p.size, Structure.family(p.mat))


func _fall(failed: PackedInt32Array) -> void:
	# What is fixed in the ground never comes loose: a foundation member the check finds unsupported or crushed (a pile,
	# a raft cell on piles) gives way where it is instead (sink).
	var loose := PackedInt32Array()
	for i in failed:
		if pieces[i].bolted:
			if _still(i):
				sink(i)
		else:
			loose.append(i)
	failed = loose
	if crush_locally:
		var rest := PackedInt32Array()
		var crushed := 0
		for i in failed:
			if crushed < CRUSH_PER_FALL and alive[i] and _crushes(i):
				crushed += 1
				stats.crushed += 1
				destroy(i, Vector3(0, -0.6, 0), 0.8)
			else:
				rest.append(i)
		failed = rest
	var is_failed := {}
	for i in failed:
		is_failed[i] = true
		last_fall[owner_of[i]] = _clock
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
		var bare := {}     # cells with nothing of the structure in them, only insides
		for a in solid:
			var c := Vector3i((pieces[a].pos / Vector3(CELL, 3.6, CELL)).floor())
			if not cells.has(c):
				cells[c] = PackedInt32Array()
				bare[c] = true
			cells[c].append(a)
			if not interior[a]:
				bare.erase(c)
		# A few pieces alone in a cell (a roof tank's frame, a parapet's end, a beam's tail) go with the section of a
		# cell beside, under or over them that they are joined to, rather than coming loose by themselves ahead of
		# the storeys they stand on.
		var cell_of := {}
		for cell in cells:
			for a in cells[cell]:
				cell_of[a] = cell
		for cell in cells.keys():
			var part: PackedInt32Array = cells[cell]
			if bare.has(cell) or part.size() >= CLUSTER_MIN:
				continue
			var into: Variant = null
			for a in part:
				for j in pieces[a].neighbours:
					if cell_of.has(j) and cell_of[j] != cell and cells.has(cell_of[j]) and cells[cell_of[j]].size() >= CLUSTER_MIN \
							and not bare.has(cell_of[j]):
						into = cell_of[j]
						break
				if into != null:
					break
			if into == null:
				continue
			var dest: PackedInt32Array = cells[into]
			dest.append_array(part)
			cells[into] = dest
			for a in part:
				cell_of[a] = into
			cells.erase(cell)
		var made := {}
		for cell in cells:
			var part: PackedInt32Array = cells[cell]
			if bare.has(cell):
				# Insides with nothing of the structure falling with them (a ceiling whose slab went, furniture
				# on a floor that broke up): they break where they are, mostly into dust.
				for a in part:
					destroy(a, Vector3(0, -1, 0), 0.4)
			elif part.size() >= CLUSTER_MIN:
				made[cell] = _make_cluster(part)
			else:
				for a in part:
					if interior[a]:
						destroy(a, Vector3(0, -1, 0), 0.4)
					else:
						free_piece(a, Vector3(0, -0.3, 0))
		_link_sections(made)


var _last_check_ms := 0.0

func _still_mask() -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(pieces.size())
	for i in pieces.size():
		m[i] = 1 if _still(i) and (live == null or not live.moved(i)) else 0
	return m


func _still(i: int) -> bool:
	return alive[i] and not moving[i] and not hardened[i] and not sunk[i]


## A foundation member gives way in the ground: crushed, plunged in or pulled out (a pile), or carried down with its
## piles (a raft cell, a pile cap). It stays fixed where it is, drawn `drop` metres lower (Soil draws it tilted as
## well), and the structural check no longer counts it: what stood on it finds another way down or comes down.
func sink(i: int, drop := 0.12) -> void:
	if not alive[i] or sunk[i]:
		return
	sunk[i] = 1
	sag.erase(i)
	sag_xform.erase(i)
	var p := pieces[i]
	var at := p.pos - Vector3(0, drop, 0)
	var mm: MultiMesh = slot_mm[i]
	if mm != null:
		mm.set_instance_transform(slot_i[i], Transform3D(Basis.from_scale(p.size), at))
	if bodies[i].is_valid():
		PhysicsServer3D.body_set_state(bodies[i], PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), at))
	stats.sunk += 1
	dirty[owner_of[i]] = true
	support_dirty = true
	piece_sunk.emit(i)


func _physics_process(_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_phys(_dt)
	Perf.add("pieces.phys", Time.get_ticks_usec() - t0)


func _frame_phys(_dt: float) -> void:
	var tb := Time.get_ticks_usec()
	if not blast_queue.is_empty():
		_run_blasts()
	Perf.add("pieces.blasts", Time.get_ticks_usec() - tb)
	tb = Time.get_ticks_usec()
	if not weakening.is_empty():
		_step_weaken(_dt)
	if not _lost_boxes.is_empty():
		_wake_lost()
	if not _audit.is_empty():
		_run_audit()
	# Hard knocks from moving rubble free (or, for glass, shatter) the still pieces they hit.
	var knocked := 0
	var smashed := 0
	var sparked := 0
	var thuds := 0
	# Half the moving pieces are looked at on even steps, the other half on odd ones: 30 looks a second still catches
	# every hard hit, at half the cost.
	var parity := Engine.get_physics_frames() & 1
	# Only pieces moving fast enough to matter are looked at (the quarter-second settle pass adds a piece to that list
	# when it speeds up, and takes it off when it slows).
	var fast_now := PackedInt32Array()
	for i in fast_list:
		if reporting[i] and alive[i] and moving[i]:
			fast_now.append(i)
	fast_list = fast_now
	if _fixed_count != pieces.size():
		_index()
	for n in fast_list.size():
		if (n & 1) != parity:
			continue
		var i := fast_list[n]
		if not alive[i]:
			continue
		var b := bodies[i]
		var st := PhysicsServer3D.body_get_direct_state(b)
		if st == null or st.sleeping:
			continue
		var v := st.linear_velocity
		var speed := v.length()
		# Read once: each read is a call into the physics engine, and this loop runs over every fast piece.
		var contacts := st.get_contact_count()
		var origin := st.transform.origin
		var mass := _mass[i]
		if speed < REST_SPEED:
			_note_resting(i, st, mass)
		elif rest_from.has(i):
			_rest(i, {})
		# Landed rubble loses its sideways speed (see RUBBLE_DRAG). Landing means touching something below it, not a
		# glancing knock from another piece in the air.
		if not landed_on[i]:
			for e in contacts:
				if st.get_contact_local_position(e).y < origin.y - 0.05:
					landed_on[i] = 1
					break
		if landed_on[i]:
			var side := _rubble_side(Vector2(v.x, v.z), _dt * 2.0)    # looked at every other step
			st.linear_velocity = Vector3(side.x, v.y, side.y)
		if speed < 1.0:
			continue
		if not reporting[i]:
			_report(i, true)
			continue
		var hits := _hit_kind[i]
		# Steel striking something hard throws sparks.
		if hits & HIT_STEEL and speed > 5.0 and contacts > 0 and sparked < 6:
			steel_hit.emit(st.get_contact_local_position(0), v)
			sparked += 1
		# Heavy pieces striking the ground: what adds up to a collapse's dust surge.
		if speed > 4.0 and thuds < 12 and origin.y < 3.0 and contacts > 0:
			thudded.emit(origin, mass * speed)
			thuds += 1
		# Brittle pieces that land very hard break into chunks.
		# Ceiling tiles crumble at a far gentler knock, and leave only dust (fragments.gd makes no chunks of them).
		if (((hits & HIT_BRITTLE) and speed > SMASH_SPEED) or ((hits & HIT_TILE) and speed > TILE_SMASH_SPEED)) and contacts > 0 and smashed < MAX_SMASH_PER_STEP:
			destroy(i, v * 0.4)
			smashed += 1
			continue
		for c in contacts:
			var other: RID = st.get_contact_collider(c)
			var j: int = rid_to_piece.get(other, -1)
			if j < 0 and live != null:
				j = live.piece_at(other, st.get_contact_collider_position(c))
			if j < 0 or not alive[j] or moving[j]:
				continue
			# A light piece can't knock a heavy one loose however fast it goes.
			var heft := clampf(mass / maxf(_mass[j], 0.05), 0.0, 2.0)
			if speed * sqrt(heft) > _safe_hit[j]:
				free_piece(j, v * 0.3)
				knocked += 1
		if knocked >= MAX_KNOCKS_PER_STEP:
			break
		# Pieces that fall out of the world are tidied away.
		if origin.y < -20:
			destroy(i)
	Perf.add("pieces.knocks", Time.get_ticks_usec() - tb)
	tb = Time.get_ticks_usec()
	if live != null:
		live.step(_dt)
	Perf.add("pieces.live", Time.get_ticks_usec() - tb)
	tb = Time.get_ticks_usec()
	_step_clusters(_dt)
	Perf.add("pieces.clusters", Time.get_ticks_usec() - tb)
	tb = Time.get_ticks_usec()
	_step_links()
	Perf.add("pieces.links", Time.get_ticks_usec() - tb)
	tb = Time.get_ticks_usec()
	support_wait -= _dt
	_tick_pending(_dt)
	_poll_support()
	if support_dirty and support_wait <= 0.0 and _task < 0:
		if threaded:
			check_support_async()
		else:
			check_support()
		stats.support_ms = _last_check_ms
		support_wait = SUPPORT_EVERY
	Perf.add("pieces.support", Time.get_ticks_usec() - tb)
	tb = Time.get_ticks_usec()
	settle_timer += _dt
	if settle_timer >= 0.25:
		_settle(settle_timer)
		settle_timer = 0.0
	Perf.add("pieces.settle", Time.get_ticks_usec() - tb)


## Landed rubble's sideways velocity after dt seconds of RUBBLE_DRAG, kept below RUBBLE_SIDE_MAX.
static func _rubble_side(side: Vector2, dt: float) -> Vector2:
	return (side * exp(-RUBBLE_DRAG * dt)).limit_length(RUBBLE_SIDE_MAX)


## Hardens pieces that have come to rest, and keeps the number awake within the budget.
func _settle(dt: float) -> void:
	var keep := PackedInt32Array()
	var awake: Array = []
	var slow := {}
	for i in moving_list:
		if not alive[i] or not moving[i]:
			continue
		var b := bodies[i]
		var sleeping: bool = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_SLEEPING)
		var v: Vector3 = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		var w: Vector3 = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
		var speed := v.length() + w.length() * 0.3
		if reporting[i] and v.length() < REPORT_SPEED:
			_report(i, false)
		elif not reporting[i] and v.length() > REPORT_SPEED * 1.25:
			_report(i, true)
		# Creeping landed rubble is damped to rest (see CREEP_DAMP).
		if landed_on[i] and not interior[i] and not twins.has(i):
			if not creeping[i] and not sleeping and v.length() < REPORT_SPEED:
				creeping[i] = 1
				PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, CREEP_DAMP)
				PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, CREEP_ANGULAR_DAMP)
			elif creeping[i] and v.length() > REPORT_SPEED * 1.25:
				creeping[i] = 0
				PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.06)
				PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.15)
		if sleeping or speed < SETTLE_SPEED:
			calm[i] += dt
		else:
			calm[i] = 0.0
		var pos: Vector3 = (PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).origin
		# A loose interior piece lying still hardens almost at once (see INTERIOR_SETTLE).
		if interior[i] and calm[i] >= INTERIOR_SETTLE:
			_harden(i)
			continue
		# Rubble that has landed low down hardens sooner (see SETTLE_TIME_LOW).
		if landed_on[i] and pos.y < 6.0 and calm[i] >= SETTLE_TIME_LOW:
			_harden(i)
			continue
		# Only rubble lying low (on the ground or on other rubble) hardens: a piece still up in a building keeps going.
		# Landed rubble shaking in place hardens (see JITTER_TIME).
		if landed_on[i] and not interior[i]:
			if jit_t[i] < 0.0 or pos.distance_to(jit_at[i]) > JITTER_BOX:
				jit_at[i] = pos
				jit_t[i] = 0.0
			else:
				jit_t[i] += dt
				if jit_t[i] >= JITTER_TIME and v.length() < REST_SPEED and not twins.has(i):
					_harden(i)
					continue
		# Landed rubble sliding slowly for long enough hardens where it has got to (see SLIDE_TIME).
		if landed_on[i] and not interior[i] and not twins.has(i) and cluster_of[i] < 0:
			if v.length() < SLIDE_SPEED:
				slide_t[i] += dt
				if slide_t[i] >= SLIDE_TIME:
					_harden(i)
					continue
			else:
				slide_t[i] = 0.0
		# Landed rubble up in the wreck hardens as soon (see SETTLE_TIME above SETTLE_TIME_LOW).
		if calm[i] >= SETTLE_TIME and (sleeping or landed_on[i] or pos.y < 6.0 or calm[i] >= SETTLE_TIME * 4):
			_harden(i)
			continue
		keep.append(i)
		if not sleeping:
			awake.append([speed, i])
			if v.length() < CLUMP_SPEED and pos.y < 12.0 and not twins.has(i) and not interior[i]:
				var cell := Vector3i((pos / CLUMP_CELL).floor())
				if not slow.has(cell):
					slow[cell] = []
				slow[cell].append([i, v])
	moving_list = keep
	_make_clumps(slow)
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


## Merging rubble: pieces sliding and rolling slowly together in a heap (same 2.5 m cell, moving the same way) are
## joined into one rigid clump, the way a slumping pile moves as a mass. One body instead of a dozen while the heap
## comes to rest, and when it does the clump turns straight into still rubble where it lies. A hard hit or a blast
## breaks it back into its pieces.
const CLUMP_SPEED := 1.2
const CLUMP_CELL := 2.5
const CLUMP_MIN := 4
const CLUMP_SPREAD := 0.6          # m/s: members must move within this of the clump's average

func _make_clumps(slow: Dictionary) -> void:
	var taken := {}
	for cell in slow:
		var list: Array = slow[cell]
		if list.size() < CLUMP_MIN:
			continue
		var mean := Vector3.ZERO
		for e in list:
			mean += e[1]
		mean /= list.size()
		var members := PackedInt32Array()
		for e in list:
			if (e[1] - mean).length() < CLUMP_SPREAD and not taken.has(e[0]):
				members.append(e[0])
		if members.size() < CLUMP_MIN:
			continue
		for i in members:
			taken[i] = true
		_make_clump(members, mean)
	if not taken.is_empty():
		var rest := PackedInt32Array()
		for i in moving_list:
			if not taken.has(i):
				rest.append(i)
		moving_list = rest


func _make_clump(members: PackedInt32Array, vel: Vector3) -> void:
	var total := 0.0
	var com := Vector3.ZERO
	var at: Array = []
	for i in members:
		var t: Transform3D = PhysicsServer3D.body_get_state(bodies[i], PhysicsServer3D.BODY_STATE_TRANSFORM)
		at.append(t)
		total += pieces[i].mass
		com += t.origin * pieces[i].mass
	com /= maxf(total, 1e-6)
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	var offsets: Array = []
	var k := clusters.size()
	for n in members.size():
		var i := members[n]
		var off := Transform3D(at[n].basis, at[n].origin - com)
		_add_shape(body, i, off)
		offsets.append(off)
		PhysicsServer3D.body_set_space(bodies[i], RID())
		if reporting[i]:
			_report(i, false)
		cluster_of[i] = k
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, clampf(total * 0.5, 2.0, 40.0))
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_FRICTION, 0.9)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 1.0)
	PhysicsServer3D.body_set_max_contacts_reported(body, 4)
	PhysicsServer3D.body_set_space(body, space)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), com))
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, vel)
	rid_to_cluster[body] = k
	active.append(k)
	clusters.append({"body": body, "members": members, "offsets": offsets, "joint": RID(), "age": 0.0, "last_speed": vel.length(), "calm": 0.0, "mass": total, "clump": true})
	stats.clumps += 1


## A clump that has come to rest: its pieces become still rubble where they lie, with no second wait.
func _rest_clump(k: int) -> void:
	var c: Dictionary = clusters[k]
	var t: Transform3D = PhysicsServer3D.body_get_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	for n in c.members.size():
		var i: int = c.members[n]
		cluster_of[i] = -1
		if not alive[i]:
			continue
		var pt: Transform3D = t * c.offsets[n]
		var b := bodies[i]
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, pt)
		PhysicsServer3D.body_set_space(b, space)
		_harden(i)
	_unlink(k)
	rid_to_cluster.erase(c.body)
	PhysicsServer3D.free_rid(c.body)
	c.body = RID()


## Steel bends instead of snapping. A long steel beam that comes loose is two halves joined at the middle by a hinge
## that bends under load and stays bent (a plastic hinge): it folds over what it lands on and stays in one piece. The
## second half is drawn in a spare instance of the steel multimesh.
const SPARE_STEEL := 64
const YIELD_MIN_LENGTH := 2.4
const YIELD_LIMIT := 1.2           # radians it can fold either way
var steel_mm: MultiMesh
var spare_slots := PackedInt32Array()
var twins := {}                    # piece -> {body, joint, slot, half (size), axis}


func _can_yield(i: int) -> bool:
	var p := pieces[i]
	if p.mat != "steel" or p.axis != Vector3.ZERO or interior[i] or spare_slots.is_empty() or twins.has(i) or cluster_of[i] >= 0:
		return false
	var long := maxf(p.size.x, p.size.z)
	return long >= YIELD_MIN_LENGTH and p.size.y < 0.7 and minf(p.size.x, p.size.z) < 0.7


func _yield(i: int, vel: Vector3, spin: Vector3) -> void:
	var p := pieces[i]
	var b := bodies[i]
	var axis := 0 if p.size.x >= p.size.z else 2
	var dir := Vector3.ZERO
	dir[axis] = 1.0
	var length: float = p.size[axis]
	var half := p.size
	half[axis] = length / 2
	var t: Transform3D = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var shape := _shape_for(half)
	PhysicsServer3D.body_clear_shapes(b)
	PhysicsServer3D.body_add_shape(b, shape)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, t.translated_local(-dir * length / 4))
	var m := clampf(p.mass * 0.5, 0.25, 10.0)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, m)
	var b2 := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(b2, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_add_shape(b2, shape)
	PhysicsServer3D.body_set_param(b2, PhysicsServer3D.BODY_PARAM_MASS, m)
	PhysicsServer3D.body_set_param(b2, PhysicsServer3D.BODY_PARAM_FRICTION, 0.8)
	PhysicsServer3D.body_set_param(b2, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
	PhysicsServer3D.body_set_param(b2, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.3)
	PhysicsServer3D.body_set_space(b2, space)
	PhysicsServer3D.body_set_state(b2, PhysicsServer3D.BODY_STATE_TRANSFORM, t.translated_local(dir * length / 4))
	PhysicsServer3D.body_set_state(b2, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, vel)
	PhysicsServer3D.body_set_state(b2, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, spin)
	rid_to_piece[b2] = i
	# The hinge turns about the beam's horizontal cross axis (the way gravity bends it), at the middle of the beam.
	var cross := Vector3.FORWARD if axis == 0 else Vector3.RIGHT
	var frame := Basis(dir.cross(cross).normalized(), dir, cross).orthonormalized()
	if frame.z.dot(cross) < 0.0:
		frame = Basis(-frame.x, frame.y, -frame.z)
	var j := PhysicsServer3D.joint_create()
	PhysicsServer3D.joint_make_hinge(j, b, Transform3D(frame, dir * length / 4), b2, Transform3D(frame, -dir * length / 4))
	PhysicsServer3D.hinge_joint_set_flag(j, PhysicsServer3D.HINGE_JOINT_FLAG_USE_LIMIT, true)
	PhysicsServer3D.hinge_joint_set_param(j, PhysicsServer3D.HINGE_JOINT_LIMIT_LOWER, -YIELD_LIMIT)
	PhysicsServer3D.hinge_joint_set_param(j, PhysicsServer3D.HINGE_JOINT_LIMIT_UPPER, YIELD_LIMIT)
	# A motor holding the hinge still, too weak to stop it bending under a real load: the steel's yield.
	PhysicsServer3D.hinge_joint_set_flag(j, PhysicsServer3D.HINGE_JOINT_FLAG_ENABLE_MOTOR, true)
	PhysicsServer3D.hinge_joint_set_param(j, PhysicsServer3D.HINGE_JOINT_MOTOR_TARGET_VELOCITY, 0.0)
	PhysicsServer3D.hinge_joint_set_param(j, PhysicsServer3D.HINGE_JOINT_MOTOR_MAX_IMPULSE, YIELD_STIFF * m * length)
	PhysicsServer3D.joint_disable_collisions_between_bodies(j, true)
	var slot := spare_slots[spare_slots.size() - 1]
	spare_slots.resize(spare_slots.size() - 1)
	steel_mm.set_instance_color(slot, base_color[i])
	steel_mm.set_instance_custom_data(slot, Color(p.pos.x, p.pos.y, p.pos.z, wear_of(p.id)))
	twins[i] = {"body": b2, "joint": j, "slot": slot, "half": half, "axis": axis}
	stats.yielded += 1

## How stiff a steel hinge is, per tonne and metre of the beam (the motor's most impulse a step).
const YIELD_STIFF := 0.04


func _unyield(i: int) -> void:
	var tw: Dictionary = twins[i]
	PhysicsServer3D.free_rid(tw.joint)
	rid_to_piece.erase(tw.body)
	PhysicsServer3D.free_rid(tw.body)
	steel_mm.set_instance_transform(tw.slot, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
	spare_slots.append(tw.slot)
	twins.erase(i)


## Draws a piece where its body is (both halves of a bent steel beam).
func _draw_piece(i: int, t: Transform3D) -> void:
	var mm: MultiMesh = slot_mm[i]
	if twins.has(i):
		var tw: Dictionary = twins[i]
		mm.set_instance_transform(slot_i[i], Transform3D(t.basis.scaled_local(tw.half), t.origin))
		var t2: Transform3D = PhysicsServer3D.body_get_state(tw.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		steel_mm.set_instance_transform(tw.slot, Transform3D(t2.basis.scaled_local(tw.half), t2.origin))
		return
	mm.set_instance_transform(slot_i[i], Transform3D(t.basis * pieces[i].look(), t.origin))


## Contacts are only collected for a piece moving fast enough to knock something loose: below REPORT_SPEED it can't
## (the softest material takes 1.6 m/s), and collecting contacts for every moving body was the biggest cost on the main
## thread while a block came down.
const REPORT_SPEED := 0.8

var fast_list := PackedInt32Array()     # pieces Jolt collects contacts for (moving fast enough to knock things)

func _report(i: int, on: bool) -> void:
	if on and not reporting[i]:
		fast_list.append(i)
	reporting[i] = 1 if on else 0
	PhysicsServer3D.body_set_max_contacts_reported(bodies[i], 4 if on else 0)


func _harden(i: int) -> void:
	var b := bodies[i]
	_xf.erase(b)
	if reporting[i]:
		_report(i, false)
	var t: Transform3D = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM)
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	moving[i] = 0
	hardened[i] = 1
	stats.hardened += 1
	if _audit_woken.get(i, 0) < 2:
		_audit.append([i, Engine.get_physics_frames() + AUDIT_DELAY, AUDIT_LOOKS])
	var hc := Vector2i(floori(t.origin.x / LOST_CELL), floori(t.origin.z / LOST_CELL))
	if not _hard_grid.has(hc):
		_hard_grid[hc] = PackedInt32Array()
	_hard_grid[hc].append(i)
	if twins.has(i):
		var tw: Dictionary = twins[i]
		var t2: Transform3D = PhysicsServer3D.body_get_state(tw.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		PhysicsServer3D.body_set_mode(tw.body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_state(tw.body, PhysicsServer3D.BODY_STATE_TRANSFORM, t2)
	_draw_piece(i, t)


## Rubble that has hardened lies where it landed, on whatever was under it: a floor, a stair, a heap. When that goes,
## it must fall too, or it is left hanging in the air (a still body stays put whatever happens round it, and the
## insides harden within a third of a second, long before the floor they landed on may go). So every piece that
## starts to fall or is destroyed leaves a box over itself (_lost), and once a step the hardened rubble lying in those
## boxes is woken (_wake_lost), and the chunks and interior debris lying in them are told (support_gone).
## Hardened pieces are looked up in a coarse grid of where they came to rest, filled as they harden.
const LOST_CELL := 2.0
var _hard_grid := {}               # Vector2i -> PackedInt32Array of pieces that hardened there (some since woken)
var _lost_boxes: Array = []


func _lost(i: int, c: Vector3) -> void:
	if interior[i] or pieces[i].mat == "glass":
		return
	var s := pieces[i].size
	# Rubble lies any way up, so its box is the piece's widest extent each way; a standing piece's is its own.
	if moving[i] or hardened[i] or cluster_of[i] >= 0:
		var e := maxf(s.x, maxf(s.y, s.z))
		s = Vector3(e, minf(s.x, minf(s.y, s.z)) * 2.0, e)
	# From the piece's middle (what lies beside a wall is not on it) to a little above its top, and a hand's width past
	# its sides (a board lying across the edge of a slab).
	var half := Vector3(s.x * 0.5 + 0.15, 0.0, s.z * 0.5 + 0.15)
	_lost_boxes.append(AABB(Vector3(c.x - half.x, c.y, c.z - half.z), Vector3(half.x * 2, s.y * 0.5 + 0.6, half.z * 2)))


## Rubble can also harden on something still moving slowly (a section slumping, a clump sliding) that then moves
## away from under it. So each piece that hardens is looked at a few times over the next two seconds (Support.hangs),
## a handful a step, and woken if nothing is under it any more. A piece woken this way more than twice is left alone
## (balanced on an edge the probes miss, it would only be woken over and over).
const AUDIT_DELAY := 20            # physics steps between looks
const AUDIT_LOOKS := 4
const AUDIT_PER_STEP := 24
## Rubble that came to rest on something still moving (Support.on_moving: a slab creeping down, a clump sliding) is
## looked at for as long as that goes on, up to AUDIT_RIDE more looks (about twelve seconds): such a slab can creep
## for seconds and then drop, long after the first looks, and nothing else tells what lay on it.
const AUDIT_RIDE := 36
var _audit: Array = []             # [piece, step due, looks left, more looks while riding (once the first are done)]
var _audit_woken := {}             # piece -> times woken by a look


func _run_audit() -> void:
	var now := Engine.get_physics_frames()
	var space := get_world_3d().direct_space_state
	var n := 0
	var later: Array = []
	while not _audit.is_empty() and n < AUDIT_PER_STEP:
		var e: Array = _audit[0]
		if e[1] > now:
			break
		_audit.pop_front()
		var i: int = e[0]
		if not alive[i] or not hardened[i]:
			continue
		n += 1
		var t := transform_of(i)
		if Support.hangs(space, t, pieces[i].size, [bodies[i]]):
			_audit_woken[i] = _audit_woken.get(i, 0) + 1
			_lost(i, t.origin)
			_wake(i)
			stats.woken = stats.get("woken", 0) + 1
		elif e[2] > 1:
			later.append([i, now + AUDIT_DELAY, e[2] - 1])
		elif _audit_more(e, space, t, pieces[i].size, [bodies[i]]):
			later.append([i, now + AUDIT_DELAY, 1, e[3] - 1 if e.size() > 3 else AUDIT_RIDE])
	_audit.append_array(later)


## Whether a thing whose first looks are done is looked at again: while what holds it up is still moving, until its
## riding looks run out (e[3], AUDIT_RIDE to start with).
static func _audit_more(e: Array, space: PhysicsDirectSpaceState3D, t: Transform3D, size: Vector3, skip: Array) -> bool:
	if e.size() > 3 and e[3] <= 0:
		return false
	return Support.on_moving(space, t, size, skip)


func _wake_lost() -> void:
	var boxes := _lost_boxes
	_lost_boxes = []
	for a in boxes:
		var lo := Vector2i(floori(a.position.x / LOST_CELL), floori(a.position.z / LOST_CELL))
		var hi := Vector2i(floori(a.end.x / LOST_CELL), floori(a.end.z / LOST_CELL))
		for x in range(lo.x, hi.x + 1):
			for z in range(lo.y, hi.y + 1):
				var c := Vector2i(x, z)
				if not _hard_grid.has(c):
					continue
				var keep := PackedInt32Array()
				for j in _hard_grid[c]:
					if not alive[j] or not hardened[j]:
						continue
					var o := transform_of(j).origin
					if a.has_point(o):
						# Whatever lies on it in turn goes next step.
						_lost(j, o)
						_wake(j)
						stats.woken = stats.get("woken", 0) + 1
					else:
						keep.append(j)
				_hard_grid[c] = keep
	support_gone.emit(boxes)


## Hardened rubble becomes a rigid body again (a blast nearby, a hard hit, or what it rests on going).
func _wake(i: int) -> void:
	if not alive[i] or not hardened[i]:
		return
	hardened[i] = 0
	moving[i] = 1
	calm[i] = 0.0
	moving_list.append(i)
	var b := bodies[i]
	_xf.erase(b)
	# Its settle clocks start again, as for a piece just freed: left as they were when it hardened (sliding for
	# SLIDE_TIME, shaking in place for JITTER_TIME), it would harden again the next step, where it is, in the air.
	landed_on[i] = 0
	jit_t[i] = -1.0
	slide_t[i] = 0.0
	if creeping[i]:
		creeping[i] = 0
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.06)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.15)
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_SLEEPING, false)
	# A nudge down, so it starts to fall at once rather than reading as still and settling again where it was.
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3(0, -0.6, 0))


## Wood that has burned: darker and drawn with its damage.
func scorch(i: int) -> void:
	var c := base_color[i]
	base_color[i] = Color(c.r * 0.28, c.g * 0.25, c.b * 0.23, c.a)
	damage[i] = maxf(damage[i], 0.5)
	drawn_damage[i] = -1.0
	_show_damage(i)


## A chunk of flying debris hitting a piece: glass breaks, anything else is cracked, and knocked loose if the hit is
## hard enough for its material (as a falling piece would knock it).
func debris_hit(j: int, vel: Vector3, mass: float) -> void:
	if not alive[j] or moving[j]:
		return
	var q := pieces[j]
	var speed := vel.length()
	if q.mat == "glass":
		destroy(j, vel * 0.3)
		return
	var heft := clampf(mass / maxf(q.mass, 0.05), 0.0, 2.0)
	_hurt(j, 0.04 * speed * heft)
	if speed * sqrt(heft) > Structure.MATERIALS[q.mat].safe_impact * IMPACT_K * 1.4:
		free_piece(j, vel * 0.2)


var torn := {}                     # joints torn apart (see StructureSolver.torn)
## The connections the structural check found letting go (key as torn -> the connection's name: "bolted", "nailed"...).
## A torn connection stays torn: the next check starts from it instead of working the break out again, so a beam whose
## shear tabs gave once does not hang back on them when the load on it eases for a moment.
var torn_by := {}
## Where each piece the structural check found overloaded gave (StructureSolver.fail_at, kept from check to check):
## a steel member broken up later, when it lands or is struck, still kinks at that joint.
var gave_at := {}

## Keeps the connections the last check tore (StructureSolver.broken) as torn from now on. The check itself runs on
## until nothing more lets go, so what a torn member held has already been followed down; only when it stopped at its
## last pass are the buildings the connections were in checked again. (Checking them again every time cost a whole
## extra check after every check that tore something, finding nothing new.)
func _adopt_broken() -> void:
	for i in solver.fail_at:
		gave_at[i] = solver.fail_at[i]
	for key in solver.broken:
		if torn.has(key):
			continue
		torn[key] = true
		torn_by[key] = solver.broken[key]
		if solver.converged:
			continue
		var a: int = key / 1000003
		if a >= 0 and a < pieces.size():
			dirty[owner_of[a]] = true
			support_dirty = true
const TEAR_AT := 1.3

## Adds damage to a piece (blasts, hard knocks) and shows it.
func _hurt(i: int, amount: float) -> void:
	if amount <= 0.0:
		return
	damage[i] = minf(damage[i] + amount, 1.0)
	if _blast_from != null and not hot_at.has(i):
		_set_hot(i, (_blast_from as Vector3).clamp(pieces[i].pos - pieces[i].size / 2, pieces[i].pos + pieces[i].size / 2) - pieces[i].pos)
	if pieces[i].mat != "glass":
		dirty[owner_of[i]] = true
		support_dirty = true
		# Two pieces both badly hurt tear apart where they meet: the joint carries nothing any more, so a wall can
		# come away from the floor it stood on though neither piece has broken.
		for j in pieces[i].neighbours:
			if damage[i] + damage[j] > TEAR_AT and pieces[j].mat != "glass":
				torn[mini(i, j) * 1000003 + maxi(i, j)] = true
	_show_damage(i)


## Draws a piece's cracks: its damage, or how close to its limit it is working, whichever is more.
func _show_damage(i: int) -> void:
	var strain := smoothstep(0.5, 1.0, solver.util[i]) * 0.85 if _still(i) else 0.0
	var d := maxf(damage[i], strain)
	if absf(d - drawn_damage[i]) < 0.02:
		return
	if d > 0.2 and not hot_at.has(i) and alive[i]:
		var p := pieces[i]
		if gave_at.has(i):
			_set_hot(i, (gave_at[i] as Vector3) - p.pos)
		elif strain > 0.2 and p.size.y > maxf(p.size.x, p.size.z):
			# Crushed by what it carries: it starts to go at its head or its foot, where the load comes in.
			var top := ((p.id * 2654435761) & 0xFFFF) % 2 == 0
			_set_hot(i, Vector3(0, (0.32 if top else -0.32) * p.size.y, 0))
	drawn_damage[i] = d
	var c := base_color[i]
	c.a = 1.0 - d
	(slot_mm[i] as MultiMesh).set_instance_color(slot_i[i], c)


## Where a still piece is drawn: lower than built while its floor sags.
func _drawn_pos(i: int) -> Vector3:
	if live != null and live.block_of[i] >= 0:
		return live.xform(i).origin
	return pieces[i].pos - Vector3(0, sag.get(i, 0.0), 0)


## Sections of the same floor that come down together stay joined along their shared edge by a hinge that bends a
## little, so a floor folds and buckles as it falls instead of breaking into separate stiff plates. A joint tears
## when it has bent too far, and goes when either section breaks up.
const FOLD_LIMIT := 0.5            # radians each joint can fold
const FOLD_BREAK := 0.42           # radians of bend at which it tears
var links: Array = []              # [joint, cluster a, cluster b]

func _link_sections(made: Dictionary) -> void:
	for cell in made:
		for step in [Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 1, 0)]:
			var other: Vector3i = cell + step
			if not made.has(other):
				continue
			var ka: int = made[cell]
			var kb: int = made[other]
			var a: Dictionary = clusters[ka]
			var b: Dictionary = clusters[kb]
			if not a.body.is_valid() or not b.body.is_valid():
				continue
			var ta: Transform3D = PhysicsServer3D.body_get_state(a.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
			var tb: Transform3D = PhysicsServer3D.body_get_state(b.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
			if step.y == 1:
				# A storey over a storey: held fast to the one under it while they fall, as the frame of a real building
				# holds its floors together, so the upper storeys drop as one mass instead of the lighter top ones
				# drifting apart first. The joint goes when the section under it breaks up where it lands, so the mass
				# breaks from the bottom, storey by storey, as each one hits.
				var mid := (ta.origin + tb.origin) * 0.5
				var lj := PhysicsServer3D.joint_create()
				PhysicsServer3D.joint_make_generic_6dof(lj, a.body, Transform3D(Basis(), ta.affine_inverse() * mid), b.body, Transform3D(Basis(), tb.affine_inverse() * mid))
				PhysicsServer3D.joint_disable_collisions_between_bodies(lj, true)
				links.append([lj, ka, kb])
				continue
			# The shared edge: on the cell boundary between them, at the height of the two sections.
			var pivot := (ta.origin + tb.origin) * 0.5
			if step.x == 1:
				pivot.x = (cell.x + 1) * CELL
			else:
				pivot.z = (cell.z + 1) * CELL
			var axis := Vector3.BACK if step.x == 1 else Vector3.RIGHT
			var frame := Basis(axis.cross(Vector3.UP), Vector3.UP, axis).orthonormalized()
			var j := PhysicsServer3D.joint_create()
			PhysicsServer3D.joint_make_hinge(j, a.body, Transform3D(frame, ta.affine_inverse() * pivot), b.body, Transform3D(frame, tb.affine_inverse() * pivot))
			PhysicsServer3D.hinge_joint_set_flag(j, PhysicsServer3D.HINGE_JOINT_FLAG_USE_LIMIT, true)
			PhysicsServer3D.hinge_joint_set_param(j, PhysicsServer3D.HINGE_JOINT_LIMIT_LOWER, -FOLD_LIMIT)
			PhysicsServer3D.hinge_joint_set_param(j, PhysicsServer3D.HINGE_JOINT_LIMIT_UPPER, FOLD_LIMIT)
			PhysicsServer3D.joint_disable_collisions_between_bodies(j, true)
			links.append([j, ka, kb])


## Frees the folding joints of a section before its body goes.
func _unlink(k: int) -> void:
	if links.is_empty():
		return
	var keep: Array = []
	for l in links:
		if l[1] == k or l[2] == k:
			PhysicsServer3D.free_rid(l[0])
		else:
			keep.append(l)
	links = keep


func _step_links() -> void:
	if links.is_empty():
		return
	var keep: Array = []
	for l in links:
		var a: Dictionary = clusters[l[1]]
		var b: Dictionary = clusters[l[2]]
		if not a.body.is_valid() or not b.body.is_valid():
			PhysicsServer3D.free_rid(l[0])
			continue
		var qa: Quaternion = (PhysicsServer3D.body_get_state(a.body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).basis.get_rotation_quaternion()
		var qb: Quaternion = (PhysicsServer3D.body_get_state(b.body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).basis.get_rotation_quaternion()
		if (qa.inverse() * qb).get_angle() > FOLD_BREAK:
			PhysicsServer3D.free_rid(l[0])
			var at: Vector3 = (PhysicsServer3D.body_get_state(a.body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).origin
			hinge_torn.emit(at)
			continue
		keep.append(l)
	links = keep


func _make_cluster(members: PackedInt32Array, hinge := true) -> int:
	if live != null:
		live.detach_many(members)
	var total := 0.0
	var com := Vector3.ZERO
	for i in members:
		total += pieces[i].mass
		com += _drawn_pos(i) * pieces[i].mass
	com /= maxf(total, 1e-6)
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	var offsets: Array = []
	var k := clusters.size()
	for i in members:
		var off := Transform3D(Basis(), _drawn_pos(i) - com)
		# The insides ride along with the section they stand in, drawn with it but with no shape of their own.
		if not interior[i]:
			_add_shape(body, i, off)
		offsets.append(off)
		_lost(i, _drawn_pos(i))
		PhysicsServer3D.body_set_space(bodies[i], RID())
		moving[i] = 1
		hardened[i] = 0
		cluster_of[i] = k
		_to_rubble(i)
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
		if interior[i]:
			continue
		for j in pieces[i].neighbours:
			if _still(j) and pieces[j].mat != "glass" and not interior[j]:
				contacts.append((pieces[i].pos + pieces[j].pos) * 0.5)
				holder = j
	var joint := RID()
	if hinge and not contacts.is_empty() and holder >= 0:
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
	active.append(k)
	clusters.append({"body": body, "members": members, "offsets": offsets, "joint": joint, "age": 0.0, "last_speed": 0.0, "calm": 0.0, "mass": total})
	stats.freed += members.size()
	support_dirty = true
	return k


var rid_to_cluster := {}


## Takes on a live structure's block that nothing holds any more (LiveFrame) as a falling section: its body, already
## moving in the world, and its pieces at their places in it. From here it is a section like any other: it breaks up
## where it lands hard, or comes to rest and turns to rubble.
func _adopt_section(body: RID, members: PackedInt32Array, offsets: Array, total: float) -> int:
	var k := clusters.size()
	for i in members:
		if not alive[i]:
			continue
		moving[i] = 1
		hardened[i] = 0
		cluster_of[i] = k
		_to_rubble(i)
		dirty[owner_of[i]] = true
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, clampf(total * 0.5, 2.0, 40.0))
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.3)
	PhysicsServer3D.body_set_max_contacts_reported(body, 8)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, false)
	rid_to_cluster[body] = k
	active.append(k)
	var st := PhysicsServer3D.body_get_direct_state(body)
	clusters.append({"body": body, "members": members, "offsets": offsets, "joint": RID(), "age": 0.0,
		"last_speed": st.linear_velocity.length() if st else 0.0, "calm": 0.0, "mass": total})
	stats.freed += members.size()
	support_dirty = true
	return k

var _trail_budget := 0

func _step_clusters(dt: float) -> void:
	_trail_budget = 6
	var still_falling := PackedInt32Array()
	for k in active:
		if clusters[k].body.is_valid():
			still_falling.append(k)
	active = still_falling
	for k in active:
		var c: Dictionary = clusters[k]
		if not c.body.is_valid():
			continue
		c.age += dt
		var st := PhysicsServer3D.body_get_direct_state(c.body)
		if st == null:
			continue
		# A section that slipped through the ground (struck it edge-on at speed) is broken up, and its pieces are
		# tidied away as pieces below the world are; left whole it would fall for ever and keep the scene awake.
		if st.transform.origin.y < -20:
			_shatter(k)
			continue
		var speed := st.linear_velocity.length() + st.angular_velocity.length() * 2.0
		# A section falling fast sheds dust and grit from its broken edges as it goes.
		if st.linear_velocity.length() > 4.0 and _trail_budget > 0 and randf() < 0.35:
			_trail_budget -= 1
			var m: int = c.members[randi() % c.members.size()]
			shedding.emit(st.transform * c.offsets[c.members.find(m)].origin, pieces[m].mat, st.linear_velocity)
		if c.has("topple"):
			_topple_press(c, st, dt)
			if _step_topple(k, c, st, dt):
				continue
		elif c.joint.is_valid():
			var bent := st.transform.basis.get_rotation_quaternion().get_angle()
			if bent > HINGE_BREAK or c.age > HINGE_MAX_TIME:
				PhysicsServer3D.free_rid(c.joint)
				c.joint = RID()
				hinge_torn.emit(st.transform.origin)
		# A hard landing breaks it into its pieces; so does coming to rest (then the pieces harden as rubble).
		var hit := false
		var stump: int = c.get("stump", -1)
		for n in st.get_contact_count():
			var other: RID = st.get_contact_collider(n)
			var hit_j: int = rid_to_piece.get(other, -1)
			if hit_j < 0 and live != null:
				hit_j = live.piece_at(other, st.get_contact_collider_position(n))
			if hit_j >= 0:
				var j: int = hit_j
				if alive[j] and not moving[j]:
					var q := pieces[j]
					# A toppling mass resting on its own stumps is not striking them.
					if owner_of[j] == stump and q.pos.y < c.get("pivot_y", 0.0) + 0.5:
						continue
					var heft := clampf(c.mass / maxf(q.mass, 0.05), 0.0, 4.0)
					# What it strikes takes damage by the energy of the blow: the falling mass's share of it, at the speed
					# of the point that hits (a turning mass's far end moves far faster than its middle), against what
					# the piece's material takes unhurt. A toppled building hitting the one beside it cracks and breaks
					# what it lands on, and the structural check decides what that brings down.
					var hv: Vector3 = c.get("last_v", Vector3.ZERO) + (c.get("last_w", Vector3.ZERO) as Vector3).cross(st.get_contact_local_position(n) - st.transform.origin)
					var safe_v: float = Structure.MATERIALS[q.mat].safe_impact * IMPACT_K
					var share: float = c.mass / maxi(st.get_contact_count(), 1)
					var blow := 0.5 * share * hv.length_squared() * HIT_HURT / (maxf(q.mass, 0.05) * safe_v * safe_v)
					if solver.debug_tip and c.has("topple") and owner_of[j] != stump:
						print("topple struck %s piece %d (%.1f t): hv %.1f, share %.0f t, blow %.3f, last_speed %.1f" % [q.mat, j, q.mass, hv.length(), share, blow, c.last_speed])
					if blow > 0.05 and q.mat != "glass":
						_hurt(j, minf(blow, 1.0))
						if owner_of[j] != stump:
							stats.struck += 1
					if c.last_speed * sqrt(heft) > Structure.MATERIALS[q.mat].safe_impact * IMPACT_K or blow > 1.0:
						free_piece(j, st.linear_velocity * 0.3)
					elif c.last_speed > 1.0 and (live == null or live.block_of[j] < 0):
						# (A live structure's own check takes the blow from the contact on its block, so it is not
						# counted twice here.)
						# A falling section landing on a floor loads it with far more than its weight at rest: if
						# the floor can't take it, it goes too, and the collapse runs on down storey by storey.
						# The blow by its energy against the give of what it lands on (OuterLoads.blow).
						var extra: float = OuterLoads.blow(c.mass, c.last_speed, q.mat) * IMPACT_SHARE / maxi(st.get_contact_count(), 1)
						impact_load[j] = maxf(impact_load.get(j, 0.0), extra)
						dirty[owner_of[j]] = true
						support_dirty = true
			hit = true
		if c.last_speed < REST_SPEED:
			var total := 0.0
			for m in c.members:
				total += pieces[m].mass
			_note_resting(-1 - k, st, total)
		var hard: bool = c.last_speed > SHATTER_SPEED
		if c.has("topple"):
			# A toppling mass is never off what it stands on, so its speed says nothing of a landing: it lands hard
			# when what it comes down on takes its motion, the change in its motion and turning in one step (turning
			# counted at its radius of gyration), as the blow a landing deals is the jolt in velocity, not the speed
			# lost. Rocking over a landed edge keeps most of it, and only its storey joints (_step_topple) may break
			# it there; slapping down flat spends it all. Read from the energy lost instead, a mass sliding on at 4
			# m/s and slowed to 3.6 by what it grazed counted as losing 2.9 m/s, and the hotel's upper storeys broke
			# up into rubble at 24 degrees of lean, short of the warehouse.
			var w: Dictionary = c.whole
			var wm: float = maxf(w.m, 1e-6)
			var rg2: float = maxf((w.uu + w.hh) / wm - (w.u * w.u + w.h * w.h) / (wm * wm), 1.0)
			var lw: Vector3 = c.get("last_w", st.angular_velocity)
			var lv: Vector3 = c.get("last_v", st.linear_velocity)
			var lost := (lv - st.linear_velocity).length_squared() + rg2 * (lw - st.angular_velocity).length_squared()
			hard = sqrt(maxf(lost, 0.0)) > SHATTER_SPEED * TOPPLE_LAND
			if solver.debug_tip and sqrt(maxf(lost, 0.0)) > 0.5:
				var upv := st.transform.basis.y
				print("topple %d lost speed at %.2f s: lean %.1f deg, lost %.2f m/s, v %.2f, w %.2f, contacts %d, pieces %d" % [k, c.age, rad_to_deg(atan2(upv.dot(c.out), upv.y)), sqrt(maxf(lost, 0.0)), st.linear_velocity.length(), st.angular_velocity.length(), st.get_contact_count(), c.members.size()])
		if hit and hard and not c.joint.is_valid():
			landed.emit(st.transform.origin, c.mass, c.last_speed)
			_shatter(k, true)
			continue
		# A section (or a clump of rubble) that has come down on something without breaking up slides and slumps no
		# further than loose rubble would (see RUBBLE_DRAG). One still swinging on its hinge is left to swing.
		# A toppling mass is not rubble: its centre moves sideways because it turns about the edge it has landed on or
		# sinks into the stumps it crushed, even while turning slowly, and drag there stops it turning over. The
		# physics engine's own friction holds it where it slides; it gets rubble drag once it has broken up.
		if hit and not c.joint.is_valid() and not c.has("topple"):
			var lv := st.linear_velocity
			var side := _rubble_side(Vector2(lv.x, lv.z), dt)
			st.linear_velocity = Vector3(side.x, lv.y, side.y)
		if speed < 0.2:
			c.calm += dt
			if c.calm > 0.6:
				if c.get("clump", false):
					_rest_clump(k)
				else:
					_shatter(k)
				continue
		else:
			c.calm = 0.0
		c.last_speed = st.linear_velocity.length()
		c.last_v = st.linear_velocity
		c.last_w = st.angular_velocity


## Toppling (StructureSolver.topples): a tall part of a building whose centre of mass has gone past the edge of what
## still holds it turns over as one mass about that edge, pinned there by a hinge to the stumps it stood on. While it
## turns, the bending in each storey joint from its own weight and the turning is worked out (as for a tall chimney
## falling, which breaks about a third of the way up); a joint bent past its strength splits the mass there, and the
## part above flies on alone. The hinge lets go when the lean passes TOPPLE_RELEASE (its base slides off the stumps) or
## the stumps it turns on are gone (a later charge, or crushed). Where it lands, what it strikes takes damage by the
## energy of the blow (HIT_HURT).
## A toppling mass breaks up on landing when what it lands on takes this much of SHATTER_SPEED from its motion in one
## step (see _step_clusters).
const TOPPLE_LAND := 1.0
## Off its hinge, how much of each step's measured turning and motion a toppling mass's storey joints feel (the rest
## carried from the steps before): a joint feels the knocks of a mass grinding down onto its crushed storey averaged
## over a few tenths of a second, not the physics engine's one-step contact spikes against the storey landed below it
## (at 0.15 those spikes split the hotel storey by storey at 14 degrees of lean, and it sank instead of going over).
const TOPPLE_SMOOTH := 0.05
const TOPPLE_RELEASE := 0.95       # radians of lean at which the hinge lets go
## How far (m, along the lean) from the pivot's line the stumps that share the hinge's load stand.
const HINGE_ROW := 1.0
const TOPPLE_MAX_TIME := 8.0
## How many contacts the physics engine reports for a toppling mass. What it presses on is loaded and crushed only
## if its contact is reported (_topple_press), and a whole building's underside grinding on its crushed stumps
## fills 32 at the back alone: the loose column lengths and walls propping its front were never seen, never crushed,
## and the hotel came to rest on them at 6 degrees of lean.
const TOPPLE_CONTACTS := 128
## How much of a storey joint's strength resists the bending of a toppling mass: shear strength (the pull a joint
## takes) times each wall's and column's cross-section times its distance from the joint's middle line.
const TOPPLE_K := 1.0
## Damage done by a falling mass's blow, per unit of the energy it brings against what the struck piece takes unhurt
## (its mass times its safe knock speed squared).
const HIT_HURT := 0.05


func _topple_all(list: Array) -> void:
	for t in list:
		var solid := PackedInt32Array()
		for i in t.members:
			if not _still(i) or pieces[i].bolted:
				continue
			if pieces[i].mat == "glass":
				destroy(i, Vector3(0, -1, 0))
			else:
				solid.append(i)
		if solid.size() < CLUSTER_MIN:
			for i in solid:
				free_piece(i)
			continue
		_make_topple(solid, t.pivot, t.dir)


func _make_topple(members: PackedInt32Array, pivot: Vector3, dir: Vector2) -> int:
	var k := _make_cluster(members, false)
	var c: Dictionary = clusters[k]
	var out := Vector3(dir.x, 0, dir.y).normalized()
	var axis := out.cross(Vector3.UP).normalized()
	# The stump it turns on: the still piece of the same building nearest the pivot.
	var stump := -1
	var near := INF
	var own := owner_of[members[0]]
	for i in range(ranges[own][0], ranges[own][0] + ranges[own][1]):
		if _still(i) and not interior[i] and pieces[i].mat != "glass":
			var d := pieces[i].pos.distance_to(pivot - Vector3(0, pieces[i].size.y / 2, 0))
			if d < near:
				near = d
				stump = i
	# The hinge stands for the whole row of stumps along the edge it turns on, not the one it is pinned to: every still
	# wall and column of the same building whose top is at the pivot and that stands within HINGE_ROW of the pivot's
	# line (across the lean) shares its load.
	var row := PackedInt32Array()
	for i in range(ranges[own][0], ranges[own][0] + ranges[own][1]):
		var q := pieces[i]
		if not _still(i) or interior[i] or q.mat == "glass" or _flat(q):
			continue
		var d3 := q.pos - pivot
		if absf(q.pos.y + q.size.y / 2 - pivot.y) < 0.6 and absf(d3.x * out.x + d3.z * out.z) < HINGE_ROW:
			row.append(i)
	if stump >= 0 and not row.has(stump):
		row.append(stump)
	var t: Transform3D = PhysicsServer3D.body_get_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	if stump >= 0 and near < 3.0:
		var basis := Basis(axis.cross(Vector3.UP), Vector3.UP, axis).orthonormalized()
		var joint := PhysicsServer3D.joint_create()
		PhysicsServer3D.joint_make_hinge(joint, c.body, Transform3D(basis, pivot - t.origin), bodies[stump], Transform3D(basis, pivot - pieces[stump].pos))
		PhysicsServer3D.joint_disable_collisions_between_bodies(joint, true)
		c.joint = joint
	PhysicsServer3D.body_set_param(c.body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.02)
	PhysicsServer3D.body_set_max_contacts_reported(c.body, TOPPLE_CONTACTS)
	c.topple = true
	c.stump = own
	c.stump_piece = stump
	c.hinge_row = row
	c.pivot_y = pivot.y
	c.pivot_local = pivot - t.origin
	c.out = out
	c.axis = axis
	_topple_sections(c)
	stats.toppled += 1
	return k


## Works out, for a toppling mass, the storey joints it may break at: for each, the mass above it and its first and
## second moments (along the lean and up from the pivot, in the mass's own frame), and how much bending the joint holds.
func _topple_sections(c: Dictionary) -> void:
	var pl: Vector3 = c.pivot_local
	var out: Vector3 = c.out
	var levels := {}
	for n in c.members.size():
		var i: int = c.members[n]
		if interior[i] or not _flat(pieces[i]):
			continue
		var top: float = c.offsets[n].origin.y - pl.y + pieces[i].size.y / 2
		if top > 1.0:
			levels[snappedf(top, 0.1)] = true
	# Slab tops a few centimetres apart are one storey joint (a slab and the edge beam beside it): kept as the lowest,
	# or a joint with only a sliver of wall on it would split the mass at the first step.
	var tops: Array = levels.keys()
	tops.sort()
	var kept: Array = []
	for s in tops:
		if kept.is_empty() or s - kept[-1] > 0.15:
			kept.append(s)
	var whole := {"m": 0.0, "u": 0.0, "h": 0.0, "uu": 0.0, "hh": 0.0, "uh": 0.0}
	var secs: Array = []
	for s in kept:
		secs.append({"s": s, "m": 0.0, "u": 0.0, "h": 0.0, "uu": 0.0, "hh": 0.0, "uh": 0.0, "cap": 0.0})
	var ns := secs.size()
	# Every piece counts toward the whole mass and toward each joint at or below its underside (the joints are sorted
	# from the bottom, so those are the first k). Added once into joint k-1's bucket and summed down from the top
	# afterwards: the same sums as adding it to every one of those joints, without going over every joint for every
	# piece (a whole tower toppling is 2,700 pieces over 40 storeys, and that was 40 ms of one frame).
	var bucket: Array = []
	for k in ns:
		bucket.append(PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0]))
	var w := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	# Which joints each standing piece may stand on (its underside from s - 0.06 to s + 0.16), for the strengths below.
	var on: Array = []
	for k in ns:
		on.append([])
	for n in c.members.size():
		var i: int = c.members[n]
		var p := pieces[i]
		var r: Vector3 = c.offsets[n].origin - pl
		var u := r.dot(out)
		var h := r.y
		var mm := p.mass
		var bottom := h - p.size.y / 2
		var sums := PackedFloat64Array([mm, mm * u, mm * h, mm * u * u, mm * h * h, mm * u * h])
		for q in 6:
			w[q] += sums[q]
		var k := kept.bsearch(bottom + 0.16, false)    # joints 0..k-1 have s <= bottom + 0.16
		if k > 0:
			var b: PackedFloat64Array = bucket[k - 1]
			for q in 6:
				b[q] += sums[q]
			bucket[k - 1] = b
		if not interior[i] and not _flat(p):
			# Joints with s in [bottom - 0.16, bottom + 0.06]: the piece's underside is within -0.06..+0.16 of them.
			for j in range(kept.bsearch(bottom - 0.16, true), mini(kept.bsearch(bottom + 0.06, false), ns)):
				(on[j] as Array).append([n, u])
	var run := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	for k in range(ns - 1, -1, -1):
		var b: PackedFloat64Array = bucket[k]
		for q in 6:
			run[q] += b[q]
		var sec: Dictionary = secs[k]
		sec.m = run[0]; sec.u = run[1]; sec.h = run[2]; sec.uu = run[3]; sec.hh = run[4]; sec.uh = run[5]
	whole.m = w[0]; whole.u = w[1]; whole.h = w[2]; whole.uu = w[3]; whole.hh = w[4]; whole.uh = w[5]
	# Each joint's strength: the walls and columns standing on it.
	for k in ns:
		var sec: Dictionary = secs[k]
		var area := 0.0
		var au := 0.0
		var joint: Array = []
		for e in on[k]:
			var i: int = c.members[e[0]]
			var p := pieces[i]
			var a: float = p.size.x * p.size.z * solver.shear_of[solver.mat[i]]
			joint.append([e[1], a])
			area += a
			au += a * e[1]
		if joint.is_empty():
			sec.cap = -1.0
			continue
		var mid := au / area
		sec.mid = mid
		for jt in joint:
			sec.cap += TOPPLE_K * jt[1] * absf(jt[0] - mid)
	c.whole = whole
	c.secs = secs


## What a toppling mass rests or presses on carries its share of the mass's weight and turning, read from the contact
## pushes the physics engine works out (each push against the weight of the body it moves, times the mass in tonnes),
## and is crushed when that load is more than its cross-section takes (as the structural check's crushing, under the
## dynamic load). A shopfront pane or a partition left standing under a leaning building gives at once instead of
## propping it up, and so does a loose piece it lands on (a charge at a column's foot knocks the column's upper lengths
## loose, and they stay standing in place: as solid bodies they held the hotel up after its front had dropped a metre),
## and the stumps on the pivot side give if the lean loads them past their strength, so the pivot drops
## toward the ground. The hinge stump's own load is what is left of the mass's weight and turning when the contacts'
## share is taken off: past its strength it crushes too; pulling down (the base's far edge has landed and the mass now
## turns about that toe, lifting off its stumps) it lets go, as a column cannot hold a building down.
func _topple_press(c: Dictionary, st: PhysicsDirectBodyState3D, dt: float) -> void:
	var body_m: float = PhysicsServer3D.body_get_param(c.body, PhysicsServer3D.BODY_PARAM_MASS)
	var per_n: float = c.mass / maxf(body_m * 9.8 * dt, 1e-6)   # tonnes carried per unit of contact impulse
	var load := {}
	var up := 0.0
	var toe := false
	var pivot_w: Vector3 = st.transform * (c.pivot_local as Vector3)
	for n in st.get_contact_count():
		var imp := st.get_contact_impulse(n)
		var tonnes := imp.length() * per_n
		up += maxf(imp.y, 0.0) * per_n
		var other: RID = st.get_contact_collider(n)
		var j: int = rid_to_piece.get(other, -1)
		if j >= 0 and alive[j]:
			load[j] = load.get(j, 0.0) + tonnes
		elif j < 0 and tonnes > 0.02 * c.mass and (st.get_contact_local_position(n) - pivot_w).dot(c.out) > 1.0:
			toe = true
	for j in load:
		var q := pieces[j]
		var cap: float = solver.crush_of[solver.mat[j]] * q.size.x * q.size.z * solver._strength(j)
		if q.mat == "glass" or interior[j]:
			cap = minf(cap, solver.crush_of[solver.mat[j]] * minf(q.size.x, q.size.z) * maxf(q.size.x, q.size.z))
		if load[j] > cap:
			stats.crushed += 1
			if moving[j]:
				# Already loose (the upper lengths of a column whose foot a charge took out, knocked free but still
				# standing in its place): crushed to rubble under the mass instead of propping it up as a solid post.
				destroy(j, Vector3(0, -1, 0), 0.6)
			else:
				free_piece(j, Vector3(0, -1, 0))
		elif load[j] > 0.5 * cap and not moving[j]:
			_hurt(j, 0.5 * (load[j] / cap - 0.5))
	if not c.joint.is_valid():
		return
	# The hinge's share: the mass's weight and the force its turning takes (from how its motion changed this step), less
	# what the contacts carry.
	var acc: Vector3 = (st.linear_velocity - (c.get("last_v", st.linear_velocity) as Vector3)) / maxf(dt, 1e-6)
	var hinge: float = c.mass * (acc.y + 9.8) / 9.8 - up
	c.hinge_load = lerpf(c.get("hinge_load", 0.0), hinge, 0.3)
	var sp: int = c.stump_piece
	# The first steps, before the contacts beside it have taken up their share, say nothing of the hinge's own load.
	# The row of stumps carries it together; past their joint strength, the one it is pinned to gives first.
	if c.age > 0.1 and sp >= 0 and _still(sp):
		var cap := 0.0
		for j in c.get("hinge_row", PackedInt32Array([sp])):
			if _still(j):
				var q := pieces[j]
				cap += solver.crush_of[solver.mat[j]] * q.size.x * q.size.z * solver._strength(j)
		if c.hinge_load > cap:
			if solver.debug_tip:
				print("topple hinge row crushed: load %.0f t, row %d pieces hold %.0f t" % [c.hinge_load, c.hinge_row.size(), cap])
			stats.crushed += 1
			free_piece(sp, Vector3(0, -1, 0))
	if toe and c.hinge_load < 0.0:
		c.toe = true


## One step of a toppling mass: lets go of the hinge when it is time, and splits the mass at a storey joint bent past
## its strength. Returns true if the mass has been broken up altogether this step.
func _step_topple(k: int, c: Dictionary, st: PhysicsDirectBodyState3D, dt: float) -> bool:
	var up := st.transform.basis.y
	var out: Vector3 = c.out
	var lean := atan2(up.dot(out), up.y)
	if c.joint.is_valid():
		var sp: int = c.stump_piece
		if lean > TOPPLE_RELEASE or c.age > TOPPLE_MAX_TIME or sp < 0 or not _still(sp) or c.get("toe", false):
			if solver.debug_tip:
				print("topple hinge let go at %.2f s: lean %.1f deg, stump %s, toe %s, hinge load %.0f t of %.0f t" % [c.age, rad_to_deg(lean), sp >= 0 and _still(sp), c.get("toe", false), c.get("hinge_load", 0.0), c.mass])
			PhysicsServer3D.free_rid(c.joint)
			c.joint = RID()
			hinge_torn.emit(st.transform * c.pivot_local)
			return false
	# Bending at each storey joint, in the mass's own frame (u along the lean, h up from the pivot): gravity, less the
	# acceleration of turning about the pivot (alpha) and the pull of the turn (omega squared).
	var w: Dictionary = c.whole
	var g := 9.8
	var ip: float = w.uu + w.hh
	var om: float = st.angular_velocity.dot(c.axis)
	var om2 := om * om
	var alpha: float = g * (w.u * cos(lean) + w.h * sin(lean)) / maxf(ip, 1e-6)
	# Off its hinge (rocking on a landed edge, sinking into crushed stumps, struck by what it falls on) the mass is no
	# longer turning about a fixed point: its turning and the motion of its centre are read from how they changed this
	# step (smoothed over a few steps, as a joint feels a blow over a few hundredths of a second, not in one step), the
	# point it was pinned at then has an acceleration of its own (ap), and what it presses on pushes back on each
	# joint's part above through the contacts (each push against the weight of the body, times the mass in tonnes).
	var free: bool = not c.joint.is_valid()
	var apu := 0.0
	var aph := 0.0
	var pushes: Array = []
	var pl0: Vector3 = c.pivot_local
	# The smoothed turning and motion are kept from the mass's first step, on its hinge too, starting from rest (as
	# the building stood), so a joint has felt the steps before when the hinge lets go. Started instead from the first
	# step off the hinge (or, for a part split off, its first step on its own, when it settles onto the part it broke
	# from), that one step's contact jolt was taken as the whole of what the joints had felt and decayed only over
	# the next third of a second: it split the next storey joint up, that part's first step split the next, and the
	# hotel came apart storey by storey into a stack of slabs that slid on at 30 degrees instead of going over.
	var a_raw := (om - float(c.get("last_om", om))) / maxf(dt, 1e-6)
	c.alpha_s = lerpf(float(c.get("alpha_s", 0.0)), a_raw, TOPPLE_SMOOTH)
	var acc_raw: Vector3 = (st.linear_velocity - (c.get("last_v", st.linear_velocity) as Vector3)) / maxf(dt, 1e-6)
	c.acc_s = (c.get("acc_s", Vector3.ZERO) as Vector3).lerp(acc_raw, TOPPLE_SMOOTH)
	if free:
		alpha = c.alpha_s
		var inv := st.transform.affine_inverse()
		var al: Vector3 = inv.basis * (c.acc_s as Vector3)
		var uc: float = w.u / maxf(w.m, 1e-6)
		var hc: float = w.h / maxf(w.m, 1e-6)
		apu = al.dot(out) - alpha * hc + om2 * uc
		aph = al.y + alpha * uc + om2 * hc
		var body_m: float = PhysicsServer3D.body_get_param(c.body, PhysicsServer3D.BODY_PARAM_MASS)
		var per: float = c.mass / maxf(body_m * dt, 1e-6)
		for n in st.get_contact_count():
			# A loose piece knocked up into the mass by the charges' blast (a column's upper length) is no load path:
			# its knock is the body's own motion, already in the turning read above, not a push on one storey joint.
			var j: int = rid_to_piece.get(st.get_contact_collider(n), -1)
			if j >= 0 and moving[j]:
				continue
			var f: Vector3 = inv.basis * st.get_contact_impulse(n) * per
			var r: Vector3 = inv * st.get_contact_local_position(n) - pl0
			pushes.append([r.dot(out), r.y, f.dot(out), f.y])
	c.last_om = om
	var worst := 1.0
	var at: Dictionary = {}
	for sec in c.secs:
		if sec.cap <= 0.0 or sec.m <= 0.0:
			continue
		var us: float = sec.mid
		var s: float = sec.s
		var mom: float = -g * cos(lean) * (sec.u - us * sec.m) + alpha * (sec.uu - us * sec.u) + om2 * (sec.uh - us * sec.h) \
			- g * sin(lean) * (sec.h - s * sec.m) + alpha * (sec.hh - s * sec.h) - om2 * (sec.uh - s * sec.u) \
			- (sec.u - us * sec.m) * aph + (sec.h - s * sec.m) * apu
		for pu in pushes:
			if pu[1] >= s:
				mom += (pu[0] - us) * pu[3] - (pu[1] - s) * pu[2]
		var ratio: float = absf(mom) / g / sec.cap
		if ratio > worst:
			worst = ratio
			at = sec
	if solver.debug_tip and c.age < 0.05:
		var best := 0.0
		for sec in c.secs:
			if sec.cap > 0.0 and sec.m > 0.0:
				var us: float = sec.mid
				var s: float = sec.s
				var mom: float = -g * cos(lean) * (sec.u - us * sec.m) + alpha * (sec.uu - us * sec.u) - g * sin(lean) * (sec.h - s * sec.m) + alpha * (sec.hh - s * sec.h)
				print("  joint %.1f m: ratio %.2f" % [s, absf(mom) / g / sec.cap])
	if at.is_empty():
		return false
	# Split: what stands on the joint and above flies on as its own section; the rest keeps turning on its hinge.
	var pl: Vector3 = c.pivot_local
	var upper := PackedInt32Array()
	var lower_m := PackedInt32Array()
	var lower_o: Array = []
	var upper_o: Array = []
	for n in c.members.size():
		var i: int = c.members[n]
		var r: Vector3 = c.offsets[n].origin - pl
		if r.y - pieces[i].size.y / 2 >= at.s - 0.16:
			upper.append(i)
			upper_o.append(c.offsets[n])
		else:
			lower_m.append(i)
			lower_o.append(c.offsets[n])
	if upper.size() < CLUSTER_MIN or lower_m.size() < CLUSTER_MIN:
		at.cap = -1.0
		return false
	if solver.debug_tip:
		print("topple split at %.2f s: lean %.1f deg, joint %.1f m up, %d of %d pieces fly on" % [c.age, rad_to_deg(lean), at.s, upper.size(), c.members.size()])
	hinge_torn.emit(st.transform * (pl + Vector3(0, at.s, 0)))
	_split_off(k, c, st, upper, upper_o, pl + Vector3(0, at.s, 0))
	PhysicsServer3D.body_clear_shapes(c.body)
	var total := 0.0
	for n in lower_m.size():
		var i: int = lower_m[n]
		total += pieces[i].mass
		if not interior[i]:
			_add_shape(c.body, i, lower_o[n])
	c.members = lower_m
	c.offsets = lower_o
	c.mass = total
	PhysicsServer3D.body_set_param(c.body, PhysicsServer3D.BODY_PARAM_MASS, clampf(total * 0.5, 2.0, 40.0))
	_topple_sections(c)
	return false


## A part breaking off a falling section: its own body, placed and moving exactly as it was.
func _split_off(k: int, c: Dictionary, st: PhysicsDirectBodyState3D, members: PackedInt32Array, offs: Array, base := Vector3.ZERO) -> void:
	var t: Transform3D = st.transform
	var total := 0.0
	var lc := Vector3.ZERO
	for n in members.size():
		total += pieces[members[n]].mass
		lc += (offs[n] as Transform3D).origin * pieces[members[n]].mass
	lc /= maxf(total, 1e-6)
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	var nk := clusters.size()
	var offsets: Array = []
	for n in members.size():
		var off := Transform3D((offs[n] as Transform3D).basis, (offs[n] as Transform3D).origin - lc)
		if not interior[members[n]]:
			_add_shape(body, members[n], off)
		offsets.append(off)
		cluster_of[members[n]] = nk
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, clampf(total * 0.5, 2.0, 40.0))
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_FRICTION, 0.8)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.02)
	PhysicsServer3D.body_set_max_contacts_reported(body, 8)
	PhysicsServer3D.body_set_space(body, space)
	var bt := t * Transform3D(Basis(), lc)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, bt)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, st.linear_velocity + st.angular_velocity.cross(bt.origin - t.origin))
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, st.angular_velocity)
	rid_to_cluster[body] = nk
	active.append(nk)
	var nc := {"body": body, "members": members, "offsets": offsets, "joint": RID(), "age": c.age, "last_speed": c.last_speed, "calm": 0.0, "mass": total, "stump": c.stump, "pivot_y": c.pivot_y}
	clusters.append(nc)
	# Broken off a toppling mass, it turns over on as a toppling mass of its own, about the joint it broke at, and its
	# own storey joints may split it again.
	if c.has("topple"):
		PhysicsServer3D.body_set_max_contacts_reported(body, TOPPLE_CONTACTS)
		nc.topple = true
		nc.stump_piece = -1
		nc.pivot_local = base - lc
		nc.out = c.out
		nc.axis = c.axis
		nc.last_v = PhysicsServer3D.body_get_state(body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		nc.last_w = st.angular_velocity
		# It carries on with what the joints have felt so far (see _step_topple), at its own centre: the parent's
		# acceleration there plus that of the turn about the parent's centre.
		var rc := bt.origin - t.origin
		var wv := st.angular_velocity
		nc.last_om = wv.dot(c.axis)
		nc.alpha_s = c.get("alpha_s", 0.0)
		nc.acc_s = (c.get("acc_s", Vector3.ZERO) as Vector3) + (c.axis as Vector3).cross(rc) * float(nc.alpha_s) + wv.cross(wv.cross(rc))
		_topple_sections(nc)


signal hinge_torn(pos: Vector3)
## Steel striking something hard (where, how fast).
signal steel_hit(pos: Vector3, vel: Vector3)
## Wood set alight by a blast.
signal ignited(index: int)
## A falling section shedding dust (where, its material, how it moves).
signal shedding(pos: Vector3, mat: String, vel: Vector3)
## A falling section hit the ground or the floor below hard (where, how heavy in tonnes, how fast in m/s).
signal landed(pos: Vector3, mass: float, speed: float)
## A loose piece hitting the ground hard (momentum, mass times speed).
signal thudded(pos: Vector3, momentum: float)
## A weakener eating away at what it sits on (about four times a second while it works), for its trickle of dust.
signal weakening_tick(pos: Vector3, mat: String)

## Breaks a cluster into its pieces, each moving as the cluster was. Broken up by a hard landing, its pieces keep only
## part of its sideways motion and spin (see SHATTER_KEEP), and count as landed rubble from the start.
func _shatter(k: int, landing := false) -> void:
	var c: Dictionary = clusters[k]
	if not c.body.is_valid():
		return
	var st := PhysicsServer3D.body_get_direct_state(c.body)
	var t: Transform3D = st.transform
	var v := st.linear_velocity
	var w := st.angular_velocity
	if landing:
		v = Vector3(v.x * SHATTER_KEEP, v.y, v.z * SHATTER_KEEP)
		w *= SHATTER_KEEP
	if c.joint.is_valid():
		PhysicsServer3D.free_rid(c.joint)
	for n in c.members.size():
		var i: int = c.members[n]
		cluster_of[i] = -1
		if not alive[i]:
			continue
		var pt: Transform3D = t * c.offsets[n]
		if interior[i]:
			# The insides of a section breaking up go to dust where they are, rather than becoming bodies.
			moving[i] = 0
			stats.freed -= 1
			destroy(i, v * 0.5, 0.4, pt)
			continue
		var b := bodies[i]
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, pt)
		PhysicsServer3D.body_set_space(b, space)
		moving[i] = 0
		free_piece(i, v + w.cross(pt.origin - t.origin), w, pt.origin)
		if landing:
			landed_on[i] = 1
		stats.freed -= 1
	_unlink(k)
	rid_to_cluster.erase(c.body)
	PhysicsServer3D.free_rid(c.body)
	c.body = RID()
	c.joint = RID()


## Smooth motion on screens faster than the physics: moving bodies are drawn between where they were at the last
## two physics steps (Godot's interpolation fraction), so at 144 Hz a falling piece glides instead of stepping 60
## times a second. Their places are read from Jolt once per physics step that has happened, not every frame.
var _xf := {}                      # body -> [previous transform, latest transform, sleeping]
var _xf_step := -1
var _refresh := false
var _frac := 1.0

func _smooth(b: RID) -> Transform3D:
	var e: Array = _xf.get(b, [])
	if _refresh or e.is_empty():
		var t: Transform3D = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM)
		if e.is_empty():
			e = [t, t, false]
			_xf[b] = e
		else:
			e[0] = e[1]
			e[1] = t
	if _frac >= 0.999:
		return e[1]
	return (e[0] as Transform3D).interpolate_with(e[1], _frac)


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_draw(dt)
	Perf.add("pieces.draw", Time.get_ticks_usec() - t0)


func _frame_draw(dt: float) -> void:
	var step := Engine.get_physics_frames()
	_refresh = step != _xf_step
	_xf_step = step
	_frac = Engine.get_physics_interpolation_fraction()
	if _refresh and _xf.size() > moving_list.size() + active.size() * 2 + 256:
		_xf.clear()          # bodies that stopped moving or went
	for k in active:
		var c: Dictionary = clusters[k]
		if not c.body.is_valid():
			continue
		var t: Transform3D = _smooth(c.body)
		for n in c.members.size():
			var i: int = c.members[n]
			var pt: Transform3D = t * c.offsets[n]
			var mm: MultiMesh = slot_mm[i]
			mm.set_instance_transform(slot_i[i], Transform3D(pt.basis * pieces[i].look(), pt.origin))
	if live != null:
		live.draw()
	_draw_sag(dt)
	if not _darkening.is_empty():
		_step_dark(dt)
	# Kept in a new list rather than erased one by one: a whole storey's insides can break in one step.
	if not shrinking.is_empty():
		var still_shrinking: Array = []
		for e in shrinking:
			e[1] += dt
			var k: float = 1.0 - clampf(e[1] / 0.25, 0.0, 1.0)
			var i: int = e[0]
			var t: Transform3D = e[2]
			var mm: MultiMesh = slot_mm[i]
			mm.set_instance_transform(slot_i[i], Transform3D(t.basis * pieces[i].look() * maxf(k, 0.0001), t.origin))
			if k > 0.0:
				still_shrinking.append(e)
		shrinking = still_shrinking
	# The drawing follows the moving pieces (sleeping ones keep their last place).
	for i in moving_list:
		if not alive[i]:
			continue
		var b := bodies[i]
		var e: Array = _xf.get(b, [])
		if _refresh:
			var sleeping: bool = PhysicsServer3D.body_get_state(b, PhysicsServer3D.BODY_STATE_SLEEPING)
			if sleeping and not e.is_empty() and e[2]:
				continue
			_draw_piece(i, _smooth(b))
			_xf[b][2] = sleeping
		elif e.is_empty() or not e[2]:
			_draw_piece(i, _smooth(b))


## Lights going out: a lit window or a light fixture whose circuit has lost power flickers for a moment and goes dark.
var _darkening: Array = []         # [piece, seconds until it goes dark, glow]

## How brightly a window or fixture glows now (0 dark).
func glow_of(i: int) -> float:
	return (slot_mm[i] as MultiMesh).get_instance_custom_data(slot_i[i]).a

## Sets a window's or fixture's glow at once (the wiring does this as the block is built).
func set_glow(i: int, glow: float) -> void:
	var p := pieces[i]
	(slot_mm[i] as MultiMesh).set_instance_custom_data(slot_i[i], Color(p.pos.x, p.pos.y, p.pos.z, glow))

## Puts a window or fixture out, after a flicker of up to `within` seconds.
func dim(i: int, within := 0.6) -> void:
	if alive[i]:
		_darkening.append([i, randf_range(0.05, within), 0.0])


func _step_dark(dt: float) -> void:
	for e in _darkening.duplicate():
		e[1] -= dt
		var i: int = e[0]
		var p := pieces[i]
		var mm: MultiMesh = slot_mm[i]
		var glow := 0.0
		if e[1] > 0.0 and randf() < 0.3:
			glow = randf_range(0.2, 1.0)     # flickering as it fails
		mm.set_instance_custom_data(slot_i[i], Color(p.pos.x, p.pos.y, p.pos.z, glow))
		if e[1] <= 0.0:
			_darkening.erase(e)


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
		if not p.bearing or absf(p.pos.y - p.size.y / 2) > 0.05:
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


## Rigid bodies still awake (pieces and falling sections), for the frame timer.
func awake_count() -> int:
	var n := 0
	for k in active:
		if clusters[k].body.is_valid():
			n += 1
	for i in moving_list:
		if alive[i] and moving[i] and not PhysicsServer3D.body_get_state(bodies[i], PhysicsServer3D.BODY_STATE_SLEEPING):
			n += 1
	return n


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
	for i in twins.keys():
		_unyield(i)
	for l in links:
		PhysicsServer3D.free_rid(l[0])
	links.clear()
	for c in clusters:
		if c.joint.is_valid():
			PhysicsServer3D.free_rid(c.joint)
		if c.body.is_valid():
			PhysicsServer3D.free_rid(c.body)
	if live != null:
		live.free_all()
	for b in bodies:
		if b.is_valid():
			PhysicsServer3D.free_rid(b)
	for s in shapes.values():
		PhysicsServer3D.free_rid(s)
