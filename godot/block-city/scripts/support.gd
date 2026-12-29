class_name Support
extends RefCounted
## Whether something lying still has anything holding it up. Rubble, chunks and interior debris harden (become still
## bodies, or only drawings) once they stop moving, and a still thing stays where it is whatever happens round it. If
## what it lay on moves away afterwards (a section slumping on, a clump sliding, a floor going), it would hang in the
## air. Each of them asks this a few times in the seconds after it settles, and falls again if the answer is yes.

## How far below a thing's lowest corners something must be for it to count as resting on it (m).
const REACH := 0.3
## How close something beside it must be for it to count as wedged or leaning there (m).
const TOUCH := 0.06

static var _box := BoxShape3D.new()
static var _box2 := BoxShape3D.new()


## True if nothing holds up a thing at `t` of size `size`. First it probes straight down from its middle and from
## just inside its four lowest corners, as it lies (a board leaning on a wall rests on its bottom edge). If none of
## those finds anything, it is still held if something beside or under it touches it (wedged between two columns,
## propped on a beam end); only what touches it from above does not count. Things on the street (whose collision is a
## box under y = 0) are held. `skip` is its own body, if it has one.
static func hangs(space: PhysicsDirectSpaceState3D, t: Transform3D, size: Vector3, skip: Array) -> bool:
	var down := (absf(t.basis.x.y) * size.x + absf(t.basis.y.y) * size.y + absf(t.basis.z.y) * size.z) * 0.5
	if t.origin.y - down < REACH:
		return false
	# The four lowest of its eight corners.
	var corners: Array = []
	for sx in [-0.5, 0.5]:
		for sy in [-0.5, 0.5]:
			for sz in [-0.5, 0.5]:
				corners.append(t * (Vector3(sx, sy, sz) * size))
	corners.sort_custom(func(a, b): return a.y < b.y)
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1
	q.exclude = skip
	var starts: Array = [t.origin]
	for k in 4:
		var c: Vector3 = corners[k]
		starts.append(c.lerp(t.origin, 0.15) + Vector3(0, 0.08, 0))
	for k in starts.size():
		var from: Vector3 = starts[k]
		q.from = from
		q.to = Vector3(from.x, (t.origin.y - down if k == 0 else from.y - 0.08) - REACH, from.z)
		if not space.intersect_ray(q).is_empty():
			return false
	# Nothing under it: anything touching it from the side or below?
	_box.size = size + Vector3.ONE * TOUCH * 2
	var p := PhysicsShapeQueryParameters3D.new()
	p.shape = _box
	p.transform = t
	p.collision_mask = 1
	p.exclude = skip
	for hit in space.intersect_shape(p, 8):
		var rid: RID = hit.rid
		var o: Vector3 = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM).origin
		if o.y < t.origin.y:
			return false
	return true


## True if any of what holds up a thing at `t` (what the probes of `hangs` find under it, or what touches it from the
## side or below) is itself still moving: a rigid body, such as a slab still slumping, a section or clump sliding, or a
## chunk not yet still. A thing can come to rest on one of those (riding a slab that creeps at a few centimetres a
## second reads as lying still), and if that later drops away nothing tells it, since only a still thing that starts
## to move or goes leaves word (PieceWorld._lost). So the looks after something settles go on while this is true.
static func on_moving(space: PhysicsDirectSpaceState3D, t: Transform3D, size: Vector3, skip: Array) -> bool:
	var down := (absf(t.basis.x.y) * size.x + absf(t.basis.y.y) * size.y + absf(t.basis.z.y) * size.z) * 0.5
	if t.origin.y - down < REACH:
		return false
	var corners: Array = []
	for sx in [-0.5, 0.5]:
		for sy in [-0.5, 0.5]:
			for sz in [-0.5, 0.5]:
				corners.append(t * (Vector3(sx, sy, sz) * size))
	corners.sort_custom(func(a, b): return a.y < b.y)
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = 1
	q.exclude = skip
	var starts: Array = [t.origin]
	for k in 4:
		var c: Vector3 = corners[k]
		starts.append(c.lerp(t.origin, 0.15) + Vector3(0, 0.08, 0))
	for k in starts.size():
		var from: Vector3 = starts[k]
		q.from = from
		q.to = Vector3(from.x, (t.origin.y - down if k == 0 else from.y - 0.08) - REACH, from.z)
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and PhysicsServer3D.body_get_mode(hit.rid) == PhysicsServer3D.BODY_MODE_RIGID:
			return true
	_box2.size = size + Vector3.ONE * TOUCH * 2
	var p := PhysicsShapeQueryParameters3D.new()
	p.shape = _box2
	p.transform = t
	p.collision_mask = 1
	p.exclude = skip
	for hit in space.intersect_shape(p, 8):
		if PhysicsServer3D.body_get_mode(hit.rid) == PhysicsServer3D.BODY_MODE_RIGID:
			return true
	return false
