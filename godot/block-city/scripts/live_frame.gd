class_name LiveFrame
extends RefCounted
## Live structures: every building is one physical structure in Jolt the whole time, not a still model that turns into
## loose sections once the structural check gives up on it.
##
## Each building is cut into blocks, a storey high and about 4 m across (its pieces in a cell, as PieceWorld cuts a
## falling run into sections), and each block is one rigid body made of its pieces' boxes. Blocks that touch are held
## to each other by locked joints, and the blocks standing on the ground to the ground, so the building stands, sleeps
## and costs nothing until something happens to it. Then it moves as what it is: a frame of floors and walls that can
## lean, rock on what is left under it, and go over as a whole.
##
## Jolt tells nothing of the force in a joint (and its springs blow up at a building's stiffness), so the joints'
## loads are worked out here, as a statics check of the moving structure: every block's weight and the force its own
## acceleration takes (d'Alembert: m (g - a)), plus what other bodies press on it, summed over everything above each
## storey and carried by the contacts that cross it. Those contacts are the building's own: a column standing on the
## floor below, a beam on its seat, a wall on its footing, each holding as much as its materials and its connection
## (Members.JOINTS) hold. Spread over them as a bolt group spreads a moment (a couple pressing one side and pulling the
## other, the shear evenly, a twist by distance), each one presses, pulls, slides and bends. A contact pressed past
## its strength crushes (the column breaks and what it held drops onto what is below), one pulled or slid past it
## tears, and one asked to bend when the cut has nothing left to make a couple with (the last row of columns along the
## side of a cut) yields: a plastic hinge. A pair of blocks whose contacts are all torn lets go of each other; one whose
## contacts have all yielded turns on a hinge about the bending's axis, and tears off once bent too far. A block held
## by nothing any more is handed to PieceWorld as a falling section, which breaks up where it lands as any section does.
##
## A block that has not moved from where it was built stays in the structural check (classic or frame), so the check
## still finds a beam overloaded or a slab cut loose and drops those pieces out of their block. A block that has moved
## (leaning, hinged, falling) is left to the physics and this check.

## Cell size: the same 4 m across and 3.6 m high that PieceWorld cuts falling runs into.
const CELL := 4.0
const STOREY := 3.6
## A cell with fewer structural pieces than this goes into the block of a cell beside, under or over it that it touches.
const MIN_PIECES := 6
## A building is live only with at least this many bearing pieces (a lamp post or a bus shelter is not a frame).
const MIN_BEARING := 8
## Physics steps between load checks while a building moves (the check costs a fraction of a millisecond).
const CHECK_EVERY := 2
## A block counts as moved, and leaves the structural check, past this far (m) or this much turn (radians) from its
## built place.
const MOVED_DIST := 0.25
const MOVED_TURN := 0.03
## Radians a hinged pair of blocks turns past its rest before the hinge tears off.
const HINGE_BREAK := 0.45
## How much of each check's new acceleration is taken (the rest carried over): Jolt's locked joints chatter a little
## from step to step, and a contact feels the jolt over a few hundredths of a second, not one step.
const ACC_SMOOTH := 0.5
## Block masses for Jolt (tonnes are used as they are; this only keeps tiny and huge blocks within reach of each other).
const MASS_MIN := 5.0
const MASS_MAX := 900.0
## The ground's grip on a footing that is not tied down: friction times what presses on it.
const GROUND_FRICTION := 0.6
## A cut whose contacts lie within this (m, root mean square) of a line can't make a couple across it: its bending is
## held by the contacts' own bending.
const COUPLE_MIN := 0.5
## At most this many contacts crushed per check (each takes a piece out): the next check sees what that changed.
const CRUSH_PER_CHECK := 8
## Strength kept in reserve over the static checks' figures (as FrameSolver.RESERVE): a building that stands as built
## stands here too.
const RESERVE := 1.15
## A block struck (or landing) with a force past this many times its own weight is crushed where it is struck: the piece
## of it nearest the contact breaks. At most LAND_CRUSH_PER_CHECK pieces a check, for the whole building.
const LAND_CRUSH := 4.0
const LAND_CRUSH_PER_CHECK := 6
## A loose piece a structure presses on is crushed past this much of what its smallest face holds.
const PROP_CRUSH := 0.25
const G := 9.8

var pw: Node                       ## the PieceWorld
var block_of := PackedInt32Array()     ## piece -> its block, or -1
var blocks: Array = []
var joints: Array = []
var rid_block := {}                ## block body -> block index
var anchor := RID()                ## a still body standing for the ground
## Every contact that crosses between two blocks, or between a block and the ground (b -1): flat arrays.
var el_i := PackedInt32Array()
var el_j := PackedInt32Array()     ## the other piece, or -1 for the ground
var el_joint := PackedInt32Array()
var el_pos := PackedVector3Array() ## where it is, as built
var el_kind := PackedByteArray()   ## 0 resting (i below j), 1 side by side, 2 on the ground
var el_c := PackedFloat32Array()   ## what it holds (tonnes-force): pressing, pulling, sliding, bending (t m)
var el_t := PackedFloat32Array()
var el_s := PackedFloat32Array()
var el_m := PackedFloat32Array()
var el_state := PackedByteArray()  ## 0 whole, 1 yielded (turns freely), 2 torn
## The storeys (cell levels) of the blocks below and above a resting contact: it crosses the cuts between them. A foot
## on the ground: -1 and its block's.
var el_la := PackedInt32Array()
var el_lb := PackedInt32Array()
var el_of_key := {}                ## smaller piece * 1000003 + larger -> contact
var _torn_seen := 0
var hinge_axis := {}               ## structure -> the line its hinges turn about (the first one's)
var _step := 0
var _last_t := 0.0
var _hot := []     ## blocks awake at the last check: their contacts are gathered every step in between
var stats := {"blocks": 0, "joints": 0, "contacts": 0, "awake": 0, "torn": 0, "yielded": 0, "crushed": 0,
	"hinged": 0, "let_go": 0, "handed": 0, "landed": 0, "props": 0, "check_ms": 0.0, "check_ms_peak": 0.0}
var debug := OS.get_environment("LIVE_DEBUG") != ""
var land_debug := OS.get_environment("LAND_DEBUG") != ""


## Cuts every building into blocks and joins them (call once PieceWorld has its pieces, bodies and first check).
func build(world: Node) -> void:
	pw = world
	var n: int = pw.pieces.size()
	block_of.resize(n)
	block_of.fill(-1)
	anchor = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(anchor, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_space(anchor, pw.space)
	for k in pw.structures.size():
		var r: Array = pw.ranges[k]
		var bearing := 0
		for i in range(r[0], r[0] + r[1]):
			if pw.pieces[i].bearing and pw._still(i):
				bearing += 1
		if bearing >= MIN_BEARING:
			_build_structure(k, r[0], r[0] + r[1])
	_make_joints()
	for b in blocks.size():
		PhysicsServer3D.body_set_state(blocks[b].body, PhysicsServer3D.BODY_STATE_SLEEPING, true)
	stats.blocks = blocks.size()
	stats.joints = joints.size()
	stats.contacts = el_i.size()
	_torn_seen = pw.torn.size()


func _cell(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / CELL), floori(p.y / STOREY), floori(p.z / CELL))


func _build_structure(k: int, first: int, last: int) -> void:
	var cells := {}
	var cell_of := {}
	var solid_count := {}
	for i in range(first, last):
		if not pw._still(i) or pw.pieces[i].bolted:
			continue
		var c := _cell(pw.pieces[i].pos)
		if not cells.has(c):
			cells[c] = PackedInt32Array()
			solid_count[c] = 0
		cells[c].append(i)
		cell_of[i] = c
		if _solid(i):
			solid_count[c] += 1
	# Small cells go into a joined neighbour's (a parapet's end, a roof tank, a beam's tail).
	for round in 3:
		for c in cells.keys():
			if not cells.has(c) or solid_count[c] >= MIN_PIECES:
				continue
			var into: Variant = null
			for i in cells[c]:
				for j in pw.pieces[i].neighbours:
					if cell_of.has(j) and cell_of[j] != c and cells.has(cell_of[j]) and solid_count[cell_of[j]] > 0:
						into = cell_of[j]
						break
				if into != null:
					break
			if into == null:
				continue
			var dest: PackedInt32Array = cells[into]
			dest.append_array(cells[c])
			cells[into] = dest
			solid_count[into] += solid_count[c]
			for i in cells[c]:
				cell_of[i] = into
			cells.erase(c)
	for c in cells:
		if solid_count[c] == 0:
			continue
		_make_block(k, c, cells[c])


## Whether piece i has a shape in its block's body (the insides and the glass ride along drawn, with no shape).
func _solid(i: int) -> bool:
	return not pw.interior[i] and pw.pieces[i].mat != "glass"


func _make_block(k: int, cell: Vector3i, members: PackedInt32Array) -> void:
	var total := 0.0
	var com := Vector3.ZERO
	for i in members:
		total += pw.pieces[i].mass
		com += pw.pieces[i].pos * pw.pieces[i].mass
	com /= maxf(total, 1e-6)
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_RIGID)
	var b := blocks.size()
	var off := {}
	for i in members:
		off[i] = pw.pieces[i].pos - com
		block_of[i] = b
		PhysicsServer3D.body_set_space(pw.bodies[i], RID())
	var blk := {"body": body, "members": members, "off": off, "com0": com, "level": cell.y, "cell": cell, "owner": k,
		"mass": total, "moved": false, "gone": false, "joints": [], "v": Vector3.ZERO, "w": Vector3.ZERO,
		"a": Vector3.ZERO, "seen": false, "acc": {}, "acc_t": 0.0, "hits": [], "props": []}
	blocks.append(blk)
	_reshape(b)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_FRICTION, 0.8)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.05)
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.0)
	PhysicsServer3D.body_set_max_contacts_reported(body, 16)
	PhysicsServer3D.body_set_space(body, pw.space)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), com))
	rid_block[body] = b


## Gives a block's body the shapes of the solid pieces it has left, and their mass.
func _reshape(b: int) -> void:
	var blk: Dictionary = blocks[b]
	var body: RID = blk.body
	PhysicsServer3D.body_clear_shapes(body)
	var m := 0.0
	for i in blk.members:
		m += pw.pieces[i].mass
		if _solid(i):
			PhysicsServer3D.body_add_shape(body, pw._shape_for(pw.pieces[i].size), Transform3D(Basis(), blk.off[i]))
	blk.mass = m
	PhysicsServer3D.body_set_param(body, PhysicsServer3D.BODY_PARAM_MASS, clampf(m, MASS_MIN, MASS_MAX))


## The joints: every pair of blocks whose pieces touch, and every block with pieces standing on the ground, held by a
## locked joint at the middle of the contacts between them.
func _make_joints() -> void:
	var sv: StructureSolver = pw.solver
	var pair := {}
	for i in block_of.size():
		var a := block_of[i]
		if a < 0 or not sv.holds[i] or sv.inner[i]:
			continue
		if sv.grounded[i] and pw.pieces[i].pos.y - pw.pieces[i].size.y / 2 < 0.3:
			_add_el(i, -1, a, -1, pair)
		for e in range(sv.nb_start[i], sv.nb_start[i + 1]):
			var j: int = sv.nb[e]
			if j <= i or block_of[j] < 0 or block_of[j] == a or not sv.holds[j] or sv.inner[j]:
				continue
			if pw.torn.has(mini(i, j) * 1000003 + maxi(i, j)):
				continue
			_add_el(i, j, a, block_of[j], pair, sv.jt[e])
	el_la.resize(el_i.size())
	el_lb.resize(el_i.size())
	for e in el_i.size():
		var bi := block_of[el_i[e]]
		if el_j[e] < 0:
			el_la[e] = -1
			el_lb[e] = blocks[bi].level
			continue
		var bj := block_of[el_j[e]]
		var lo := bi if pw.pieces[el_i[e]].pos.y < pw.pieces[el_j[e]].pos.y else bj
		var hi := bj if lo == bi else bi
		el_la[e] = blocks[lo].level
		el_lb[e] = blocks[hi].level
	for key in pair:
		var jn: Dictionary = joints[pair[key]]
		var at := Vector3.ZERO
		for e in jn.els:
			at += el_pos[e]
		at /= jn.els.size()
		jn.at = at
		jn.rid = _lock(jn.a, jn.b, at)
		blocks[jn.a].joints.append(pair[key])
		if jn.b >= 0:
			blocks[jn.b].joints.append(pair[key])


func _add_el(i: int, j: int, a: int, b: int, pair: Dictionary, jt := 0) -> void:
	var sv: StructureSolver = pw.solver
	var key := Vector2i(mini(a, b), maxi(a, b)) if b >= 0 else Vector2i(a, -1)
	if not pair.has(key):
		pair[key] = joints.size()
		joints.append({"a": key.x, "b": key.y, "els": PackedInt32Array(), "rid": RID(), "mode": 0, "at": Vector3.ZERO,
			"axis": Vector3.ZERO, "rest": Quaternion()})
	var jn: int = pair[key]
	var e := el_i.size()
	joints[jn].els.append(e)
	el_i.append(i)
	el_j.append(j)
	el_joint.append(jn)
	el_state.append(0)
	var pi: Structure.Piece = pw.pieces[i]
	var mi: String = pi.mat
	var si: Dictionary = StructureSolver.STRENGTH[mi]
	var str_i := _strength(i)
	if j < 0:
		# On the ground: the piece's foot. It presses as hard as its material takes; pulls only if tied down (a base
		# plate, a footing cast with it), and slides as the ground's grip allows.
		var area := pi.size.x * pi.size.z
		el_pos.append(pi.pos - Vector3(0, pi.size.y / 2, 0))
		el_kind.append(2)
		el_c.append(si.crush * area * str_i * RESERVE)
		var pull: float = FrameSolver.STIFF[mi].tension if FrameSolver.STIFF.has(mi) else 0.0
		el_t.append(pull * area * str_i * RESERVE * (1.0 if pi.anchored else 0.0))
		el_s.append(maxf(si.shear * area * 0.5, pi.mass * GROUND_FRICTION) * str_i * RESERVE)
		el_m.append(si.bend * area * minf(pi.size.x, pi.size.z) / 6.0 * sv.bend_k[i] * str_i * RESERVE)
		return
	var pj: Structure.Piece = pw.pieces[j]
	var mj: String = pj.mat
	var sj: Dictionary = StructureSolver.STRENGTH[mj]
	var str_j := _strength(j)
	var area: float = sv._face_area(i, j)
	var mid: Vector3 = sv._joint_mid(i, j)
	el_pos.append(mid)
	var lo := i if pi.pos.y < pj.pos.y else j
	var hi := j if lo == i else i
	var resting := absf((pw.pieces[lo].pos.y + pw.pieces[lo].size.y / 2) - (pw.pieces[hi].pos.y - pw.pieces[hi].size.y / 2)) < 0.06
	el_kind.append(0 if resting else 1)
	var k := minf(str_i, str_j) * RESERVE
	el_c.append(minf(si.crush, sj.crush) * area * k)
	var jname: String = Members.JOINT_NAMES[jt] if jt < Members.JOINT_NAMES.size() else "contact"
	var jd: Dictionary = Members.JOINTS[jname]
	var tie: float = minf(sv.tie[i], sv.tie[j])
	var pull: float = jd.tension
	if pull < 0.0:
		# Continuous material (concrete cast together, a column running through): it pulls as the weaker material does.
		var ti: float = FrameSolver.STIFF[mi].tension if FrameSolver.STIFF.has(mi) else 0.0
		var tj: float = FrameSolver.STIFF[mj].tension if FrameSolver.STIFF.has(mj) else 0.0
		pull = minf(ti, tj)
	if jname == "mortar":
		pull = FrameSolver.MORTAR_BOND
	el_t.append(pull * area * k * tie)
	var shear: float = jd.shear
	if shear < 0.0:
		shear = minf(si.shear, sj.shear)
	el_s.append(shear * area * k * tie)
	var e3: Vector3 = sv._overlap(i, j)
	var depth := minf(maxf(e3.x, e3.z), maxf(e3.y, minf(e3.x, e3.z)))
	var moment: float = clampf(float(jd.moment), 0.0, 1.0)
	el_m.append(minf(si.bend * sv.bend_k[i], sj.bend * sv.bend_k[j]) * area * maxf(depth, 0.05) / 6.0 * moment * k)
	el_of_key[mini(i, j) * 1000003 + maxi(i, j)] = e


func _strength(i: int) -> float:
	var sv: StructureSolver = pw.solver
	return sv._strength(i) if pw.damage.size() > i and pw.damage[i] > 0.0 else 1.0


func _lock(a: int, b: int, at: Vector3) -> RID:
	var ba: Dictionary = blocks[a]
	var body_b: RID = blocks[b].body if b >= 0 else anchor
	var tb: Transform3D = PhysicsServer3D.body_get_state(body_b, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var ta: Transform3D = PhysicsServer3D.body_get_state(ba.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var j := PhysicsServer3D.joint_create()
	PhysicsServer3D.joint_make_generic_6dof(j, ba.body, ta.affine_inverse() * Transform3D(Basis(), at), body_b,
		tb.affine_inverse() * Transform3D(Basis(), at))
	for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
		PhysicsServer3D.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, true)
		PhysicsServer3D.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, true)
		for p in [PhysicsServer3D.G6DOF_JOINT_LINEAR_LOWER_LIMIT, PhysicsServer3D.G6DOF_JOINT_LINEAR_UPPER_LIMIT,
				PhysicsServer3D.G6DOF_JOINT_ANGULAR_LOWER_LIMIT, PhysicsServer3D.G6DOF_JOINT_ANGULAR_UPPER_LIMIT]:
			PhysicsServer3D.generic_6dof_joint_set_param(j, ax, p, 0.0)
	PhysicsServer3D.joint_disable_collisions_between_bodies(j, true)
	return j


## A hinge in place of a pair's locked joint: about `axis` (world) through `at` (world, now).
func _hinge(jn: int, at: Vector3, axis: Vector3) -> void:
	var jd: Dictionary = joints[jn]
	if jd.rid.is_valid():
		PhysicsServer3D.free_rid(jd.rid)
	var ba: Dictionary = blocks[jd.a]
	var body_b: RID = blocks[jd.b].body if jd.b >= 0 else anchor
	var ta: Transform3D = PhysicsServer3D.body_get_state(ba.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var tb: Transform3D = PhysicsServer3D.body_get_state(body_b, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var ax := axis.normalized()
	var up := Vector3.UP if absf(ax.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var basis := Basis(up.cross(ax).normalized(), up, ax).orthonormalized()
	basis = Basis(basis.y.cross(ax).normalized(), basis.y, ax)
	var frame := Transform3D(basis, at)
	var j := PhysicsServer3D.joint_create()
	PhysicsServer3D.joint_make_hinge(j, ba.body, ta.affine_inverse() * frame, body_b, tb.affine_inverse() * frame)
	PhysicsServer3D.joint_disable_collisions_between_bodies(j, true)
	jd.rid = j
	jd.mode = 1
	jd.axis = ax
	jd.rest = ta.basis.get_rotation_quaternion().inverse() * tb.basis.get_rotation_quaternion()
	stats.hinged += 1
	if debug:
		print("live: blocks %d-%d hinge about %s at %s" % [jd.a, jd.b, ax, at])


func _let_go(jn: int) -> void:
	var jd: Dictionary = joints[jn]
	if jd.mode == 2:
		return
	if jd.rid.is_valid():
		PhysicsServer3D.free_rid(jd.rid)
	jd.rid = RID()
	jd.mode = 2
	_groups_dirty = true
	stats.let_go += 1
	for e in jd.els:
		if el_state[e] != 2:
			el_state[e] = 2
			_tear_piece_contact(e)
	_wake(jd.a)
	if jd.b >= 0:
		_wake(jd.b)
	if debug:
		print("live: blocks %d-%d let go" % [jd.a, jd.b])


## A torn contact between two pieces is torn for the structural check too.
func _tear_piece_contact(e: int) -> void:
	var j := el_j[e]
	if j < 0:
		return
	var i := el_i[e]
	pw.torn[mini(i, j) * 1000003 + maxi(i, j)] = true
	_torn_seen = pw.torn.size()


func _wake(b: int) -> void:
	if b >= 0 and not blocks[b].gone:
		PhysicsServer3D.body_set_state(blocks[b].body, PhysicsServer3D.BODY_STATE_SLEEPING, false)


## Where piece i is now (its block's place times where it sits in it).
func xform(i: int) -> Transform3D:
	var blk: Dictionary = blocks[block_of[i]]
	if not blk.moved:
		return Transform3D(Basis(), pw.pieces[i].pos)
	var t: Transform3D = PhysicsServer3D.body_get_state(blk.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	return t * Transform3D(Basis(), blk.off[i])


## Whether piece i rides in a structure that has moved: any block joined to its block (out of the structural check,
## all of it: the check can't see what holds a still storey up when the storey under it is leaning, and would drop the
## lot as having no way down).
func moved(i: int) -> bool:
	var b := block_of[i]
	if b < 0:
		return false
	if _groups_dirty:
		_label_groups()
	return group_moved.get(group_of[b], false)


var group_of := PackedInt32Array()
var group_moved := {}
var _groups_dirty := true

func _label_groups() -> void:
	_groups_dirty = false
	group_of.resize(blocks.size())
	group_of.fill(-1)
	group_moved.clear()
	var seen := {}
	var g := 0
	for b in blocks.size():
		if seen.has(b) or blocks[b].gone:
			continue
		var list := _group(b, seen)
		var m := false
		for x in list:
			group_of[x] = g
			m = m or blocks[x].moved
		group_moved[g] = m
		g += 1


## The member of the block with this body nearest a point (for knocks and blasts that strike a block), or -1.
func piece_at(rid: RID, at: Vector3) -> int:
	var b: int = rid_block.get(rid, -1)
	if b < 0:
		return -1
	var blk: Dictionary = blocks[b]
	var t: Transform3D = PhysicsServer3D.body_get_state(blk.body, PhysicsServer3D.BODY_STATE_TRANSFORM) if blk.moved \
		else Transform3D(Basis(), blk.com0)
	var local := t.affine_inverse() * at
	var best := -1
	var near := INF
	for i in blk.members:
		if not _solid(i):
			continue
		var q: Vector3 = ((local - blk.off[i]).abs() - pw.pieces[i].size / 2).max(Vector3.ZERO)
		var d := q.length_squared()
		if d < near:
			near = d
			best = i
	return best


## Takes piece i out of its block (it has been destroyed, or comes loose as a piece of its own). With `free_body` its
## own body goes back into the world where it is now, for PieceWorld to set moving.
func detach(i: int, free_body: bool) -> void:
	var b := block_of[i]
	if b < 0:
		return
	var blk: Dictionary = blocks[b]
	var t := xform(i)
	block_of[i] = -1
	var list: PackedInt32Array = blk.members
	var at := list.find(i)
	if at >= 0:
		list.remove_at(at)
	blk.members = list
	blk.off.erase(i)
	if free_body:
		PhysicsServer3D.body_set_state(pw.bodies[i], PhysicsServer3D.BODY_STATE_TRANSFORM, t)
		PhysicsServer3D.body_set_space(pw.bodies[i], pw.space)
	# Its contacts with other blocks go with it.
	var touched := {}
	for jn in blk.joints:
		var jd: Dictionary = joints[jn]
		if jd.mode == 2:
			continue
		for e in jd.els:
			if el_state[e] != 2 and (el_i[e] == i or el_j[e] == i):
				el_state[e] = 2
				touched[jn] = true
	for jn in touched:
		_review_joint(jn)
	if blk.gone:
		return
	var solid := 0
	for m in blk.members:
		if _solid(m):
			solid += 1
	if solid == 0:
		_remove_block(b)
		return
	_reshape(b)
	_wake(b)


## Takes many pieces out of their blocks at once (a run the structural check lets go, falling as sections): each
## block is reshaped once.
func detach_many(list: PackedInt32Array) -> void:
	var by_block := {}
	for i in list:
		var b := block_of[i]
		if b >= 0:
			if not by_block.has(b):
				by_block[b] = PackedInt32Array()
			by_block[b].append(i)
	for b in by_block:
		var blk: Dictionary = blocks[b]
		var out: PackedInt32Array = by_block[b]
		var gone := {}
		for i in out:
			gone[i] = true
			block_of[i] = -1
			blk.off.erase(i)
		var keep := PackedInt32Array()
		for i in blk.members:
			if not gone.has(i):
				keep.append(i)
		blk.members = keep
		var touched := {}
		for jn in blk.joints:
			var jd: Dictionary = joints[jn]
			if jd.mode == 2:
				continue
			for e in jd.els:
				if el_state[e] != 2 and (gone.has(el_i[e]) or gone.has(el_j[e])):
					el_state[e] = 2
					touched[jn] = true
		var solid := 0
		for m in keep:
			if _solid(m):
				solid += 1
		if solid == 0:
			_remove_block(b)
			continue
		for jn in touched:
			_review_joint(jn)
		if not blocks[b].gone:
			_reshape(b)
			_wake(b)


## A pair of blocks after some of their contacts went: let go when none is left; a hinge when all that are left have
## yielded.
func _review_joint(jn: int, axis := Vector3.ZERO, at := Vector3.INF) -> void:
	var jd: Dictionary = joints[jn]
	if jd.mode == 2:
		return
	var whole := 0
	var yielded := 0
	for e in jd.els:
		if el_state[e] == 0:
			whole += 1
		elif el_state[e] == 1:
			yielded += 1
	if whole + yielded == 0:
		_let_go(jn)
		_check_held(jd.a)
		if jd.b >= 0:
			_check_held(jd.b)
	elif whole == 0 and jd.mode == 0 and axis != Vector3.ZERO:
		_hinge(jn, at if at != Vector3.INF else _joint_now(jn), axis)


## Where a pair's contacts are now (the middle of those not torn), in the world.
func _joint_now(jn: int) -> Vector3:
	var jd: Dictionary = joints[jn]
	var s := Vector3.ZERO
	var c := 0
	for e in jd.els:
		if el_state[e] != 2:
			s += _el_now(e, jd.a)
			c += 1
	return s / c if c > 0 else jd.at


func _el_now(e: int, b: int) -> Vector3:
	var blk: Dictionary = blocks[b]
	if not blk.moved:
		return el_pos[e]
	var t: Transform3D = PhysicsServer3D.body_get_state(blk.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	return t * (el_pos[e] - blk.com0)


## A block held by nothing any more falls as a section of its own.
func _check_held(b: int) -> void:
	if b < 0 or blocks[b].gone:
		return
	for jn in blocks[b].joints:
		if joints[jn].mode != 2:
			return
	_hand_over(b)


func _hand_over(b: int) -> void:
	var blk: Dictionary = blocks[b]
	if blk.gone:
		return
	var solid := 0
	for i in blk.members:
		if _solid(i) and pw.alive[i]:
			solid += 1
	if solid == 0:
		_remove_block(b)     # nothing left of it to fall
		return
	blk.gone = true
	_groups_dirty = true
	rid_block.erase(blk.body)
	var t: Transform3D = PhysicsServer3D.body_get_state(blk.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var members: PackedInt32Array = blk.members
	var offsets: Array = []
	for i in members:
		offsets.append(Transform3D(Basis(), blk.off[i]))
		block_of[i] = -1
	stats.handed += 1
	if not blk.moved:
		t = Transform3D(Basis(), blk.com0)
	pw._adopt_section(blk.body, members, offsets, blk.mass)


func _remove_block(b: int) -> void:
	var blk: Dictionary = blocks[b]
	if blk.gone:
		return
	blk.gone = true
	_groups_dirty = true
	for jn in blk.joints:
		var jd: Dictionary = joints[jn]
		if jd.mode != 2:
			if jd.rid.is_valid():
				PhysicsServer3D.free_rid(jd.rid)
			jd.rid = RID()
			jd.mode = 2
			var other: int = jd.b if jd.a == b else jd.a
			_wake(other)
			_check_held(other)
	rid_block.erase(blk.body)
	# What is left in it (the insides, the glass) breaks where it is.
	for i in blk.members.duplicate():
		block_of[i] = -1
		pw.destroy(i, Vector3(0, -1, 0), 0.4, Transform3D(Basis(), pw.pieces[i].pos) if not blk.moved \
			else PhysicsServer3D.body_get_state(blk.body, PhysicsServer3D.BODY_STATE_TRANSFORM) * Transform3D(Basis(), blk.off[i]))
	PhysicsServer3D.free_rid(blk.body)


## One physics step: what moved, the torn contacts the structural check found, and the load check of every building
## that is awake.
func step(dt: float) -> void:
	_step += 1
	_last_t += dt
	if pw.torn.size() != _torn_seen:
		_adopt_torn()
	if _step % CHECK_EVERY != 0:
		_gather(_hot, dt)
		return
	var t0 := Time.get_ticks_usec()
	var span := _last_t
	_last_t = 0.0
	var awake: Array = []
	for b in blocks.size():
		var blk: Dictionary = blocks[b]
		if blk.gone:
			continue
		var st := PhysicsServer3D.body_get_direct_state(blk.body)
		if st == null:
			continue
		if st.sleeping:
			blk.a = Vector3.ZERO
			blk.v = Vector3.ZERO
			continue
		var a := (st.linear_velocity - (blk.v as Vector3)) / maxf(span, 1e-4)
		blk.a = (blk.a as Vector3).lerp(a, ACC_SMOOTH) if blk.seen else Vector3.ZERO
		blk.v = st.linear_velocity
		blk.seen = true
		if not blk.moved:
			var d: float = st.transform.origin.distance_to(blk.com0)
			if d > MOVED_DIST or st.transform.basis.get_rotation_quaternion().get_angle() > MOVED_TURN:
				blk.moved = true
				_groups_dirty = true
				for i in blk.members:
					pw.dirty[pw.owner_of[i]] = true
				pw.support_dirty = true
		awake.append(b)
	stats.awake = awake.size()
	_gather(awake, dt)
	_hot = awake
	if awake.is_empty():
		return
	var seen := {}
	for b in awake:
		if seen.has(b):
			continue
		var group := _group(b, seen)
		_check_group(group, span)
	_check_hinges()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	stats.check_ms = ms
	stats.check_ms_peak = maxf(stats.check_ms_peak, ms)


## Gathers what presses on each of these blocks from outside in the last step: Jolt reports a contact's impulse for the
## last step alone, so a blow landing on a step between checks would be missed (and a landing counted only every
## other time). Each block keeps, per thing touching it (another block, or -1 for anything else), the sum of the
## impulses and of their moments about the world's origin since the last check, and the pieces struck hard enough
## to crush in any one step.
func _gather(list: Array, dt: float) -> void:
	for b in list:
		var blk: Dictionary = blocks[b]
		if blk.gone:
			continue
		var st := PhysicsServer3D.body_get_direct_state(blk.body)
		if st == null or st.sleeping:
			continue
		var m: float = blk.mass
		var acc: Dictionary = blk.acc
		blk.acc_t += dt
		var to_force: float = m / clampf(m, MASS_MIN, MASS_MAX) / maxf(dt, 1e-4)
		for n in st.get_contact_count():
			var other := st.get_contact_collider(n)
			var key: int = rid_block.get(other, -1)
			var imp := st.get_contact_impulse(n)
			if imp == Vector3.ZERO:
				continue
			var at := st.get_contact_local_position(n)
			if acc.has(key):
				var e: Array = acc[key]
				e[0] += imp
				e[1] += at.cross(imp)
			else:
				acc[key] = [imp, at.cross(imp)]
			if key >= 0 and blocks[key].owner == blk.owner:
				continue
			var fc: Vector3 = imp * to_force
			if land_debug and fc.length() > 1.5 * m * G:
				print("land: block %d (%.0f t, level %d) struck %.1f x its weight by %s at y %.1f, piece %d" % [b, m, blk.level, fc.length() / (m * G), "block %d" % key if key >= 0 else str(pw.rid_to_piece.get(other, -2)), at.y, piece_at(blk.body, at)])
			# A blow far past what the block weighs crushes it where it lands (see LAND_CRUSH).
			if fc.length() > LAND_CRUSH * m * G and blk.hits.size() < LAND_CRUSH_PER_CHECK:
				var hit := piece_at(blk.body, at)
				if hit >= 0 and not blk.hits.has(hit):
					blk.hits.append(hit)
			# A loose piece the structure bears down on (see PROP_CRUSH).
			var j: int = pw.rid_to_piece.get(other, -1)
			if j >= 0 and pw.alive[j] and (pw.moving[j] or pw.hardened[j]) and not pw.interior[j] and blk.props.size() < LAND_CRUSH_PER_CHECK:
				var q: Structure.Piece = pw.pieces[j]
				var e3: Vector3 = q.size
				var face: float = minf(e3.x * e3.y, minf(e3.y * e3.z, e3.x * e3.z))
				if fc.length() / G > StructureSolver.STRENGTH[q.mat].crush * face * PROP_CRUSH and not blk.props.has(j):
					blk.props.append(j)


## The blocks joined (locked or hinged) to block b.
func _group(b: int, seen: Dictionary) -> PackedInt32Array:
	var g := PackedInt32Array([b])
	seen[b] = true
	var k := 0
	while k < g.size():
		var x := g[k]
		k += 1
		for jn in blocks[x].joints:
			var jd: Dictionary = joints[jn]
			if jd.mode == 2 or jd.b < 0:
				continue
			var y: int = jd.b if jd.a == x else jd.a
			if not seen.has(y) and not blocks[y].gone:
				seen[y] = true
				g.append(y)
	return g


## Contacts the structural check tore between pieces in different blocks.
func _adopt_torn() -> void:
	var touched := {}
	for key in pw.torn:
		var e: int = el_of_key.get(key, -1)
		if e >= 0 and el_state[e] != 2:
			el_state[e] = 2
			touched[el_joint[e]] = true
	_torn_seen = pw.torn.size()
	for jn in touched:
		_review_joint(jn)


## The statics of one moving structure: for each storey, everything above it against the contacts that cross under it,
## and every part hanging off the rest against the contacts it hangs by.
func _check_group(group: PackedInt32Array, span: float) -> void:
	var nb := group.size()
	var idx := {}
	for k in nb:
		idx[group[k]] = k
	# What each block puts on the structure: its weight less the force its acceleration takes, and what presses on it
	# from outside (other bodies, the ground): a force, and its moment about the world's origin (summed and moved to
	# each cut's middle there: M_o = sum(c x F) + sum(M) - o x sum(F)).
	var xf: Array = []
	var force := PackedVector3Array()
	var cmo := PackedVector3Array()
	var lvl := PackedInt32Array()
	xf.resize(nb)
	force.resize(nb)
	cmo.resize(nb)
	lvl.resize(nb)
	var quiet := true
	var crushes := PackedInt32Array()
	var props := PackedInt32Array()
	for k in nb:
		var blk: Dictionary = blocks[group[k]]
		var st := PhysicsServer3D.body_get_direct_state(blk.body)
		var t: Transform3D = st.transform if blk.moved else Transform3D(Basis(), blk.com0)
		xf[k] = t
		lvl[k] = blk.level
		var m: float = blk.mass
		var a: Vector3 = blk.a
		if a.length() > QUIET_ACC or st.linear_velocity.length() > QUIET_SPEED:
			quiet = false
		var f: Vector3 = (Vector3(0, -G, 0) - a) * m
		var mo := t.origin.cross(f)
		# What pressed on it since the last check (gathered step by step, see _gather), as the mean force over that
		# time: Jolt's impulses are on the body's own (clamped) mass.
		var acc: Dictionary = blk.acc
		var scale: float = m / clampf(m, MASS_MIN, MASS_MAX) / maxf(blk.acc_t, 1e-4)
		for kk in acc:
			if kk >= 0 and idx.has(kk):
				continue
			var e: Array = acc[kk]
			var fc: Vector3 = e[0] * scale
			if fc.length() > QUIET_HIT * m:
				quiet = false
			f += fc
			mo += (e[1] as Vector3) * scale
		acc.clear()
		blk.acc_t = 0.0
		for i in blk.hits:
			if not crushes.has(i) and crushes.size() < LAND_CRUSH_PER_CHECK:
				crushes.append(i)
		for j in blk.props:
			if not props.has(j) and props.size() < LAND_CRUSH_PER_CHECK:
				props.append(j)
		blk.hits.clear()
		blk.props.clear()
		force[k] = f / G       # tonnes-force from here on
		cmo[k] = mo / G
	# A structure at rest (nothing accelerating, nothing striking it) carries what it carried at the last check: it
	# is looked at again only every so often.
	var key: int = group[0]
	for i in crushes:
		if pw.alive[i] and block_of[i] >= 0:
			stats.landed += 1
			pw.destroy(i, Vector3(0, -1, 0), 0.9)
	for j in props:
		if pw.alive[j]:
			stats.props += 1
			pw.destroy(j, Vector3(0, -1, 0), 0.6)
	if quiet and _quiet_left.get(key, 0) > 0:
		_quiet_left[key] -= 1
		return
	_quiet_left[key] = QUIET_SKIP if quiet else 0
	# Which blocks stand on something below (through resting contacts up from the ground).
	var held := PackedByteArray()
	held.resize(nb)
	var queue := PackedInt32Array()
	for k in nb:
		for jn in blocks[group[k]].joints:
			var jd: Dictionary = joints[jn]
			if jd.b < 0 and jd.mode != 2:
				held[k] = 1
				queue.append(k)
				break
	var q := 0
	while q < queue.size():
		var x := queue[q]
		q += 1
		for jn in blocks[group[x]].joints:
			var jd: Dictionary = joints[jn]
			if jd.mode == 2 or jd.b < 0:
				continue
			var y: int = idx.get(jd.b if jd.a == group[x] else jd.a, -1)
			if y < 0 or held[y] or lvl[y] <= lvl[x]:
				continue
			if _has_kind(jn, 0):
				held[y] = 1
				queue.append(y)
	var failed: Array = []
	# The rest hangs from (or leans on) what stands: each connected part of it as one, a front bay whose columns are
	# gone hanging from the bays behind by every floor and wall that joins them, all its storeys together, as a real
	# frame does (a deep cantilever, not a storey at a time).
	var part_of := PackedInt32Array()
	part_of.resize(nb)
	part_of.fill(-1)
	var parts := 0
	for k0 in nb:
		if held[k0] or part_of[k0] >= 0:
			continue
		var part := PackedInt32Array([k0])
		part_of[k0] = parts
		var els := PackedInt32Array()
		var f := Vector3.ZERO
		var mo := Vector3.ZERO
		var w := 0
		while w < part.size():
			var x := part[w]
			w += 1
			f += force[x]
			mo += cmo[x]
			for jn in blocks[group[x]].joints:
				var jd: Dictionary = joints[jn]
				if jd.mode == 2 or jd.b < 0:
					continue
				var y: int = idx.get(jd.b if jd.a == group[x] else jd.a, -1)
				if y < 0:
					continue
				if held[y]:
					for e in jd.els:
						if el_state[e] != 2:
							els.append(e)
				elif part_of[y] < 0:
					part_of[y] = parts
					part.append(y)
		parts += 1
		if not els.is_empty():
			var c := Vector3.ZERO
			var cm := 0.0
			for x in part:
				c += xf[x].origin * blocks[group[x]].mass
				cm += blocks[group[x]].mass
			_bolt(els, f, mo, (xf[part[0]] as Transform3D).basis, c / maxf(cm, 1e-6), idx, xf, failed)
	# The cut under each storey (the lowest is the ground): everything at or above it, against every resting contact
	# that crosses it and every foot on the ground above it. The structure is one stiff body as long as its joints
	# hold, so a storey's columns all carry it together, the front ones over a floor that hangs from the bays behind as
	# much as the back ones over their own. (A falling structure's cuts carry only what strikes it: its weight and its
	# motion balance.) Each contact crosses the cuts between its two blocks' storeys; what is above a cut is summed
	# from the top down.
	var levels := {}
	for k in nb:
		levels[lvl[k]] = true
	var lv: Array = levels.keys()
	lv.sort()
	var nl := lv.size()
	var li_of := {}
	for li in nl:
		li_of[lv[li]] = li
	var sf := PackedVector3Array()
	var sm := PackedVector3Array()
	var ref := PackedInt32Array()
	sf.resize(nl)
	sm.resize(nl)
	ref.resize(nl)
	ref.fill(-1)
	for k in nb:
		var li: int = li_of[lvl[k]]
		sf[li] += force[k]
		sm[li] += cmo[k]
		ref[li] = k
	for li in range(nl - 2, -1, -1):
		sf[li] += sf[li + 1]
		sm[li] += sm[li + 1]
		if ref[li] < 0:
			ref[li] = ref[li + 1]
	var bucket: Array = []
	bucket.resize(nl)
	for li in nl:
		bucket[li] = PackedInt32Array()
	var lo_li: int = li_of[lv[0]]
	for k in nb:
		var b := group[k]
		for jn in blocks[b].joints:
			var jd: Dictionary = joints[jn]
			if jd.mode == 2 or (jd.b >= 0 and (jd.a != b or not idx.has(jd.b))):
				continue          # each pair once, both in this structure
			for e in jd.els:
				if el_state[e] == 2:
					continue
				var kind := el_kind[e]
				if kind == 1:
					continue
				var top: int = li_of.get(el_lb[e], -1)
				var bottom: int = lo_li if kind == 2 else li_of.get(el_la[e], 99999) + 1
				for li in range(bottom, top + 1):
					bucket[li].append(e)
	var first_axis := Vector3.ZERO
	for li in nl:
		var els: PackedInt32Array = bucket[li]
		if els.is_empty():
			continue
		var at := failed.size()
		_bolt(els, sf[li], sm[li], (xf[ref[li]] as Transform3D).basis, Vector3.INF, idx, xf, failed)
		# Hinges on parallel lines: a storey's columns that bend at their head and their foot turn about parallel
		# axes, or the two hinges would lock each other (and the structure jams instead of going over). The lowest cut
		# that bends sets the axis for the cuts above it in this check.
		for k in range(at, failed.size()):
			var ax: Vector3 = failed[k][2]
			if ax == Vector3.ZERO or failed[k][1] != "bend":
				continue
			if first_axis == Vector3.ZERO:
				first_axis = ax
			else:
				failed[k][2] = first_axis if first_axis.dot(ax) >= 0.0 else -first_axis
	if not failed.is_empty():
		_apply(failed)


## Physics-quiet limits: a structure whose blocks all accelerate less than QUIET_ACC (m/s2), move slower than
## QUIET_SPEED (m/s) and take no blow over QUIET_HIT times their weight's worth of acceleration (m/s2) skips QUIET_SKIP
## checks between looks.
const QUIET_ACC := 0.4
const QUIET_SPEED := 0.08
const QUIET_HIT := 1.5
const QUIET_SKIP := 10
var _quiet_left := {}


func _has_kind(jn: int, kind: int) -> bool:
	for e in joints[jn].els:
		if el_kind[e] == kind and el_state[e] != 2:
			return true
	return false


## Spreads a load (force `f` in tonnes-force, its moment `mo` about the world's origin) over contacts `els`, as a bolt
## group spreads it, each contact taking a share in proportion to what it holds (a column more than a partition's
## edge), and notes every contact past what it holds. `basis` is the turn of the blocks on the loaded side; with
## `toward` given (a hanging part's centre), the contacts' normal points from them toward it, else up that basis.
func _bolt(els: PackedInt32Array, f: Vector3, mo: Vector3, basis: Basis, toward: Vector3, idx: Dictionary, xf: Array,
		failed: Array) -> void:
	var n_el := els.size()
	var pts := PackedVector3Array()
	pts.resize(n_el)
	var o := Vector3.ZERO
	var wsum := 0.0
	var ssum := 0.0
	var msum := 0.0
	for k in n_el:
		var e := els[k]
		var b := block_of[el_i[e]]
		var x: int = idx.get(b, -1)
		var p := el_pos[e]
		if x >= 0 and blocks[b].moved:
			p = (xf[x] as Transform3D) * (p - (blocks[b].com0 as Vector3))
		pts[k] = p
		var w := maxf(el_c[e], 1e-3)
		o += p * w
		wsum += w
		ssum += maxf(el_s[e], 1e-3)
		if el_state[e] == 0:
			msum += el_m[e]
	o /= wsum
	# What the contacts must give back: the opposite of the load, its moment about their middle.
	var rf := -f
	var rm := -(mo - o.cross(f))
	var nrm := basis.y
	if toward != Vector3.INF:
		var side := toward - o
		side -= nrm * side.dot(nrm)
		if side.length() > 0.2:
			nrm = side.normalized()
	var u := (basis.x if absf(nrm.dot(basis.x)) < 0.8 else basis.z)
	u = (u - nrm * u.dot(nrm)).normalized()
	var v := nrm.cross(u)
	var ixx := 0.0
	var izz := 0.0
	var ixz := 0.0
	var r2s := 0.0
	var du := PackedFloat32Array()
	var dv := PackedFloat32Array()
	du.resize(n_el)
	dv.resize(n_el)
	for k in n_el:
		var d := pts[k] - o
		var a := d.dot(u)
		var c := d.dot(v)
		du[k] = a
		dv[k] = c
		var w := maxf(el_c[els[k]], 1e-3)
		ixx += w * a * a
		izz += w * c * c
		ixz += w * a * c
		r2s += maxf(el_s[els[k]], 1e-3) * (a * a + c * c)
	# Axial forces a_k = w_k (N / W + alpha du + beta dv) give the moment about the axes in the plane: the moment of
	# a_k nrm at d is a_k (du (u x nrm) + dv (v x nrm)).
	var axis_u := u.cross(nrm)
	var axis_v := v.cross(nrm)
	var mvec := Vector2(rm.dot(axis_u), rm.dot(axis_v))
	# [[ixx, ixz], [ixz, izz]] by its eigenvectors: along a direction the contacts barely spread (one row of columns
	# left along the side of a cut) there is no couple, and that part of the moment bends the contacts themselves.
	var tr := ixx + izz
	var det := ixx * izz - ixz * ixz
	var disc := sqrt(maxf(tr * tr / 4.0 - det, 0.0))
	var l1 := tr / 2.0 + disc
	var l2 := tr / 2.0 - disc
	var e1 := Vector2(ixz, l1 - ixx) if absf(ixz) > 1e-9 else (Vector2(1, 0) if ixx >= izz else Vector2(0, 1))
	e1 = e1.normalized()
	var e2 := Vector2(-e1.y, e1.x)
	var m1 := mvec.dot(e1)
	var m2 := mvec.dot(e2)
	var lim := COUPLE_MIN * COUPLE_MIN * wsum
	var coef := Vector2.ZERO
	var rest := Vector2.ZERO
	if l1 > lim:
		coef += e1 * (m1 / l1)
	else:
		rest += e1 * m1
	if l2 > lim:
		coef += e2 * (m2 / l2)
	else:
		rest += e2 * m2
	var n_ax := rf.dot(nrm)
	var shear := rf - nrm * n_ax
	var torsion := rm.dot(nrm)
	var bend_left := rest.length()
	var bend_axis := (axis_u * rest.x + axis_v * rest.y).normalized() if bend_left > 0.0 else Vector3.ZERO
	var bend_use := bend_left / msum if msum > 0.0 else (INF if bend_left > 1.0 else 0.0)
	if debug and _step < 12:
		print("live cut: %d contacts (%s): force %s t, moment %s tm about %s; normal %s, spread %.0f / %.0f (couple from %.0f), bent %.0f tm of %.0f" % [n_el, "hang" if toward != Vector3.INF else "storey", f, rm, o, nrm, l1, l2, lim, bend_left, msum])
	for k in n_el:
		var e := els[k]
		var w := maxf(el_c[e], 1e-3)
		var ws := maxf(el_s[e], 1e-3)
		var ax := w * (n_ax / wsum + coef.x * du[k] + coef.y * dv[k])
		var d := u * du[k] + v * dv[k]
		var sh := shear * (ws / ssum) + nrm.cross(d) * (torsion * ws / maxf(r2s, 1e-6))
		var why := ""
		if ax > el_c[e]:
			why = "crush"
		elif -ax > el_t[e] + 1e-3:
			why = "pull"
		elif sh.length() > el_s[e] + (GROUND_FRICTION * maxf(ax, 0.0) if el_kind[e] == 2 else 0.0):
			why = "shear"
		elif el_state[e] == 0 and bend_use > 1.0:
			why = "bend"
		var fax := bend_axis
		if why == "pull" and el_kind[e] == 2:
			# A column's foot pulled up off its footing yields there and turns (its bars stretch, the concrete at the
			# far edge bears): it does not pop out of the ground. The building pivots on its footings about the line
			# the overturning turns it about, until the hinge bends past HINGE_BREAK and tears off.
			why = "bend"
			var hm := Vector3(rm.x, 0.0, rm.z)
			if hm.length() > 1e-3:
				fax = hm.normalized()
		if why != "":
			failed.append([e, why, fax, o])
			if debug:
				print("live: contact %d (%s %d-%d) %s: press %.0f/%.0f pull %.0f shear %.0f/%.0f bend use %.2f" % [e,
					["rest", "side", "ground"][el_kind[e]], el_i[e], el_j[e], why, ax, el_c[e], el_t[e], sh.length(),
					el_s[e], bend_use])


func _apply(failed: Array) -> void:
	var touched := {}
	var crushed := 0
	for f in failed:
		var e: int = f[0]
		if el_state[e] == 2:
			continue
		var why: String = f[1]
		match why:
			"bend":
				if el_state[e] == 0:
					el_state[e] = 1
					stats.yielded += 1
			"crush":
				el_state[e] = 2
				stats.crushed += 1
				_tear_piece_contact(e)
				# The bearing piece of the two breaks: the one below for a resting contact, or the one on the ground.
				var victim := el_i[e]
				if el_j[e] >= 0 and pw.pieces[el_j[e]].pos.y < pw.pieces[victim].pos.y:
					victim = el_j[e]
				if crushed < CRUSH_PER_CHECK and pw.alive[victim]:
					crushed += 1
					pw.destroy(victim, Vector3(0, -0.5, 0), 0.8)
			_:
				el_state[e] = 2
				stats.torn += 1
				_tear_piece_contact(e)
		var jn := el_joint[e]
		if not touched.has(jn):
			touched[jn] = [f[2], f[3]]
	# A pair whose contacts have all yielded turns about the cut's axis, through the cut's middle: every pair along
	# one cut on the same line, so they turn together.
	for jn in touched:
		var ax: Vector3 = touched[jn][0]
		# A building turns on parallel hinges, whichever storey they form in and whenever: a storey's columns bent at
		# their head and at their foot, or the floor above a cut and the ground under it. Hinges on lines that cross
		# lock each other, and the building jams half over instead of going on over. The first hinge a building forms
		# sets the line for the rest (a line it has turned about stays the same line in the world).
		if ax != Vector3.ZERO:
			var k: int = blocks[joints[jn].a].owner
			if hinge_axis.has(k):
				var h: Vector3 = hinge_axis[k]
				ax = h if h.dot(ax) >= 0.0 else -h
			else:
				ax = Vector3(ax.x, 0.0, ax.z).normalized() if Vector2(ax.x, ax.z).length() > 0.1 else ax
				hinge_axis[k] = ax
		_review_joint(jn, ax, touched[jn][1])


## Hinged pairs bent past HINGE_BREAK tear off.
func _check_hinges() -> void:
	for jn in joints.size():
		var jd: Dictionary = joints[jn]
		if jd.mode != 1:
			continue
		var qa: Quaternion = (PhysicsServer3D.body_get_state(blocks[jd.a].body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).basis.get_rotation_quaternion()
		var qb := Quaternion()
		if jd.b >= 0:
			qb = (PhysicsServer3D.body_get_state(blocks[jd.b].body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).basis.get_rotation_quaternion()
		var rel: Quaternion = (jd.rest as Quaternion).inverse() * (qa.inverse() * qb)
		if rel.get_angle() > HINGE_BREAK:
			if debug:
				print("live: hinge %d-%d bent %.0f deg, tears off" % [jd.a, jd.b, rad_to_deg(rel.get_angle())])
			_let_go(jn)
			_check_held(jd.a)
			if jd.b >= 0:
				_check_held(jd.b)


## Draws the members of every block that has moved (call from PieceWorld._process).
func draw() -> void:
	for b in blocks.size():
		var blk: Dictionary = blocks[b]
		if blk.gone or not blk.moved:
			continue
		var t: Transform3D = pw._smooth(blk.body)
		for i in blk.members:
			var pt: Transform3D = t * Transform3D(Basis(), blk.off[i])
			var mm: MultiMesh = pw.slot_mm[i]
			mm.set_instance_transform(pw.slot_i[i], Transform3D(pt.basis.scaled_local(pw.pieces[i].size), pt.origin))


## For tests: the blocks of a structure that are still held (not handed over), and how many of its joints are locked,
## hinged or gone.
func census(k: int) -> Dictionary:
	var out := {"blocks": 0, "moved": 0, "locked": 0, "hinged": 0, "gone": 0}
	var mine := {}
	for b in blocks.size():
		if blocks[b].owner == k:
			mine[b] = true
			if not blocks[b].gone:
				out.blocks += 1
				if blocks[b].moved:
					out.moved += 1
	for jd in joints:
		if mine.has(jd.a):
			out[["locked", "hinged", "gone"][jd.mode]] += 1
	return out


## Frees every joint and block body still held (PieceWorld going away). Blocks handed over are PieceWorld's own.
func free_all() -> void:
	for jd in joints:
		if jd.rid.is_valid():
			PhysicsServer3D.free_rid(jd.rid)
		jd.rid = RID()
	for blk in blocks:
		if not blk.gone and blk.body.is_valid():
			PhysicsServer3D.free_rid(blk.body)
		blk.gone = true
	if anchor.is_valid():
		PhysicsServer3D.free_rid(anchor)
	anchor = RID()
