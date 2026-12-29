extends SceneTree
## Checks the frame check (FrameSolver and its C++ extension, native/):
##  - the extension loads;
##  - built from game pieces, a steel beam on two posts and a steel cantilever bend the way beam theory says, and
##    the posts share the beam's weight;
##  - every building of the classic block and of several seeded maps stands untouched under it (nothing comes loose,
##    nothing is overloaded);
##  - when one ground column of the hotel goes, its weight really moves to the columns beside it, and the hotel
##    doesn't come down for that one column;
##  - how long the analysis takes.
## Exits with an error code if any of it fails.

var f := 0
var fails := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	_check(FrameSolver.available(), "the frame solver extension loads")
	if not FrameSolver.available():
		quit(1)
		return true
	_beams()
	_intact()
	_redistribution()
	print("all passed" if fails == 0 else "%d FAILED" % fails)
	quit(0 if fails == 0 else 1)
	return true


func _piece(mat: String, pos: Vector3, size: Vector3, bolted := false) -> Structure.Piece:
	var p := Structure.Piece.new()
	p.kind = "beam"
	p.mat = mat
	p.pos = pos
	p.size = size
	p.mass = size.x * size.y * size.z * Structure.MATERIALS[mat].density
	p.bolted = bolted
	p.anchored = bolted
	p.bearing = true
	p.role = "column" if bolted else "beam"
	return p


func _join(ps: Array[Structure.Piece], a: int, b: int, joint: String) -> void:
	var t := Members.JOINT_NAMES.find(joint)
	ps[a].neighbours.append(b)
	ps[a].joints.append(t)
	ps[b].neighbours.append(a)
	ps[b].joints.append(t)


## Game pieces against hand calculations: E and the section are the ones the frame check uses for steel.
func _beams() -> void:
	var E: float = FrameSolver.STIFF.steel.E
	var b := 0.3
	var h := 0.6
	var L := 10.0
	var I := b * h * h * h / 12.0
	# A beam on two posts. The beam sits on seats (it turns freely there): a simply supported beam under its own
	# weight, w per metre. Its middle comes down 5 w L^4 / 384 E I.
	var ps: Array[Structure.Piece] = []
	# The posts are centred under the beam's ends, so their tops overlap its ends by 0.4 m.
	ps.append(_piece("steel", Vector3(0.0, 1.0, 0), Vector3(0.8, 2.0, 0.4), true))
	ps.append(_piece("steel", Vector3(L, 1.0, 0), Vector3(0.8, 2.0, 0.4), true))
	ps.append(_piece("steel", Vector3(L / 2, 2.0 + h / 2, 0), Vector3(L, h, b)))
	_join(ps, 0, 2, "bearing")
	_join(ps, 1, 2, "bearing")
	var sv := FrameSolver.new(ps, [[0, 3]])
	var mask := PackedByteArray([1, 1, 1])
	sv.failures([0], mask)
	var w: float = ps[2].mass / L
	# The seats' middles are where the beam is held: 0.2 m in from each end (the posts' tops overlap its ends by
	# 0.4 m), so it spans Ls between them. The frame cuts the beam into segs pieces and measures its bow between the
	# middles of the end segments, a = L / segs / 2 - 0.2 from each seat: deflection there is taken off the middle's.
	var Ls := L - 0.4
	var segs := 8
	var a := L / segs / 2.0 - 0.2
	var dx := func(x: float) -> float: return w * x * (pow(Ls, 3) - 2.0 * Ls * x * x + pow(x, 3)) / (24.0 * E * I)
	var want: float = dx.call(Ls / 2.0) - dx.call(a)
	var got: float = sv.sag[2]
	print("  simply supported: sag %.5f m, beam theory %.5f m; posts carry %.2f and %.2f t of the beam's %.2f t" % [
		got, want, sv.load_of[0], sv.load_of[1], ps[2].mass])
	_check(absf(got - want) / want < 0.2, "a beam on two posts sags as beam theory says (within 20%)")
	var share0: float = sv.load_of[0] - ps[0].mass
	var share1: float = sv.load_of[1] - ps[1].mass
	_check(absf(share0 - ps[2].mass / 2) / ps[2].mass < 0.05 and absf(share1 - ps[2].mass / 2) / ps[2].mass < 0.05,
		"each post carries half the beam's weight")
	_check(sv.util[2] < 1.0 and sv.over.is_empty(), "the beam holds its own weight")
	# A cantilever: the same beam welded to the side of a big steel block bolted to the ground. Its free end comes down
	# w L^4 / 8 E I.
	ps = []
	ps.append(_piece("steel", Vector3(-1.0, 1.5, 0), Vector3(2.0, 3.0, 2.0), true))
	ps.append(_piece("steel", Vector3(L / 2, 3.0 - h / 2, 0), Vector3(L, h, b)))
	_join(ps, 0, 1, "welded")
	sv = FrameSolver.new(ps, [[0, 2]])
	sv.failures([0], PackedByteArray([1, 1]))
	w = ps[1].mass / L
	want = w * pow(L, 4) / (8.0 * E * I)
	got = -sv.disp[1].y
	print("  cantilever: tip down %.5f m, beam theory %.5f m; root at %.0f%% of its strength" % [got, want, sv.util[1] * 100.0])
	_check(absf(got - want) / want < 0.2, "a cantilever's tip comes down as beam theory says (within 20%)")


func _world(seed: int) -> PieceWorld:
	var r := Node3D.new()
	get_root().add_child(r)
	var wd := World.new()
	r.add_child(wd)
	var pw := PieceWorld.new()
	r.add_child(pw)
	var map: Dictionary = Generator.map(seed, 1) if seed != 0 else Generator.classic(1)
	pw.build(wd, map.structures)
	return pw


func _drop(pw: PieceWorld) -> void:
	var r := pw.get_parent()
	r.get_parent().remove_child(r)
	r.free()


## Every building stands untouched under the frame check: nothing comes loose, nothing is overloaded.
func _intact() -> void:
	PieceWorld.check_kind = "frame"
	for seed in [0, 2, 6, 9, 13]:
		var pw := _world(seed)
		var ok: bool = pw.check_in_use() == "frame"
		for k in pw.structures.size():
			pw.dirty[k] = true
		pw.check_support()
		pw.flush_pending()
		var sv := pw.solver as FrameSolver
		var worst := 0.0
		for i in pw.pieces.size():
			worst = maxf(worst, sv.util[i])
		print("  map %d: %d freed, %d overloaded, worst piece at %.0f%% of its strength, analysis %.0f ms (largest system %d unknowns)" % [
			seed, pw.stats.freed, sv.over.size(), worst * 100.0, sv.frame_ms, sv.frame_dofs])
		_check(ok and pw.stats.freed == 0 and sv.over.is_empty(), "map %d stands untouched under the frame check" % seed)
		_drop(pw)


## One ground column of the hotel goes: the columns beside it take its weight, and the hotel stands.
func _redistribution() -> void:
	PieceWorld.check_kind = "frame"
	var pw := _world(0)
	var H: Vector2 = Buildings.SITES.hotel
	var all := pw.ground_columns("hotel", func(_p): return true, 999)
	# The column nearest the middle of the hotel's plan, and the four nearest it.
	all.sort_custom(func(a, b): return Vector2(pw.pieces[a].pos.x, pw.pieces[a].pos.z).distance_to(H) < Vector2(pw.pieces[b].pos.x, pw.pieces[b].pos.z).distance_to(H))
	var cut: int = all[0]
	var c0 := Vector2(pw.pieces[cut].pos.x, pw.pieces[cut].pos.z)
	var near: Array = all.slice(1)
	near.sort_custom(func(a, b): return Vector2(pw.pieces[a].pos.x, pw.pieces[a].pos.z).distance_to(c0) < Vector2(pw.pieces[b].pos.x, pw.pieces[b].pos.z).distance_to(c0))
	near = near.slice(0, 4)
	var sv := pw.solver as FrameSolver
	var before := 0.0
	for i in near:
		before += sv.load_of[i]
	var cut_load: float = sv.load_of[cut]
	var hotel_n := 0
	for s in pw.structures:
		if s.name == "hotel":
			hotel_n = s.pieces.size()
	var p: Structure.Piece = pw.pieces[cut]
	pw.blast(Vector3(p.pos.x, p.pos.y, p.pos.z), 0.6)
	pw.check_support()
	sv = pw.solver as FrameSolver
	var after := 0.0
	for i in near:
		if pw.alive[i]:
			after += sv.load_of[i]
	print("  hotel, one ground column cut (it carried %.0f t): the four beside it carried %.0f t, now %.0f t; %d pieces fall of %d; analysis %.0f ms" % [
		cut_load, before, after, pw.stats.freed, hotel_n, sv.frame_ms])
	_check(not pw.alive[cut] or pw.moving[cut], "the cut column is gone")
	_check(after > before + 0.25 * cut_load, "the columns beside it take on its weight")
	_check(pw.stats.freed < hotel_n / 4, "the hotel doesn't come down for one column")
	_check(sv.frame_ms < 1500.0, "the analysis of the block takes under 1.5 s")
	_drop(pw)
