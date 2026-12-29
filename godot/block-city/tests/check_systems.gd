extends SceneTree
## Checks the buildings' structural systems (members.gd, Dec 29): each classic building is built the way its kind is
## (the hotel's concrete frame with transfer girders over the shop windows and grade beams between its footings, the
## office tower's steel frame on base plates and splices round its core with steel floor beams on shear tabs, the car
## park's grade beams, the warehouse's and church's bearing walls, lintels and timber roofs); the seeds give offices
## of all three systems (moment frame, X braces, chevrons), each brace on gussets, and buildings of every redundancy,
## and every one of those maps stands untouched with no new member overlapping anything; concrete members carry their
## bars; reinforced concrete hangs on, cracked, where plain concrete of the same size lets go, until its bars yield;
## a well tied building's connections hold where a minimally connected one's tear; and the frame model (for the
## frame-analysis solver) has an element for every member and a connection of the right kind between them.
## Exits with an error code if not.

var ok := true
var holder: Node3D
var world: World
var queue: Array = []
var f := 0


func _fail(msg: String) -> void:
	push_error(msg)
	ok = false


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)
	_classic()
	_rebar()
	_ties()
	_seeds()


func _count(s: Structure, role: String) -> int:
	return s.pieces.filter(func(p): return p.role == role).size()


func _joints(s: Structure) -> Dictionary:
	var j := {}
	for p in s.pieces:
		for t in p.joints:
			var n: String = Members.JOINT_NAMES[t]
			j[n] = j.get(n, 0) + 1
	return j


func _classic() -> void:
	var by := {}
	for s in Buildings.layout(1):
		by[s.name] = s
	var want := {"hotel": "rc_frame_masonry", "glass tower": "steel_core", "garage": "rc_flat_slab", "warehouse": "bearing_masonry", "church": "bearing_stone"}
	for n in want:
		var s: Structure = by[n]
		print("%s: %s (%s), %s; %s" % [n, s.system, s.redundancy, s.foundation, Members.describe(s)])
		if s.system != want[n]:
			_fail("%s is %s, not %s" % [n, s.system, want[n]])
		if not Members.SYSTEMS.has(s.system):
			_fail("%s's system %s is not described" % [n, s.system])
	var hotel: Structure = by["hotel"]
	if _count(hotel, "transfer") != 12:
		_fail("the hotel has %d transfer girder pieces, not 12" % _count(hotel, "transfer"))
	if _count(hotel, "grade_beam") < 10:
		_fail("the hotel has only %d grade beam pieces" % _count(hotel, "grade_beam"))
	var tower: Structure = by["glass tower"]
	var tj := _joints(tower)
	print("glass tower joints: ", tj)
	for k in ["base_plate", "splice", "shear_tab"]:
		if tj.get(k, 0) == 0:
			_fail("the glass tower has no %s connections" % k)
	if tower.redundancy != "robust" or tower.pieces[0].tie <= 1.0:
		_fail("the glass tower is not tied through")
	if _count(by["garage"], "grade_beam") < 20:
		_fail("the car park's pads are not tied by grade beams")
	for n in ["warehouse", "church"]:
		var s: Structure = by[n]
		for r in ["bearing_wall", "lintel", "joist"]:
			if _count(s, r) == 0:
				_fail("the %s has no %s" % [n, r])
	# Bars in every concrete member, by role.
	for s in by.values():
		for p in s.pieces:
			if p.role != "" and Structure.family(p.mat) == "concrete" and p.rebar < 0.0:
				_fail("%s: a concrete %s has no reinforcing set" % [s.name, p.role])
				break
			if p.role == "column" and p.mat == "concrete" and absf(p.rebar - Members.REBAR.column) > 1e-6:
				_fail("%s: a concrete column has rebar %.3f" % [s.name, p.rebar])
				break
	# The frame model of the tower.
	var fm := Members.frame_model(tower)
	var kinds := {}
	for c in fm.connections:
		kinds[c.joint] = kinds.get(c.joint, 0) + 1
	var roles := {}
	for e in fm.elements:
		roles[e.role] = roles.get(e.role, 0) + 1
		if e.area <= 0.0 or e.length <= 0.0 or e.modulus <= 0.0:
			_fail("frame model: a %s element has no size" % e.role)
			break
	print("glass tower frame model: %d elements %s, %d connections %s" % [fm.elements.size(), roles, fm.connections.size(), kinds])
	for k in ["base_plate", "splice", "shear_tab", "cast"]:
		if kinds.get(k, 0) == 0:
			_fail("frame model: the tower has no %s connection" % k)
	if roles.get("column", 0) < 100 or roles.get("beam", 0) != 80:
		_fail("frame model: the tower's columns or floor beams are missing")


## A column carrying a load that works it to 40% of its strength, damaged by a blast: plain concrete lets go once
## cracked; reinforced concrete hangs on its bars, until they yield.
func _rebar() -> void:
	var results := {}
	for case in [["plain", 0.0, 0.75], ["reinforced", -1.0, 0.75], ["reinforced, past yield", -1.0, 0.95]]:
		var b := Structure.Builder.new(Vector2.ZERO, 0)
		b.rebar = case[1]
		b.with_mat("concrete", func():
			Members.column(b, -0.25, 0, -0.25, 0.5, 3.0, 0.5, 1)
			b.box("block", -0.25, 3.0, -0.25, 0.5, 1.0, 0.5, 0.4 * 1800.0 * 0.25 / 0.25), true)
		var s := b.finish("rebar test")
		var inside := PackedByteArray()
		inside.resize(s.pieces.size())
		var sv := StructureSolver.new(s.pieces, [[0, s.pieces.size()]], inside)
		var mask := PackedByteArray()
		mask.resize(s.pieces.size())
		mask.fill(1)
		var dmg := PackedFloat32Array()
		dmg.resize(s.pieces.size())
		dmg[0] = case[2]
		sv.run([0], mask, dmg)
		var gone := sv.result.has(0)
		results[case[0]] = gone
		print("%s column (rebar %.3f) at damage %.2f: strength %.2f, %s" % [case[0], s.pieces[0].rebar, case[2], sv._strength(0), "gives" if gone else "holds"])
	if not results["plain"]:
		_fail("a cracked plain concrete column held")
	if results["reinforced"]:
		_fail("a cracked reinforced column did not hang on its bars")
	if not results["reinforced, past yield"]:
		_fail("a reinforced column held after its bars yielded")


## A steel beam on shear tabs left hanging off one column when the one at its far end goes: loaded more and more, the
## connection of a minimally connected building tears first; a well tied one's never tears before it.
func _ties() -> void:
	var torn := {}
	for red in ["minimal", "robust"]:
		torn[red] = -1.0
		for k in 40:
			var load := 0.25 * (k + 1)
			var b := Structure.Builder.new(Vector2.ZERO, 0)
			Members.design(b, "steel_braced_x", red)
			b.with_mat("steel", func():
				Members.column(b, -0.15, 0, -0.15, 0.3, 3.0, 0.3, 1)
				Members.column(b, 3.15, 0, -0.15, 0.3, 3.0, 0.3, 1)
				Members.beam(b, true, 0.15, 3.15, 0.0, 3.0, 0.3, 0.2), true)
			b.with_mat("concrete", func(): b.box("block", 2.6, 3.0, -0.1, 0.4, 0.2, 0.2, load / 0.016))
			var s := b.finish("tie test")
			var inside := PackedByteArray()
			inside.resize(s.pieces.size())
			var sv := StructureSolver.new(s.pieces, [[0, s.pieces.size()]], inside)
			var mask := PackedByteArray()
			mask.resize(s.pieces.size())
			mask.fill(1)
			mask[1] = 0   # the far column is gone
			sv.run([0], mask)
			if not sv.broken.is_empty():
				torn[red] = load
				break
	print("beam left on one shear tab tears at %.2f t (minimal connections), %.2f t (tied through)" % [torn.minimal, torn.robust])
	if torn.minimal < 0.0:
		_fail("a minimal shear tab never tore")
	elif torn.robust >= 0.0 and torn.robust <= torn.minimal:
		_fail("a tied-through connection tore no later than a minimal one")


## Seeds giving offices of each system and buildings of each redundancy; their maps checked as check_seeds does.
func _seeds() -> void:
	var need := {"steel_moment": -1, "steel_braced_x": -1, "steel_braced_chevron": -1, "robust": -1, "minimal": -1}
	var sd := 1
	while sd < 400 and need.values().has(-1):
		var m := Generator.map(sd, 1)
		for bi in m.buildings:
			for key in [bi.system, bi.redundancy]:
				if need.has(key) and need[key] < 0:
					need[key] = sd
		sd += 1
	print("seeds for each system and redundancy: ", need)
	for key in need:
		if need[key] < 0:
			_fail("no seed under 400 gives a %s building" % key)
		elif not queue.has(need[key]):
			queue.append(need[key])


func _new_overlaps(s: Structure) -> int:
	const NEW := ["brace", "grade_beam", "transfer", "lintel", "pile", "raft", "retaining_wall"]
	var count := 0
	for i in s.pieces.size():
		var p: Structure.Piece = s.pieces[i]
		if not (p.role in NEW):
			continue
		for j in s.pieces.size():
			if j == i:
				continue
			var q: Structure.Piece = s.pieces[j]
			if q.member == p.member and q.role == p.role:
				continue
			var gap := (p.size + q.size) / 2 - (p.pos - q.pos).abs()
			if gap.x > 0.02 and gap.y > 0.02 and gap.z > 0.02:
				count += 1
				if count <= 4:
					print("    overlap in %s: %s %s at %s and %s %s %s at %s" % [s.name, p.role, p.mat, p.pos, q.role, q.mat, q.kind, q.pos])
	return count


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	if queue.is_empty():
		quit(0 if ok else 1)
		return true
	var seed: int = queue.pop_front()
	var m := Generator.map(seed, 1)
	var over := 0
	var braces := 0
	for s in m.structures:
		over += _new_overlaps(s)
		for p in s.pieces:
			if p.role == "brace":
				braces += 1
				for k in p.joints.size():
					var q: Structure.Piece = s.pieces[p.neighbours[k]]
					if q.member != p.member and q.role != "" and Members.JOINT_NAMES[p.joints[k]] != "gusset":
						_fail("seed %d: a brace is fixed to a %s by %s, not a gusset" % [seed, q.role, Members.JOINT_NAMES[p.joints[k]]])
						break
	var pw := PieceWorld.new()
	holder.add_child(pw)
	pw.build(world, m.structures)
	world.dig(m.pits)
	var mask := pw._still_mask()
	var fall := 0
	for r in pw.ranges.size():
		fall += pw.solver._support_pass(pw.ranges[r][0], pw.ranges[r][1], mask).size()
	pw.check_support()
	pw.flush_pending()
	var line: Array = m.buildings.map(func(bi): return "%s (%s)" % [bi.label, bi.frame])
	print("seed %d: %s; %d brace pieces; %d unsupported, %d freed, %d overloaded, %d overlaps" % [seed, ", ".join(line), braces, fall, pw.stats.freed, pw.solver.over.size(), over])
	if fall > 0 or pw.stats.freed > 0 or not pw.solver.over.is_empty() or over > 0:
		_fail("seed %d does not stand untouched" % seed)
	pw.queue_free()
	return false
