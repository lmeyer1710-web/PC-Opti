extends SceneTree
## Checks the member mechanics (scripts/member_checks.gd, solver.gd, frame_solver.gd, pieces.gd):
##   buckling        a steel column braced by girders at every storey keeps its strength; with the girders of two storeys
##                   gone it is free to bow three storeys high, keeps far less against buckling (chi), and a load it
##                   carried braced buckles it, kinking halfway up. The frame check finds the same and adds its lean.
##   curve           the buckling curve gives what Eurocode 3 tabulates for a steel column on curve b.
##   punching        a concrete slab on a column's head holds its own weight; a heavy floor landing on it punches it
##                   through and the slab lets go of the column. A column standing on the slab over the one below passes
##                   its load through the slab without punching it. The frame check punches it too.
##   hanging         three concrete columns 8 m apart under a tied floor: with the middle one gone the floor hangs between the
##                   outer two as a cable, sagging most in the middle; plain concrete (no bars) can't, and falls; nor
##                   can a floor reaching out past its last column (a cantilever, not a span).
##   grain           timber lying flat is pressed across its grain and keeps a third of its crushing strength there; a
##                   post standing on end keeps it all.
##   damage builds   a column worked hard and hit again and again by landing weight takes damage each time, more each
##                   time, until it gives; the first check after the block is built only records how hard it works.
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


func _all(n: int) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(n)
	m.fill(1)
	return m


func _solver(b: Structure.Builder, frame := false) -> Array:
	var s := b.finish("test")
	var inside := PackedByteArray()
	inside.resize(s.pieces.size())
	var sv: StructureSolver
	if frame:
		sv = FrameSolver.new(s.pieces, [[0, s.pieces.size()]], inside)
	else:
		sv = StructureSolver.new(s.pieces, [[0, s.pieces.size()]], inside)
	return [s, sv]


## Two steel columns, each three storeys of 3.5 m in three stacked pieces, girders between them at every floor, a slab
## on top.
func _tower() -> Structure.Builder:
	var b := Structure.Builder.new(Vector2.ZERO, 0)
	b.with_mat("steel", func():
		Members.column(b, 0.0, 0.0, 0.0, 0.25, 10.5, 0.25, 3)
		Members.column(b, 4.25, 0.0, 0.0, 0.25, 10.5, 0.25, 3)
		for k in 3:
			Members.girder(b, true, 0.25, 4.25, 0.125, 3.5 * (k + 1) - 0.01, 0.4, 0.25, "welded"), true)
	b.with_mat("concrete", func():
		Members.deck(b, -0.5, -1.0, 5.5, 2.25, 10.5, 0.25, 1, 1))
	return b


func _pieces_by(s: Structure, role: String) -> Array:
	var out: Array = []
	for i in s.pieces.size():
		if s.pieces[i].role == role:
			out.append(i)
	out.sort_custom(func(a, c): return s.pieces[a].pos.y < s.pieces[c].pos.y)
	return out


func _buckling(frame: bool) -> void:
	var tag := "frame " if frame else ""
	var r := _solver(_tower(), frame)
	var s: Structure = r[0]
	var sv: StructureSolver = r[1]
	var n := s.pieces.size()
	var cols: Array = []
	for i in _pieces_by(s, "column"):
		if s.pieces[i].pos.x < 1.0:
			cols.append(i)
	var girders := _pieces_by(s, "girder")
	var deck: int = _pieces_by(s, "deck")[0]
	var mid: int = cols[1]
	sv.failures([0], _all(n))
	var braced_len := sv.eff_len[mid]
	var braced_chi := sv.chi_of[mid]
	print("%sbuckling: braced, the middle storey's column piece bows %.2f m, keeps %.2f against buckling (as built: %.2f)" % [tag, braced_len, braced_chi, sv.design_chi[mid]])
	_check(absf(braced_len - 3.5) < 0.6 and braced_chi > 0.999, tag + "a column braced at every storey keeps its strength")
	# The girders of the two lower floors gone: the column is free to bow three storeys high.
	var mask := _all(n)
	mask[girders[0]] = 0
	mask[girders[1]] = 0
	sv.failures([0], mask.duplicate())
	var free_len := sv.eff_len[mid]
	var free_chi := sv.chi_of[mid]
	var used := sv.buckle_r[mid]
	print("%sbuckling: two floors' girders gone, it bows %.2f m and keeps %.2f; works at %.2f against buckling" % [tag, free_len, free_chi, used])
	_check(free_len > 9.5, tag + "with two floors' girders gone the column is free to bow three storeys")
	_check(free_chi < 0.75, tag + "three storeys high it keeps far less against buckling")
	# A heavy floor landing on the slab: braced it holds, free it buckles, kinking halfway up.
	var load := 380.0
	sv.impact = {deck: load}
	var braced_fail := sv.failures([0], _all(n)).has(mid) or sv.over.has(mid)
	var braced_u := sv.util[mid]
	sv.impact = {deck: load}
	var gone := sv.failures([0], mask.duplicate())
	var free_fail := false
	for i in cols:
		free_fail = free_fail or gone.has(i)
	print("%sbuckling: %d t landing: braced works at %.2f (%s), free %s" % [tag, int(load), braced_u, "gives" if braced_fail else "holds",
		"buckles" if free_fail else "holds"])
	_check(not braced_fail, tag + "braced, the column carries the landing floor")
	_check(free_fail, tag + "free to bow three storeys, the same load buckles it")
	if not frame:
		var kinked := false
		for i in cols:
			if sv.fail_at.has(i) and absf((sv.fail_at[i] as Vector3).y - s.pieces[i].pos.y) < 0.2:
				kinked = true
		_check(kinked, "a buckled column gives halfway up its piece, not at a joint")


func _curve() -> void:
	# Eurocode 3 table 6.1 / figure 6.4, curve b (alpha 0.34): lambda-bar 1.0 -> chi 0.597, 0.5 -> 0.884, 2.0 -> 0.207.
	var a := MemberChecks.chi(1.0, "steel")
	var b := MemberChecks.chi(0.5, "steel")
	var c := MemberChecks.chi(2.0, "steel")
	print("curve: steel chi at 0.5 / 1.0 / 2.0: %.3f %.3f %.3f (Eurocode 3 curve b: 0.884 0.597 0.207)" % [b, a, c])
	_check(absf(a - 0.597) < 0.005 and absf(b - 0.884) < 0.005 and absf(c - 0.207) < 0.005, "the steel curve matches Eurocode 3's curve b")
	_check(MemberChecks.chi(0.15, "concrete") == 1.0, "a stocky member keeps all its strength")


## A concrete column with a slab resting on its head.
func _slab(column_above := false) -> Structure.Builder:
	var b := Structure.Builder.new(Vector2.ZERO, 0)
	b.with_mat("concrete", func():
		Members.column(b, -0.2, 0.0, -0.2, 0.4, 3.0, 0.4, 1)
		Members.deck(b, -1.2, -1.2, 2.4, 2.4, 3.0, 0.2, 1, 1)
		if column_above:
			Members.column(b, -0.2, 3.2, -0.2, 0.4, 3.0, 0.4, 1), true)
	return b


func _punching(frame: bool) -> void:
	var tag := "frame " if frame else ""
	var r := _solver(_slab(), frame)
	var s: Structure = r[0]
	var sv: StructureSolver = r[1]
	var deck: int = _pieces_by(s, "deck")[0]
	var col: int = _pieces_by(s, "column")[0]
	var cap: float = sv.punch_pair.get(mini(deck, col) * 1000003 + maxi(deck, col), 0.0)
	sv.failures([0], _all(s.pieces.size()))
	var quiet := sv.broken.is_empty() and sv.punched.is_empty()
	print("%spunching: the ring round the column's head holds %.0f t; under its own weight the slab works at %.2f of it" % [tag, cap, sv.punch_r[deck]])
	_check(cap > 0.0, tag + "a slab on a column's head is checked for punching")
	_check(quiet, tag + "under its own weight the slab holds on its column")
	sv.impact = {deck: cap * 1.6}
	sv.failures([0], _all(s.pieces.size()))
	var key := mini(deck, col) * 1000003 + maxi(deck, col)
	var went := sv.broken.has(key)
	print("%spunching: %.0f t landing on it: %s" % [tag, cap * 1.6, "punched through" if went else "holds"])
	_check(went, tag + "a heavy floor landing on the slab punches it off its column")
	# A column standing on the slab, over the one below, carrying far more than the ring holds.
	var r2 := _solver(_slab(true), frame)
	var s2: Structure = r2[0]
	var sv2: StructureSolver = r2[1]
	var cols := _pieces_by(s2, "column")
	sv2.impact = {cols[1]: cap * 3.0}
	sv2.failures([0], _all(s2.pieces.size()))
	print("%spunching: a column above passing %.0f t down through the slab: %s" % [tag, cap * 3.0, "punched" if not sv2.broken.is_empty() else "holds"])
	_check(sv2.broken.is_empty(), tag + "a column standing on the slab passes its load through without punching it")


## Three concrete columns 8 m apart under a floor (a run of 1 m deck panels cast together), well tied in.
func _row(bars: bool, tie := "robust") -> Structure.Builder:
	var b := Structure.Builder.new(Vector2.ZERO, 0)
	Members.design(b, "rc_frame", tie)
	b.with_mat("concrete", func():
		for k in 3:
			Members.column(b, 8.0 * k - 0.2, 0.0, -0.2, 0.4, 3.5, 0.4, 1)
		Members.member(b, "deck", func():
			for x in 17:
				b.box("board", -0.5 + x, 3.5, -0.5, 1.0, 0.25, 1.0), "cast"), true)
	if not bars:
		b.rebar = 0.0
		for p in b.pieces:
			if p.role == "deck":
				p.rebar = 0.0
	return b


func _hanging() -> void:
	var r := _solver(_row(true))
	var s: Structure = r[0]
	var sv: StructureSolver = r[1]
	var n := s.pieces.size()
	var cols := []
	for i in _pieces_by(s, "column"):
		cols.append(i)
	cols.sort_custom(func(a, c): return s.pieces[a].pos.x < s.pieces[c].pos.x)
	var mask := _all(n)
	mask[cols[1]] = 0
	var failed := sv.failures([0], mask.duplicate())
	var mid := -1
	var held := 0
	for i in n:
		if s.pieces[i].role == "deck":
			if absf(s.pieces[i].pos.x - 8.0) < 0.1:
				mid = i
			if not failed.has(i):
				held += 1
	print("hanging: middle column gone, %d of 17 floor panels hold, %d hang; middle sags %.2f m" % [held, sv.hanging.size(), sv.hang_sag[mid]])
	_check(held == 17 and not sv.hanging.is_empty(), "a tied floor hangs between the columns either side of a lost one")
	_check(sv.hang_sag[mid] > 0.3, "it drapes, most in the middle")
	sv.hang_on = false
	var stiff := sv.failures([0], mask.duplicate())
	print("hanging: with hanging off, %d panels fall" % stiff.size())
	_check(stiff.size() > 0, "without hanging the floor beyond its span falls (it is the hanging that holds it)")
	# Plain concrete: nothing runs through to hang it.
	var r2 := _solver(_row(false))
	var s2: Structure = r2[0]
	var sv2: StructureSolver = r2[1]
	var plain := sv2.failures([0], mask.duplicate())
	print("hanging: plain concrete floor, %d panels fall" % plain.size())
	_check(plain.size() > 0 and sv2.hanging.is_empty(), "a floor with no bars can't hang")
	# The last column gone instead: the floor reaches out past its last support, a cantilever, and doesn't hang.
	var mask3 := _all(n)
	mask3[cols[2]] = 0
	var r3 := _solver(_row(true))
	var sv3: StructureSolver = r3[1]
	var out := sv3.failures([0], mask3)
	print("hanging: end column gone, %d panels fall, %d hang" % [out.size(), sv3.hanging.size()])
	_check(out.size() > 0 and sv3.hanging.is_empty(), "a floor reaching out past its last column falls rather than hangs")


func _grain() -> void:
	var b := Structure.Builder.new(Vector2.ZERO, 0)
	b.with_mat("wood", func():
		b.box("post", 0.0, 0.0, 0.0, 0.2, 2.5, 0.2)
		b.box("beam", -1.0, 2.5, -0.1, 2.2, 0.3, 0.2), true)
	var r := _solver(b)
	var sv: StructureSolver = r[1]
	print("grain: post keeps %.2f of its crushing strength, the beam lying on it %.2f" % [sv.crush_k[0], sv.crush_k[1]])
	_check(sv.crush_k[0] == 1.0 and absf(sv.crush_k[1] - MemberChecks.GRAIN_ACROSS) < 1e-6, "timber lying flat is pressed across its grain")


func _damage_builds() -> void:
	var b := Structure.Builder.new(Vector2.ZERO, 0)
	b.with_mat("concrete", func():
		Members.column(b, -0.15, 0.0, -0.15, 0.3, 3.0, 0.3, 1)
		Members.deck(b, -1.0, -1.0, 2.0, 2.0, 3.0, 0.2, 1, 1))
	var s := b.finish("test")
	var list: Array[Structure] = [s]
	var pw := PieceWorld.new()
	pw.threaded = false
	top.add_child(pw)
	pw.build(top.get_child(0), list)
	var col := -1
	var deck := -1
	for i in pw.pieces.size():
		if pw.pieces[i].role == "column":
			col = i
		elif pw.pieces[i].role == "deck":
			deck = i
	# What it crushes under, from the solver's figures; each blow works it at about 85 per cent.
	var cap: float = StructureSolver.STRENGTH.concrete.crush * 0.3 * 0.3
	pw.dirty[0] = true
	pw.check_support()
	var d0 := pw.damage[col]
	var hits := 0
	var trace: Array = []
	for k in 12:
		pw.impact_load.clear()
		pw.dirty[0] = true
		pw.check_support()
		pw.impact_load[col] = cap * 0.85
		pw.dirty[0] = true
		pw.check_support()
		pw.flush_pending()
		hits += 1
		trace.append(snappedf(pw.damage[col], 0.01))
		if not pw._still(col):
			break
	pw.impact_load.clear()
	print("damage builds: column damage after each blow %s; %s after %d blows" % [trace, "gave" if not pw._still(col) else "still standing", hits])
	_check(d0 == 0.0, "the first check only records how hard each piece works")
	_check(trace.size() >= 2 and trace[1] > trace[0] and trace[0] > 0.0, "each blow near its limit leaves the column more damaged")
	_check(not pw._still(col), "hammered again and again, the column gives in the end")
	_check(pw.fatigued > 0, "the block counts what took damage this way")
	pw.queue_free()


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	_curve()
	_buckling(false)
	_punching(false)
	_hanging()
	_grain()
	_damage_builds()
	if FrameSolver.available():
		_buckling(true)
		_punching(true)
	else:
		print("frame check extension not built: frame parts skipped")
	quit(0 if ok else 1)
	return true
