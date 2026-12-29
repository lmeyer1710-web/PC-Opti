extends SceneTree
## Checks the structural members (members.gd): each kind of building is built of the members its frame needs (the
## hotel of columns, beams, decks, bearing piers and infill; the office tower of columns, girders, decks and a shear
## core; the seeded offices of columns, girders, beams and decks; the seeded masonry of piers or frame columns and
## infill); every joint has a connection type with a strength; infill holds up none of the frame and carries none of
## its weight; and a connection overloaded on its own lets go and releases its member whole, while a stronger
## connection on the same member holds. Exits with an error code if not.

var ok := true


func _fail(msg: String) -> void:
	push_error(msg)
	ok = false


func _roles(s: Structure) -> Dictionary:
	var r := {}
	for p in s.pieces:
		if p.role != "":
			r[p.role] = r.get(p.role, 0) + 1
	return r


func _need(s: Structure, roles: Array) -> void:
	var r := _roles(s)
	print(s.name, ": ", r)
	for role in roles:
		if not r.has(role):
			_fail("%s has no %s" % [s.name, role])


## Every joint has a connection type, and that type holds something: its own shear, or the weaker material's.
func _joints(s: Structure) -> void:
	for p in s.pieces:
		if p.joints.size() != p.neighbours.size():
			_fail("%s: piece %d has %d joints for %d neighbours" % [s.name, p.id, p.joints.size(), p.neighbours.size()])
			return
		for k in p.joints.size():
			var t: int = p.joints[k]
			if t < 0 or t >= Members.JOINT_NAMES.size():
				_fail("%s: piece %d has a joint with no type" % [s.name, p.id])
				return
			var j: Dictionary = Members.JOINTS[Members.JOINT_NAMES[t]]
			var q: Structure.Piece = s.pieces[p.neighbours[k]]
			var shear: float = j.shear
			if shear < 0:
				shear = minf(StructureSolver.STRENGTH[p.mat].shear, StructureSolver.STRENGTH[q.mat].shear)
			if shear <= 0 or not j.has("moment") or not j.has("tension"):
				_fail("%s: a %s joint has no strength" % [s.name, Members.JOINT_NAMES[t]])
				return


func _solver(b: Structure.Builder) -> Array:
	var s := b.finish("test")
	var inside := PackedByteArray()
	inside.resize(s.pieces.size())
	return [s, StructureSolver.new(s.pieces, [[0, s.pieces.size()]], inside)]


## Two columns on footings, masonry of the given role filling the bay between them, and a deck over it all.
func _bay(role: String) -> Array:
	var b := Structure.Builder.new(Vector2.ZERO, 0)
	Members.footing(b, -0.2, -0.2, 4.0, 0.8, 0.6)
	b.with_mat("concrete", func():
		Members.column(b, 0.0, 0.0, 0.0, 0.4, 3.0, 0.4, 1)
		Members.column(b, 3.2, 0.0, 0.0, 0.4, 3.0, 0.4, 1), true)
	Members.masonry(b, role, "brick", true, 0.0, 0.4, 3.2, 0.0, 3.0, 0.4, 4, 3)
	Members.deck(b, 0.0, 0.0, 3.6, 0.4, 3.0, 0.3, 1, 1)
	return _solver(b)


func _init() -> void:
	# Roles per kind of building.
	var list := Buildings.layout(1)
	for s in list:
		_joints(s)
		match s.name:
			"hotel":
				_need(s, ["column", "beam", "deck", "footing", "bearing_wall", "infill"])
			"glass tower":
				_need(s, ["column", "girder", "deck", "footing", "shear_wall"])
	var kinds := {}
	for seed in [1, 2, 3, 4, 5, 6, 7, 8, 42, 1234]:
		var m := Generator.map(seed, 1)
		var kind_of := {}
		for info in m.buildings:
			kind_of[info.name] = info.kind
		for s in m.structures:
			_joints(s)
			var kind: String = kind_of.get(s.name, "")
			if kind == "office" and not kinds.has("office"):
				kinds["office"] = true
				_need(s, ["column", "girder", "beam", "deck"])
			elif kind == "masonry" and not kinds.has("masonry"):
				kinds["masonry"] = true
				_need(s, ["column", "deck", "infill", "beam"])
	print("seeded kinds checked: ", kinds.keys())
	if kinds.size() < 2:
		_fail("no seeded office or masonry building found to check")

	# Infill holds none of the frame: with both columns gone, a deck on infill falls; on a bearing wall it stays.
	for role in ["infill", "bearing_wall"]:
		var r := _bay(role)
		var s: Structure = r[0]
		var solver: StructureSolver = r[1]
		var mask := PackedByteArray()
		mask.resize(s.pieces.size())
		mask.fill(1)
		var whole := solver.failures([0], mask.duplicate())
		var top := -1
		var deck := -1
		for i in s.pieces.size():
			if s.pieces[i].role == role and (top < 0 or s.pieces[i].pos.y > s.pieces[top].pos.y):
				top = i
			if s.pieces[i].role == "deck":
				deck = i
		var on_top := solver.util[top]
		for i in s.pieces.size():
			if s.pieces[i].role == "column":
				mask[i] = 0
		var cut := solver.failures([0], mask)
		print(role, ": intact ", whole.size(), " fall, top course works at ", on_top, "; without its columns the deck ", "falls" if cut.has(deck) else "stands")
		if not whole.is_empty():
			_fail("the %s bay does not stand intact" % role)
		if role == "infill" and not cut.has(deck):
			_fail("a deck stands on infill once its columns are gone")
		if role == "bearing_wall" and cut.has(deck):
			_fail("a deck falls off a bearing wall")
		if role == "infill" and on_top > 0.05:
			_fail("infill carries the deck's weight (top course at %f)" % on_top)

	# A connection lets go on its own: a steel beam between two steel columns, loaded until its bolted shear tabs give
	# but the beam itself is well within its strength. It is released whole (it falls, not overloaded); welded, it holds.
	for joint in ["bolted", "welded"]:
		var b := Structure.Builder.new(Vector2.ZERO, 0)
		b.with_mat("steel", func():
			Members.column(b, 0.0, 0.0, 0.0, 0.3, 4.0, 0.3, 1)
			Members.column(b, 3.3, 0.0, 0.0, 0.3, 4.0, 0.3, 1)
			Members.beam(b, true, 0.3, 3.3, 0.15, 3.5, 0.45, 0.3, joint))
		var r := _solver(b)
		var s: Structure = r[0]
		var solver: StructureSolver = r[1]
		var beam := -1
		for i in s.pieces.size():
			if s.pieces[i].role == "beam":
				beam = i
		var mask := PackedByteArray()
		mask.resize(s.pieces.size())
		mask.fill(1)
		solver.impact = {beam: 500.0}
		var failed := solver.failures([0], mask)
		var gave: Array = solver.broken.values()
		print(joint, ": connections given ", gave, ", beam ", "released" if failed.has(beam) else "held", ", beam works at ", solver.util[beam], ", ", failed.size(), " pieces fall")
		if joint == "bolted":
			if not gave.has("bolted") or not failed.has(beam):
				_fail("an overloaded bolted connection did not let its beam go")
			if solver.util[beam] > 1.0 or solver.over.has(beam):
				_fail("the beam was overloaded itself rather than released whole")
			if failed.size() != 1:
				_fail("the columns fell with the beam's connections")
		elif not gave.is_empty() or failed.has(beam):
			_fail("a welded connection let go under a load it holds")
	quit(0 if ok else 1)
