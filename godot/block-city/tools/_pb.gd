extends SceneTree
var f := 0
func _process(_d):
	f += 1
	if f < 2: return false
	var h := Node3D.new(); get_root().add_child(h)
	var w := World.new(); h.add_child(w)
	var m := Generator.map(2, 1)
	var pw := PieceWorld.new(); h.add_child(pw)
	pw.build(w, m.structures); w.dig(m.pits)
	var mask := pw._still_mask()
	for r in pw.ranges.size():
		pw.solver.failures([r], mask.duplicate())
		var c := 0
		for i in range(pw.ranges[r][0], pw.ranges[r][0] + pw.ranges[r][1]):
			if pw.solver.util[i] > 0.9:
				c += 1
				if c < 4: print(pw.pieces[i].role, " ", pw.pieces[i].pos, " ", pw.solver.util[i])
		print(r, " over0.9: ", c)
	quit(0); return true
