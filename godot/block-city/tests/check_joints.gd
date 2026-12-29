extends SceneTree
## Checks the connections between members over more than one structural check (scripts/pieces.gd, solver.gd):
##   torn stays torn  a steel beam's bolted shear tabs overloaded by a heavy landing let go; the block keeps that joint
##                    torn (PieceWorld.torn, with the connection's name in torn_by), the next check is handed it with
##                    no load left on the beam, and the Supports overlay draws it.
##   gives at joint   a steel overhang overloaded in bending gives at its root: the solver records the root joint as
##                    where it gave (fail_at), and the block passes that on to the steel's bend (fail_point).
##   pulled apart     a welded steel overhang off a column, its weld well within its bending share, tears off at the
##                    top of the weld when the pull there (the bending over the joint's depth) passes what the weld
##                    holds in tension: released whole, the beam itself within its strength. Light, it holds.
## Exits with an error code if any check fails.

var top: Node3D
var f := 0
var ok := true


func _init() -> void:
	top = Node3D.new()
	get_root().add_child(top)
	top.add_child(World.new())


func _check(cond: bool, what: String) -> void:
	print(("ok    " if cond else "FAIL  ") + what)
	if not cond:
		ok = false


func _world(b: Structure.Builder) -> PieceWorld:
	var s := b.finish("test")
	var list: Array[Structure] = [s]
	var pw := PieceWorld.new()
	pw.threaded = false
	top.add_child(pw)
	pw.build(top.get_child(0), list)
	return pw


func _role(pw: PieceWorld, role: String) -> int:
	for i in pw.pieces.size():
		if pw.pieces[i].role == role:
			return i
	return -1


## Two steel columns and a beam between them on bolted shear tabs, a heavy weight landing on the beam.
func _torn_stays() -> void:
	var b := Structure.Builder.new(Vector2.ZERO, 0)
	b.with_mat("steel", func():
		Members.column(b, 0.0, 0.0, 0.0, 0.3, 4.0, 0.3, 1)
		Members.column(b, 3.3, 0.0, 0.0, 0.3, 4.0, 0.3, 1)
		Members.beam(b, true, 0.3, 3.3, 0.15, 3.5, 0.45, 0.3, "bolted"))
	var pw := _world(b)
	var beam := _role(pw, "beam")
	pw.impact_load[beam] = 500.0
	pw.dirty[0] = true
	pw.check_support()
	var keys: Array = []
	for key in pw.torn:
		if key / 1000003 == beam or key % 1000003 == beam:
			keys.append(key)
	print("torn stays torn: joints torn at the beam ", keys.size(), " (", pw.torn_by.values(), "), beam ", "freed" if not pw._still(beam) else "standing")
	_check(not keys.is_empty() and pw.torn_by.values().has("bolted"), "the overloaded bolted connection is kept as torn by the block")
	pw.impact_load.clear()
	pw.dirty[0] = true
	pw.check_support()
	var kept := true
	for key in keys:
		kept = kept and pw.torn.has(key) and pw.solver.torn.has(key)
	_check(kept, "the next check, with no load left on the beam, is handed the torn joint")
	var ov := Overlays.new()
	top.add_child(ov)
	ov.set_world(pw)
	ov.set_mode("joints")
	print("torn stays torn: supports overlay draws ", ov.torn_drawn, " torn joints")
	_check(ov.torn_drawn >= 1, "the supports overlay draws the torn joint")
	ov.set_mode("off")
	ov.queue_free()
	pw.queue_free()


func _solver(b: Structure.Builder) -> Array:
	var s := b.finish("test")
	var inside := PackedByteArray()
	inside.resize(s.pieces.size())
	return [s, StructureSolver.new(s.pieces, [[0, s.pieces.size()]], inside)]


func _all(n: int) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(n)
	m.fill(1)
	return m


## A steel overhang of two lengths, continuous with each other and with the column (as if cut from it), loaded far past
## its bending strength: it gives at the root, by the column's face.
func _gives_at_joint() -> void:
	var b := Structure.Builder.new(Vector2.ZERO, 0)
	b.with_mat("steel", func():
		Members.column(b, 0.0, 0.0, 0.0, 0.3, 4.0, 0.3, 1)
		Members.member(b, "beam", func():
			b.box("beam", 0.3, 3.05, 0.0, 1.5, 0.45, 0.3)
			b.box("beam", 1.8, 3.05, 0.0, 1.5, 0.45, 0.3), "continuous"))
	var r := _solver(b)
	var s: Structure = r[0]
	var sv: StructureSolver = r[1]
	var root := -1
	var tip := -1
	for i in s.pieces.size():
		if s.pieces[i].role == "beam":
			if root < 0 or s.pieces[i].pos.x < s.pieces[root].pos.x:
				root = i
			if tip < 0 or s.pieces[i].pos.x > s.pieces[tip].pos.x:
				tip = i
	sv.impact = {tip: 400.0}
	sv.failures([0], _all(s.pieces.size()))
	var at: Variant = sv.fail_at.get(root)
	print("gives at joint: root works at %.2f, gave at %s (column face at x 0.3, root's middle at x %.2f)" % [sv.util[root], at, s.pieces[root].pos.x])
	_check(at != null and absf((at as Vector3).x - 0.3) < 0.1, "an overloaded steel overhang gives at its root joint, not its middle")
	# The block hands the same point on to the steel's bend: an offset from the piece's centre towards the column.
	var pw := _world(b)
	pw.gave_at[root] = at
	var off: Variant = pw.fail_point(root)
	_check(off is Vector3 and (off as Vector3).x < -0.5, "the block passes the root joint on to the steel's bend")
	pw.queue_free()


## A welded steel beam standing out 3 m from a broad steel pier, a weight landing on it.
func _pulled_apart() -> void:
	for heavy in [false, true]:
		var b := Structure.Builder.new(Vector2.ZERO, 0)
		b.with_mat("steel", func():
			# A broad pier of a column, so the whole does not tip over its own foot with the overhang on it.
			Members.column(b, 0.0, 0.0, 0.0, 3.0, 4.0, 3.0, 1)
			Members.beam(b, true, 3.0, 6.0, 1.5, 3.5, 0.45, 0.3, "welded"))
		var r := _solver(b)
		var s: Structure = r[0]
		var sv: StructureSolver = r[1]
		var beam := -1
		for i in s.pieces.size():
			if s.pieces[i].role == "beam":
				beam = i
		if heavy:
			sv.impact = {beam: 120.0}
		var failed := sv.failures([0], _all(s.pieces.size()))
		var gave: Array = sv.broken.values()
		print("pulled apart (%s): connections given %s, pulled to %.2f of the weld's hold, beam works at %.2f, %d fall" % ["120 t on it" if heavy else "its own weight", gave, sv.tension_r.get(beam, 0.0), sv.util[beam], failed.size()])
		if heavy:
			_check(gave.has("welded") and failed.has(beam) and sv.tension_r.get(beam, 0.0) > 1.0, "a heavily loaded welded overhang tears off its column in tension")
			_check(sv.util[beam] <= 1.0 and not sv.over.has(beam), "it is released whole, the beam itself within its strength")
		else:
			_check(gave.is_empty() and failed.is_empty(), "the welded overhang holds its own weight")


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	_torn_stays()
	_gives_at_joint()
	_pulled_apart()
	quit(0 if ok else 1)
	return true
