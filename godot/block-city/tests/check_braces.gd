extends SceneTree
## Checks that braces are real steel members (Members.brace): drawn as straight bars of their real section, with real
## buckling and tension resistances, and carrying load along their axis in both structural checks.
##   capacity    an RHS 200x100x10 brace 5.8 m long buckles at what EN 1993-1-1 6.3.1 gives by hand (about 60 t) and
##               yields pulled at A fy (about 200 t); a flat bar buckles under almost nothing.
##   drawn       every brace piece is drawn and collides as its part of one straight bar along the diagonal, of the
##               section's width, not as a plate.
##   cut         a 9 m steel bay with its right-hand column gone, 10 t of floor on each quarter of its girder: with X
##               braces of SHS 200x200x12.5 its girder and floor stand (the brace
##               from the foot of the left column carries the right end down); with no braces the far end of the
##               girder falls; with braces of flat bar (which can't be pushed) it falls too; with a load past the
##               brace's buckling resistance the brace buckles and the end falls. In the classic check and, where the
##               extension is built, in the frame analysis.
## Exits with an error code if any check fails.

var fails := 0
const BAY := 9.0
const H := 3.5


func _check(cond: bool, what: String) -> void:
	print(("ok    " if cond else "FAIL  ") + what)
	if not cond:
		fails += 1


## A one-storey steel bay BAY wide: a column at the left only (the right one cut away), a girder of four lengths over
## the bay bolted to the column, a floor block on each length of girder weighing `load` tonnes, and X braces of
## `section` (none if "").
func _bay(section: String, load: float) -> Structure:
	var b := Structure.Builder.new(Vector2.ZERO, 0)
	Members.design(b, "steel_braced_x")
	b.with_mat("steel", func():
		Members.column(b, -0.15, 0.0, -0.15, 0.3, H, 0.3, 3))
	var n := 4
	var x0 := -0.15
	var x1 := BAY + 0.15
	var girder := func():
		b.with_mat("steel", func():
			for k in n:
				b.box("beam", x0 + k * (x1 - x0) / n, H, -0.15, (x1 - x0) / n, 0.4, 0.3))
	Members.member(b, "girder", girder, "bolted")
	for k in n:
		var deck := func():
			b.with_mat("concrete", func():
				b.box("board", x0 + k * (x1 - x0) / n, H + 0.4, -0.5, (x1 - x0) / n, 0.2, 1.0, load / ((x1 - x0) / n * 0.2)))
		Members.member(b, "deck", deck, "welded")
	if section != "":
		Members.x_brace(b, true, -0.06, 0.19, BAY - 0.19, 0.0, H, 0.09, 1.0, section)
	return b.finish("bay")


## Runs a check on the bay; returns [failed piece indices, solver].
func _run(s: Structure, frame: bool) -> Array:
	var pieces: Array[Structure.Piece] = s.pieces
	var mask := PackedByteArray()
	mask.resize(pieces.size())
	mask.fill(1)
	var sv: StructureSolver = FrameSolver.new(pieces, [[0, pieces.size()]]) if frame else StructureSolver.new(pieces, [[0, pieces.size()]])
	var failed := sv.failures([0], mask)
	for i in sv.over:
		if not failed.has(i):
			failed.append(i)
	return [failed, sv]


## Whether the far quarter of the girder (or the floor on it) failed.
func _far_end_fell(s: Structure, failed: PackedInt32Array) -> bool:
	for i in failed:
		var p := s.pieces[i]
		if p.role in ["girder", "deck"] and p.pos.x > BAY * 0.7:
			return true
	return false


func _brace_failed(s: Structure, failed: PackedInt32Array) -> bool:
	for i in failed:
		if s.pieces[i].truss:
			return true
	return false


func _init() -> void:
	# Capacity against a hand calculation (EN 1993-1-1 6.3.1, curve a; E 210 GPa, fy 355 MPa).
	var cap := Members.brace_capacity("RHS 200x100x10", "steel_hss", 5.8)
	_check(absf(cap.x - 60.4) < 4.0, "RHS 200x100x10, 5.8 m: buckling resistance %.1f t (hand: 60.4 t)" % cap.x)
	_check(absf(cap.y - 202.7) < 6.0, "RHS 200x100x10: resistance pulled %.1f t (hand: A fy = 202.7 t)" % cap.y)
	var flat := Members.brace_capacity("FL 120x12", "steel_hss", 5.8)
	_check(flat.x < 0.03 * flat.y, "a flat bar buckles at %.2f t, a few per cent of what it holds pulled (%.1f t)" % [flat.x, flat.y])
	var short := Members.brace_capacity("SHS 150x150x10", "steel_hss", 3.0)
	var long := Members.brace_capacity("SHS 150x150x10", "steel_hss", 9.0)
	_check(long.x < short.x * 0.5, "a 9 m brace buckles at under half the load of a 3 m one (%.1f t, %.1f t)" % [long.x, short.x])

	# Drawn as bars.
	var s := _bay("RHS 200x100x10", 2.0)
	var braces := 0
	for p in s.pieces:
		if not p.truss:
			continue
		braces += 1
		var lk := p.look()
		var along := lk.x
		if absf(along.normalized().dot(p.axis) - 1.0) > 1e-3 or absf(along.length() - p.bar.x) > 1e-3:
			_check(false, "a brace piece is not drawn along its diagonal")
			break
		if absf(lk.y.length() - 0.2) > 1e-3 or absf(lk.z.length() - 0.09) > 1e-3:
			_check(false, "a brace piece is drawn %.3f x %.3f, not its section's 0.2 x 0.09" % [lk.y.length(), lk.z.length()])
			break
		if p.ax_comp <= 0.0 or p.ax_tens <= 0.0 or p.section != "RHS 200x100x10" or p.mat != "steel_hss":
			_check(false, "a brace piece lacks its section, material or resistances")
			break
	_check(braces > 0, "the bay's X braces are %d pieces, each drawn as part of one straight bar of its section" % braces)

	for frame in [false, true]:
		if frame and not FrameSolver.available():
			print("frame analysis not built here: classic check only")
			continue
		var how := "frame analysis" if frame else "classic check"
		var braced := _bay("SHS 200x200x12.5", 10.0)
		var r: Array = _run(braced, frame)
		_check(not _far_end_fell(braced, r[0]) and not _brace_failed(braced, r[0]),
			"%s: braced bay with its column cut stands (%d pieces fail)" % [how, (r[0] as PackedInt32Array).size()])
		var sv: StructureSolver = r[1]
		for i in (r[0] as PackedInt32Array):
			var q := braced.pieces[i]
			print("      fails: %s %s at (%.2f, %.2f) crush %.2f bend %.2f shear %.2f axial %.2f util %.2f" % [q.role, q.mat,
				q.pos.x, q.pos.y, sv.crush_r[i], sv.bend_r[i], sv.shear_r[i], sv.axial_r[i], sv.util[i]])
		var worked := 0.0
		for i in braced.pieces.size():
			if braced.pieces[i].truss:
				worked = maxf(worked, sv.axial_r[i])
		_check(worked > 0.02, "%s: the braces carry the cut end (pushed to %.0f%% of their buckling resistance)" % [how, worked * 100])
		var bare := _bay("", 10.0)
		r = _run(bare, frame)
		_check(_far_end_fell(bare, r[0]), "%s: the same bay without braces loses the girder's far end" % how)
		var flats := _bay("FL 120x12", 10.0)
		r = _run(flats, frame)
		_check(_far_end_fell(flats, r[0]) or _brace_failed(flats, r[0]),
			"%s: braces of flat bar, which buckle under almost nothing, don't hold it" % how)
		var heavy := _bay("SHS 200x200x12.5", 60.0)
		r = _run(heavy, frame)
		_check(_brace_failed(heavy, r[0]), "%s: 60 t on each length of floor buckles the brace" % how)
	if fails > 0:
		push_error("%d brace checks failed" % fails)
		quit(1)
	else:
		print("braces: real sections, drawn as bars, carrying load along their axis and buckling past their resistance")
		quit(0)
