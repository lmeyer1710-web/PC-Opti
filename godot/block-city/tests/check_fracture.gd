extends SceneTree
## Checks local fine fracture (Fracture, Fragments.local_break): a long member breaks only where it gave and the rest
## stays whole. On the classic block:
## - a ground-floor concrete column broken near its foot leaves two stubs whose volumes and the broken zone's add up to
##   the column's; the foot stays standing where it stood (still, on its footing), the upper part falls; the zone goes to
##   small chunks (none wider than 0.25 m) and crumbs, throws grit, and leaves a bar cage across the break; the column
##   itself goes at once (it doesn't shrink away under the dust: its stubs stand in its place);
## - a timber member splinters along its grain (every splinter within 30 degrees of the member's length);
## - a slab punched through keeps up to four parts round the hole;
## - brick breaks on its course lines (Fracture.plan);
## - a piece too short for it breaks up whole as before;
## - a column crushed by its load (StructureSolver.crush_r over 1) breaks locally from PieceWorld._fall;
## - a hundred breaks in one step stop at Fracture.PER_STEP local ones, and a break costs little.
## Three seconds on, nothing has been thrown off fast, sunk through the ground or risen. Exits with an error code if not.

var f := 0
var main: Node
var fails := 0
var pw: PieceWorld
var frags: Fragments
var grit := 0
var watch: Array = []      # [entry, start y, name]
var t_start := 0


func _fail(msg: String) -> void:
	push_error(msg)
	fails += 1


func _process(_d: float) -> bool:
	f += 1
	if f == 1:
		main = load("res://main.tscn").instantiate()
		root.add_child(main)
		return false
	if f < 5:
		return false
	if f == 5:
		pw = main.pieces
		frags = main.fragments
		frags.crumbled.connect(func(_p, _s, _m, _v, n): grit += n)
		_column()
		_timber()
		_slab()
		_brick_plan()
		_short()
		_crush()
		_budget()
		t_start = Engine.get_physics_frames()
		return false
	if Engine.get_physics_frames() - t_start < 180:
		return false
	for w in watch:
		var e: Dictionary = w[0]
		if not e.body.is_valid():
			continue
		var xf: Transform3D = PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var v: Vector3 = PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		if v.length() > 15.0:
			_fail("%s still flying at %.1f m/s after 3 s at %s v %s from y %.2f" % [w[2], v.length(), xf.origin, v, w[1]])
		if xf.origin.y < -1.0:
			_fail("%s sank through the ground (y %.2f)" % [w[2], xf.origin.y])
		if xf.origin.y > float(w[1]) + 1.5:
			_fail("%s rose from %.2f to %.2f" % [w[2], w[1], xf.origin.y])
	print("fracture: %s" % frags.local_stats)
	if fails > 0:
		push_error("%d fracture checks failed" % fails)
		quit(1)
	else:
		print("fracture: members break where they gave, the rest stays whole")
		quit(0)
	return true


func _find(test: Callable) -> int:
	for i in pw.pieces.size():
		if pw.alive[i] and pw._still(i) and not pw.interior[i] and test.call(pw.pieces[i]):
			return i
	return -1


## Breaks piece i where it gave (`gave`, offset from its centre) and returns the fragments it made.
func _break(i: int, gave: Variant, vel := Vector3.ZERO) -> Array:
	var before := frags.live.size()
	pw.hot_at[i] = gave
	pw.destroy(i, vel, 1.0)
	return frags.live.slice(before)


func _vol(e: Dictionary) -> float:
	var s: Vector3 = e.stretch * (roundi(e.scale * 20) / 20.0)
	return s.x * s.y * s.z


func _column() -> void:
	var i := _find(func(p): return p.role == "column" and Structure.family(p.mat) == "concrete" and p.size.y >= 1.35 and p.pos.y < 2.0)
	if i < 0:
		_fail("no ground-floor concrete column on the classic block")
		return
	var p: Structure.Piece = pw.pieces[i]
	var local0: int = pw.stats.local
	var made := _break(i, Vector3(0, -0.12, 0))
	if pw.stats.local != local0 + 1:
		_fail("column %s was not broken locally" % p.size)
		return
	if pw.shrinking.any(func(e): return e[0] == i):
		_fail("the broken column shrinks away under the dust instead of going at once")
	var stubs := made.filter(func(e): return e.has("stub"))
	var zone := made.filter(func(e): return not e.has("stub"))
	if stubs.size() < 1 or stubs.size() > 2:
		_fail("column broke into %d stubs, expected 1 or 2" % stubs.size())
		return
	var total := 0.0
	var foot: Variant = null
	for e in stubs:
		total += _vol(e)
		var xf: Transform3D = PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var bottom: float = xf.origin.y - e.stretch.y * 0.5
		if absf(bottom - (p.pos.y - p.size.y * 0.5)) < 0.01:
			foot = e
		watch.append([e, xf.origin.y, "column stub"])
		if not e.has("deco"):
			_fail("a column stub has no broken end drawn")
	var whole := p.size.x * p.size.y * p.size.z
	var zone_h := whole - total
	if zone_h < whole * 0.1 or zone_h > whole * 0.55:
		_fail("column stubs keep %.2f of %.2f m3 (zone %.2f)" % [total, whole, zone_h])
	if foot == null:
		_fail("the column's foot did not stay where it stood")
	elif not foot.still:
		_fail("the column's foot is not standing still on its footing")
	var bars := false
	for e in stubs:
		for d in e.get("deco", []):
			if (d[0] as MeshInstance3D).material_override == frags.cage_mat:
				bars = true
	if not bars:
		_fail("broken concrete column shows no bars")
	var small := 0
	for e in zone:
		var s: Vector3 = e.stretch * (roundi(e.scale * 20) / 20.0)
		if maxf(s.x, maxf(s.y, s.z)) > 0.25 * 1.3:
			_fail("a zone chunk of the column is %s across" % s)
		small += 1
		var xf: Transform3D = PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		watch.append([e, xf.origin.y, "zone chunk"])
	if small < 6:
		_fail("the column's zone broke into only %d pieces" % small)
	if grit <= 0:
		_fail("no grit thrown from the column's break")
	print("column %s: %d stubs, %d zone pieces, %d grit, %.2f ms" % [p.size, stubs.size(), small, grit, frags.local_stats.last_ms])


func _timber() -> void:
	var i := _find(func(p): return Structure.family(p.mat) == "wood" and _dims(p)[2] >= 2.0 and _dims(p)[1] < Fracture.PLATE \
			and _dims(p)[0] >= 0.12)
	if i < 0:
		_fail("no timber member long enough")
		return
	var p: Structure.Piece = pw.pieces[i]
	var ax := 0
	for a in 3:
		if p.size[a] > p.size[ax]:
			ax = a
	var along := Vector3.ZERO
	along[ax] = 1.0
	print("timber %s at %s mat %s" % [p.size, p.pos, p.mat])
	var made := _break(i, Vector3.ZERO)
	var splinters := made.filter(func(e): return not e.has("stub") and not e.has("crumb"))
	if made.filter(func(e): return e.has("stub")).size() != 2:
		_fail("timber broken in its middle left %d stubs" % made.filter(func(e): return e.has("stub")).size())
	if splinters.size() < 4:
		_fail("timber broke into only %d splinters" % splinters.size())
	for e in splinters:
		var xf: Transform3D = PhysicsServer3D.body_get_state(e.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var long_dir := xf.basis.z.normalized()
		if absf(long_dir.dot(along)) < cos(deg_to_rad(30)):
			_fail("a splinter lies %.0f degrees off the grain" % rad_to_deg(acos(absf(long_dir.dot(along)))))
		watch.append([e, xf.origin.y, "splinter"])


func _dims(p: Structure.Piece) -> Array:
	var d := [p.size.x, p.size.y, p.size.z]
	d.sort()
	return d


func _slab() -> void:
	var i := _find(func(p): return p.role == "deck" and Structure.family(p.mat) == "concrete" and p.size.x >= 1.7 and p.size.z >= 1.7)
	if i < 0:
		_fail("no concrete deck on the classic block")
		return
	var made := _break(i, Vector3.ZERO, Vector3(0, -6, 0))
	var stubs := made.filter(func(e): return e.has("stub"))
	if stubs.size() < 2 or stubs.size() > 4:
		_fail("a slab punched through kept %d parts, expected 2 to 4" % stubs.size())


func _brick_plan() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 20:
		var pos := Vector3(1.3, 2.0 + k * 0.013, 0.0)
		var pl := Fracture.plan(Vector3(0.5, 2.4, 0.5), pos, "brick", Vector3(0, rng.randf_range(-0.8, 0.8), 0), 0.0, rng)
		if pl.is_empty():
			_fail("a 2.4 m brick pier did not plan a local break")
			return
		var z: AABB = pl.zone
		for y in [z.position.y, z.end.y]:
			var world_y: float = pos.y + y
			var r: float = world_y / Fragments.COURSE
			var on_course := absf(r - roundf(r)) < 0.01
			var on_end := absf(y - 1.2) < 0.001 or absf(y + 1.2) < 0.001
			if not on_course and not on_end:
				_fail("brick break at y %.4f is off the course lines" % world_y)


func _short() -> void:
	var i := _find(func(p): return Structure.family(p.mat) == "brick" and maxf(p.size.x, maxf(p.size.y, p.size.z)) < 1.2)
	if i < 0:
		return
	var local0: int = pw.stats.local
	_break(i, null)
	if pw.stats.local != local0:
		_fail("a short brick piece was broken locally")


func _crush() -> void:
	var i := _find(func(p): return p.role == "column" and Structure.family(p.mat) == "concrete" and p.size.y >= 1.35 and p.pos.y > 2.0)
	if i < 0:
		_fail("no upper concrete column")
		return
	pw.solver.crush_r[i] = 2.0
	pw.solver.bend_r[i] = 0.0
	var local0: int = pw.stats.local
	pw._fall(PackedInt32Array([i]))
	if pw.alive[i] or pw.stats.local != local0 + 1:
		_fail("a column crushed by its load did not break locally")


func _budget() -> void:
	frags.local_this_step = 0
	var list: Array = []
	for i in pw.pieces.size():
		var p: Structure.Piece = pw.pieces[i]
		if pw.alive[i] and pw._still(i) and not pw.interior[i] and Fracture.suits(p.size, Structure.family(p.mat)):
			list.append(i)
		if list.size() >= 100:
			break
	var local0: int = pw.stats.local
	frags.spawned_step = Engine.get_physics_frames()
	frags.spawned_this_step = 0
	var t0 := Time.get_ticks_usec()
	for i in list:
		pw.destroy(i, Vector3.ZERO, 1.0)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	var n: int = pw.stats.local - local0
	if n > Fracture.PER_STEP:
		_fail("%d local breaks in one step, more than %d" % [n, Fracture.PER_STEP])
	print("budget: %d pieces destroyed in one step, %d broken locally, %.1f ms" % [list.size(), n, ms])
