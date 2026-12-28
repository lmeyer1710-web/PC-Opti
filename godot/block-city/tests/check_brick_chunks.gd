extends SceneTree
## Checks that a smashed brick piece breaks along its mortar: every chunk is made of whole bricks (1 to 4 long, one
## course high per row, one brick deep), its rows sit on the joints of the painted running bond where that part of the
## piece stood, no two chunks start inside each other, and the texture's custom position lines up with where the chunk
## is, for walls running along x and along z. Also checks that concrete still breaks into its usual jagged chunks.
## Exits with an error code if not.

const EPS := 0.002

var f := 0
var holder: Node3D
var world: World
var frags: Fragments
var fails := 0
var start := 0
var start_y: Array = []


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _fail(msg: String) -> void:
	push_error(msg)
	fails += 1


## True if x is a whole number of `unit` (within EPS).
func _whole(x: float, unit: float) -> bool:
	var r := x / unit
	return absf(r - roundf(r)) * unit < EPS


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	if f == 2:
		frags = Fragments.new()
		holder.add_child(frags)
		frags.setup(world)
		_check_bricks(Vector3(2.0, 3.0, 5.0), Vector3(1.0, 0.8, 0.5), "brick", 0)
		_check_bricks(Vector3(-6.3, 1.7, 2.2), Vector3(0.5, 0.8, 1.0), "brick_dark", 2)
		_check_bricks(Vector3(4.1, 0.55, -3.0), Vector3(2.0, 1.1, 0.3), "brick_buff", 0)
		_check_concrete(Vector3(10.0, 3.0, 5.0), Vector3(1.0, 0.8, 0.5))
		start = Engine.get_physics_frames()
		for e in frags.live:
			start_y.append((PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).origin.y)
		return false
	if Engine.get_physics_frames() - start < 30:
		return false
	# Half a second on, every chunk is falling as one solid (a stepped cluster's boxes don't push each other apart).
	for n in frags.live.size():
		var e: Dictionary = frags.live[n]
		var v: Vector3 = PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		var y: float = (PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).origin.y
		if v.length() > 15.0:
			_fail("%s: thrown off at %.1f m/s" % [e.key, v.length()])
		if y > start_y[n] + 1.0:
			_fail("%s: rose from %.2f to %.2f m instead of falling" % [e.key, start_y[n], y])
	if fails > 0:
		push_error("%d brick chunk checks failed" % fails)
		quit(1)
	else:
		print("brick chunks: whole bricks on the bond's joints, concrete unchanged")
		quit(0)
	return true


func _check_bricks(pos: Vector3, size: Vector3, mat: String, along: int) -> void:
	var before := frags.live.size()
	frags.smash(pos, size, mat, Vector3.ZERO, 1.0)
	# Besides its whole-brick chunks a brick piece flakes into a few crumbs (check_breakup measures them): here they
	# must be small, few and inside the piece, and the chunks are checked on their own.
	var crumbs: Array = frags.live.slice(before).filter(func(e): return e.has("crumb"))
	var made: Array = frags.live.slice(before).filter(func(e): return not e.has("crumb"))
	if crumbs.size() > Fragments.BREAKUP.brick.crumbs_max:
		_fail("%s at %s: %d crumbs" % [mat, pos, crumbs.size()])
	for e in crumbs:
		if not (e.key as String).begins_with(mat + ":c") or e.scale > 0.1 + EPS:
			_fail("%s crumb drawn as %s at scale %.3f" % [mat, e.key, e.scale])
		var at: Vector3 = (PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).origin
		var off := (at - pos).abs()
		if off.x > size.x * 0.45 + EPS or off.y > size.y * 0.45 + EPS or off.z > size.z * 0.45 + EPS:
			_fail("%s crumb placed outside its piece" % mat)
	var want := clampi(int(size.x * size.y * size.z * 14), 2, 8)
	if made.size() < 2 or made.size() > want:
		_fail("%s at %s: %d chunks, expected 2 to %d" % [mat, pos, made.size(), want])
	var lo := pos - size * 0.5
	var hi := pos + size * 0.5
	var deep := 2 - along
	var boxes: Array = []     # [AABB, chunk index] of every course box, in the world
	for n in made.size():
		var e: Dictionary = made[n]
		if not e.has("bricks"):
			_fail("%s chunk %d has no brick layout" % [mat, n])
			continue
		var info: Dictionary = e.bricks
		if info.along != along:
			_fail("%s chunk %d runs along axis %d, expected %d" % [mat, n, info.along, along])
		var xf: Transform3D = PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var rows: Array = info.rows
		if PhysicsServer3D.body_get_shape_count(e.body) != rows.size():
			_fail("%s chunk %d: %d shapes for %d courses" % [mat, n, PhysicsServer3D.body_get_shape_count(e.body), rows.size()])
			continue
		for r in rows.size():
			var row: Array = rows[r]
			var course: int = info.course + int(row[0])
			var bricks: int = row[2]
			if bricks < 1 or bricks > 4:
				_fail("%s chunk %d: a row of %d bricks" % [mat, n, bricks])
			if r > 0 and int(row[0]) != int(rows[r - 1][0]) + 1:
				_fail("%s chunk %d: its courses are not stacked one on another" % [mat, n])
			# The physics box of this course, in the world.
			var shape := PhysicsServer3D.body_get_shape(e.body, r)
			var sx: Transform3D = xf * PhysicsServer3D.body_get_shape_transform(e.body, r)
			var half: Vector3 = PhysicsServer3D.shape_get_data(shape)
			var ext := (sx.basis * (half / 0.97)).abs() * 2.0
			var mid := sx.origin
			# Whole bricks along the wall, one course high, one brick deep.
			if not _whole(ext[along], Fragments.BRICK_L) or absf(ext[along] - bricks * Fragments.BRICK_L) > EPS:
				_fail("%s chunk %d row %d is %.4f m long, not %d bricks" % [mat, n, r, ext[along], bricks])
			if absf(ext.y - Fragments.COURSE) > EPS:
				_fail("%s chunk %d row %d is %.4f m high, not one course" % [mat, n, r, ext.y])
			if absf(ext[deep] - Fragments.BRICK_D) > EPS:
				_fail("%s chunk %d row %d is %.4f m deep, not one brick" % [mat, n, r, ext[deep]])
			# On the bond's grid: the course where the box sits, and its ends on that course's joints.
			var bottom := mid.y - ext.y * 0.5
			if not _whole(bottom, Fragments.COURSE) or roundi(bottom / Fragments.COURSE) != course:
				_fail("%s chunk %d row %d starts at height %.4f, not on course %d" % [mat, n, r, bottom, course])
			var start := mid[along] - ext[along] * 0.5
			if not _whole(start - Fragments.brick_joint(course), Fragments.BRICK_L):
				_fail("%s chunk %d row %d starts at %.4f, between the joints of course %d" % [mat, n, r, start, course])
			# Inside the piece it came from.
			if start < lo[along] - EPS or start + ext[along] > hi[along] + EPS or bottom < lo.y - EPS or bottom + ext.y > hi.y + EPS:
				_fail("%s chunk %d row %d lies outside the piece" % [mat, n, r])
			if mid[deep] - ext[deep] * 0.5 < lo[deep] - EPS or mid[deep] + ext[deep] * 0.5 > hi[deep] + EPS:
				_fail("%s chunk %d row %d sticks out of the wall's thickness" % [mat, n, r])
			boxes.append([AABB(mid - ext * 0.5, ext).grow(-EPS), n])
		# The texture: a corner of the mesh, placed by the body, must read the world position it is at. (The custom
		# position is read from the chunk's entry: headless, the dummy renderer keeps no multimesh instance data.)
		var mm: MultiMesh = frags.mms[e.key]
		var custom: Vector3 = e.custom
		var aabb := mm.mesh.get_aabb()
		for corner in [aabb.position, aabb.end]:
			var w: Vector3 = xf * corner
			var tex: Vector3 = corner + custom
			if absf(tex.x - w[along]) > EPS or absf(tex.y - w.y) > EPS:
				_fail("%s chunk %d: texture at %s but the mesh is at %s" % [mat, n, tex, w])
		var t: Dictionary = frags.bricks[int((e.key as String).get_slice(":", 1))]
		var want_size := Vector3(t.x1 - t.x0, rows.size() * Fragments.COURSE, Fragments.BRICK_D)
		if (aabb.size - want_size).length() > 0.005:
			_fail("%s chunk %d: mesh is %s, its bricks %s" % [mat, n, aabb.size, want_size])
		if mm.mesh.surface_get_array_len(0) < 36:
			_fail("%s chunk %d: mesh has only %d corners" % [mat, n, mm.mesh.surface_get_array_len(0)])
	for a in boxes.size():
		for b in range(a + 1, boxes.size()):
			if boxes[a][1] != boxes[b][1] and (boxes[a][0] as AABB).intersects(boxes[b][0]):
				_fail("%s: chunks %d and %d start inside each other" % [mat, boxes[a][1], boxes[b][1]])


func _check_concrete(pos: Vector3, size: Vector3) -> void:
	var before := frags.live.size()
	frags.smash(pos, size, "concrete", Vector3.ZERO, 1.0)
	# Its loose reinforcing bars are checked in check_breakup; the chunks here.
	var made: Array = frags.live.slice(before).filter(func(e): return not e.has("rod"))
	if frags.live.size() - before - made.size() > 2:
		_fail("concrete: %d loose bars" % (frags.live.size() - before - made.size()))
	var want := clampi(int(size.x * size.y * size.z * 6), 2, 4)
	if made.size() != want:
		_fail("concrete: %d chunks, expected %d" % [made.size(), want])
	var stretches := [Vector3.ONE, Vector3(1.5, 0.45, 1.25), Vector3(1.0, 0.22, 0.9)]
	for n in made.size():
		var e: Dictionary = made[n]
		if e.has("bricks"):
			_fail("concrete chunk %d was cut as bricks" % n)
		if not (e.key as String).begins_with("concrete:"):
			_fail("concrete chunk %d drawn as %s" % [n, e.key])
		if not e.stretch in stretches:
			_fail("concrete chunk %d has an unknown stretch %s" % [n, e.stretch])
		if e.scale < 0.12 - EPS or e.scale > 0.9 + EPS:
			_fail("concrete chunk %d has scale %.3f" % [n, e.scale])
		var shape := PhysicsServer3D.body_get_shape(e.body, 0)
		if PhysicsServer3D.shape_get_type(shape) != PhysicsServer3D.SHAPE_CONVEX_POLYGON:
			_fail("concrete chunk %d is not a jagged hull" % n)
		var at: Vector3 = (PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D).origin
		var off := (at - pos).abs()
		if off.x > size.x * 0.4 + EPS or off.y > size.y * 0.4 + EPS or off.z > size.z * 0.4 + EPS:
			_fail("concrete chunk %d placed outside its piece" % n)
