extends SceneTree
## Checks the structural model: the intact block must stand (no piece found unsupported or overloaded), and
## cutting the hotel's front and middle columns must bring part of it down. Exits with an error code if not.

var f := 0
var pw: PieceWorld

func _init() -> void:
	var r := Node3D.new()
	get_root().add_child(r)
	r.add_child(World.new())
	pw = PieceWorld.new()
	r.add_child(pw)


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	pw.build(get_root().get_child(0).get_child(0), Buildings.layout(1))
	var mask := pw._still_mask()
	var failed := PackedInt32Array()
	for k in pw.ranges.size():
		failed.append_array(pw.solver._support_pass(pw.ranges[k][0], pw.ranges[k][1], mask))
	print("intact block: ", failed.size(), " pieces would fall")
	# Nothing may come loose or be overloaded on an untouched block either (a piece crushed at load breaks into
	# chunks before any charge goes off).
	pw.check_support()
	pw.flush_pending()
	var idle_ok: bool = pw.stats.freed == 0 and pw.solver.over.is_empty()
	print("untouched block: ", pw.stats.freed, " freed, ", pw.solver.over.size(), " overloaded")
	if not idle_ok:
		push_error("pieces come loose or are overloaded on an untouched block")
	var H: Vector2 = Buildings.SITES.hotel
	var cols := pw.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 5)
	cols += pw.ground_columns("hotel", func(p): return absf(p.pos.z - H.y) < 1 and absf(p.pos.x - H.x) < 5, 3)
	for i in cols:
		var p: Structure.Piece = pw.pieces[i]
		pw.blast(Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3))
	pw.check_support()
	var at_once: int = pw.stats.freed
	var waiting: int = pw.pending.size()
	pw.flush_pending()
	print("hotel after cutting 8 columns: ", at_once, " fall at once, ", waiting, " overloaded pieces hold a moment first")
	print("hotel after cutting 8 columns: ", pw.stats.freed, " pieces falling, ", pw.stats.destroyed, " destroyed")
	# Two neighbours both badly hurt tear apart where they meet.
	var a := -1
	var b := -1
	for i in pw.pieces.size():
		if pw.alive[i] and pw.pieces[i].mat != "glass":
			for j in pw.pieces[i].neighbours:
				if pw.alive[j] and pw.pieces[j].mat != "glass":
					a = i
					b = j
					break
		if a >= 0:
			break
	pw._hurt(a, 0.7)
	pw._hurt(b, 0.7)
	var tore: bool = pw.torn.has(mini(a, b) * 1000003 + maxi(a, b))
	print("joint between two badly hurt pieces torn: ", tore)
	var ok: bool = failed.is_empty() and idle_ok and pw.stats.freed > 500 and tore
	if not ok:
		push_error("structural check failed")
	quit(0 if ok else 1)
	return true
