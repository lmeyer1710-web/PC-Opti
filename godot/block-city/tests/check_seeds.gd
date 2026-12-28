extends SceneTree
## Checks maps made from seeds: the same seed always gives the same map; each has one to three buildings; no two pieces
## of a building overlap; and every map stands untouched (nothing found unsupported, nothing comes loose or is
## overloaded). Exits with an error code if any seed fails.

const SEEDS := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 42, 1234, 99991, 271828]

var f := 0
var k := 0
var bad := 0
var holder: Node3D
var world: World


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _sig(m: Dictionary) -> String:
	var h := 0
	var n := 0
	for s in m.structures:
		for p in s.pieces:
			n += 1
			h = (h * 31 + hash([p.mat, p.kind, snappedf(p.pos.x, 0.001), snappedf(p.pos.y, 0.001), snappedf(p.pos.z, 0.001), snappedf(p.size.x, 0.001), snappedf(p.size.y, 0.001), snappedf(p.size.z, 0.001), p.paint])) & 0x7FFFFFFF
	return "%d:%d" % [n, h]


func _overlaps(s: Structure) -> int:
	var count := 0
	for i in s.pieces.size():
		var p: Structure.Piece = s.pieces[i]
		for j in range(i + 1, s.pieces.size()):
			var q: Structure.Piece = s.pieces[j]
			var gap := (p.size + q.size) / 2 - (p.pos - q.pos).abs()
			if gap.x > 0.02 and gap.y > 0.02 and gap.z > 0.02:
				count += 1
				if count <= 4:
					print("    overlap in %s: %s %s at %s and %s %s at %s" % [s.name, p.mat, p.kind, p.pos, q.mat, q.kind, q.pos])
	return count


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	if k >= SEEDS.size():
		print("seeds failing: ", bad)
		quit(1 if bad > 0 else 0)
		return true
	var seed: int = SEEDS[k]
	k += 1
	var m := Generator.map(seed, 1)
	var again := Generator.map(seed, 1)
	var problems: Array = []
	if _sig(m) != _sig(again):
		problems.append("not the same map twice")
	if m.buildings.size() < 1 or m.buildings.size() > 3:
		problems.append("%d buildings" % m.buildings.size())
	var over := 0
	for s in m.structures:
		over += _overlaps(s)
	if over > 0:
		problems.append("%d overlapping pairs" % over)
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
	if fall > 0 or pw.stats.freed > 0 or not pw.solver.over.is_empty():
		problems.append("%d unsupported, %d freed, %d overloaded" % [fall, pw.stats.freed, pw.solver.over.size()])
		var shown := 0
		for i in pw.solver.over:
			if shown < 4:
				var p: Structure.Piece = pw.pieces[i]
				print("    overloaded: %s %s %s at %s size %s" % [pw.structures[pw.owner_of[i]].name, p.mat, p.kind, p.pos, p.size])
				shown += 1
	var kinds := ", ".join(m.buildings.map(func(b): return "%s %s (%d storeys%s)" % [b.label, b.kind, b.storeys, ", %d below" % b.basement if b.basement > 0 else ""]))
	print("seed %d: %d pieces; %s%s" % [seed, pw.pieces.size(), kinds, "" if problems.is_empty() else "  FAILED: " + "; ".join(problems)])
	if not problems.is_empty():
		bad += 1
	pw.queue_free()
	return false
