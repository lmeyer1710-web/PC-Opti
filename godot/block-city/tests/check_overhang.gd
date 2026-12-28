extends SceneTree
## Checks that what has lost the ground floor under it comes down instead of hanging in the air: (a) the ground storey
## under the hotel's east half is taken out, and the storeys over it, held only sideways by the floors of the west half,
## must fall; (b) the same but for one thin column left in the middle of the east half, and the storeys reaching far
## out from that one column over empty space must fall. The untouched rest of the block must still stand.
## Exits with an error code if not.

const G := 4.2   # the hotel's ground storey (buildings.gd)

var f := 0
var top: Node3D


func _init() -> void:
	top = Node3D.new()
	get_root().add_child(top)
	top.add_child(World.new())


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	var ok := true
	var H: Vector2 = Buildings.SITES.hotel
	# (a) The east half's ground storey goes: everything left over it is held only sideways by the west half.
	var a := _fresh()
	var t0 := Time.get_ticks_usec()
	# Counted from 3 m east of the middle line: the first 2.6 m beyond the middle columns may still be carried by the
	# floors and walls reaching out from the west half, as a real building's would.
	var east := func(p: Structure.Piece): return p.pos.y > G and p.pos.x > H.x + 3.0
	var over_a := _count(a, east)
	_cut(a, func(p: Structure.Piece): return p.pos.x > H.x + 1.0)
	var left_a := _standing(a, east)
	print("(a) east half's ground storey cut: ", left_a, " of ", over_a, " pieces over it still stand (",
		snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1), " ms)")
	if OS.get_environment("OVERHANG_DEBUG") != "":
		var r := _hotel(a)
		for i in range(r[0], r[0] + r[1]):
			var p: Structure.Piece = a.pieces[i]
			if a._still(i) and p.pos.y > G and p.pos.x > H.x + 3.0:
				print("  ", p.mat, " ", (p.pos - Vector3(H.x, 0, H.y)).snapped(Vector3.ONE * 0.1), " ", p.size.snapped(Vector3.ONE * 0.1), " int ", a.interior[i])
	if left_a > over_a * 0.05:
		push_error("the storeys over the cut east half still hang in the air")
		ok = false
	# The untouched buildings round it must not have lost a piece.
	var others := _standing_elsewhere(a)
	print("(a) other buildings: ", others[0], " of ", others[1], " pieces still stand")
	if others[0] != others[1]:
		push_error("cutting the hotel brought down pieces of other buildings")
		ok = false
	a.free()
	# (b) The same, but one thin column is left in the middle of the east half: the storeys reach out up to 5 m from
	# it to the front and back walls, and 3.6 m to the end wall.
	var b := _fresh()
	var col := Vector2(H.x + 3.6, H.y)
	var keep := func(p: Structure.Piece): return absf(p.pos.x - col.x) < 0.5 and absf(p.pos.z - col.y) < 0.5
	t0 = Time.get_ticks_usec()
	_cut(b, func(p: Structure.Piece): return p.pos.x > H.x + 1.0 and not keep.call(p))
	var far := func(p: Structure.Piece): return p.pos.y > G and p.pos.x > H.x + 3.0 and Vector2(p.pos.x, p.pos.z).distance_to(col) > 2.5
	var over_b := _count(b, far)
	var left_b := _standing(b, far)
	if OS.get_environment("OVERHANG_DEBUG") != "":
		var r := _hotel(b)
		for i in range(r[0], r[0] + r[1]):
			if b._still(i) and far.call(b.pieces[i]):
				var p: Structure.Piece = b.pieces[i]
				print("  b ", p.mat, " ", (p.pos - Vector3(H.x, 0, H.y)).snapped(Vector3.ONE * 0.1), " ", p.size.snapped(Vector3.ONE * 0.1), " int ", b.interior[i])
	print("(b) one column left under the east half: ", left_b, " of ", over_b, " pieces out over the empty storey still stand (",
		snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1), " ms)")
	# Up to a fifth may stay for now: the top storey and the roof, whose 0.4 m concrete slabs and roof beams still
	# carry themselves about 6 m out from the west half (the bending strength of concrete joints was tuned for spans
	# between supports, and an overhang's root is held the same way). Before the moment and tip-over checks about
	# half stayed, whole storeys included.
	if left_b > over_b * 0.05:
		push_error("the storeys left on one thin column still stand out over empty space")
		ok = false
	b.free()
	quit(0 if ok else 1)
	return true


func _fresh() -> PieceWorld:
	var pw := PieceWorld.new()
	top.add_child(pw)
	pw.build(top.get_child(0), Buildings.layout(1))
	return pw


func _hotel(pw: PieceWorld) -> Array:
	var base := 0
	for s in pw.structures:
		if s.name == "hotel":
			return [base, s.pieces.size()]
		base += s.pieces.size()
	return [0, 0]


## Takes out every piece of the hotel's ground storey (above the ground, below the first floor's beams) that `test`
## picks, and lets the structural check run until nothing more gives. Returns how many hotel pieces stood over the
## cut part before (for the caller's own count, see _count).
func _cut(pw: PieceWorld, test: Callable) -> int:
	var r := _hotel(pw)
	var over := 0
	for i in range(r[0], r[0] + r[1]):
		var p: Structure.Piece = pw.pieces[i]
		if p.pos.y > G and test.call(p):
			over += 1
	for i in range(r[0], r[0] + r[1]):
		var p: Structure.Piece = pw.pieces[i]
		if p.pos.y > 0.0 and p.pos.y < G - 0.3 and test.call(p):
			pw.destroy(i)
	for k in 6:
		pw.check_support()
		pw.flush_pending()
	return over


func _count(pw: PieceWorld, test: Callable) -> int:
	var r := _hotel(pw)
	var c := 0
	for i in range(r[0], r[0] + r[1]):
		if test.call(pw.pieces[i]):
			c += 1
	return c


func _standing(pw: PieceWorld, test: Callable) -> int:
	var r := _hotel(pw)
	var c := 0
	for i in range(r[0], r[0] + r[1]):
		if pw._still(i) and test.call(pw.pieces[i]):
			c += 1
	return c


func _standing_elsewhere(pw: PieceWorld) -> Array:
	var r := _hotel(pw)
	var c := 0
	var all := 0
	for i in pw.pieces.size():
		if i >= r[0] and i < r[0] + r[1]:
			continue
		all += 1
		if pw._still(i):
			c += 1
		elif OS.get_environment("OVERHANG_DEBUG") != "":
			print("  other: ", pw.pieces[i].mat, " ", pw.pieces[i].pos, " ", pw.pieces[i].size, " alive ", pw.alive[i], " int ", pw.interior[i], " anch ", pw.pieces[i].anchored, " bolted ", pw.pieces[i].bolted, " owner ", pw.structures[pw.owner_of[i]].name)
	return [c, all]
