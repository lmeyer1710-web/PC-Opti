extends SceneTree
## Diagnostics for the frame check (FrameSolver): builds a map with it, runs it once over the untouched buildings and
## prints, per building, the size of the analysis, its time, and the pieces worked hardest (with what works them).
##   godot --headless --path godot/block-city --script res://tests/frame_probe.gd -- [--seed <n>] [--top <k>]

var f := 0
var pw: PieceWorld

func _init() -> void:
	PieceWorld.check_kind = "frame"
	var r := Node3D.new()
	get_root().add_child(r)
	r.add_child(World.new())
	pw = PieceWorld.new()
	r.add_child(pw)


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	var seed := 0
	var top := 8
	var kind := ""
	var lot := -1
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--seed": seed = int(args[i + 1])
		if args[i] == "--top": top = int(args[i + 1])
		if args[i] == "--kind": kind = args[i + 1]
		if args[i] == "--lot": lot = int(args[i + 1])
	var map: Dictionary = Generator.map(maxi(seed, 1), 1, [kind]) if kind != "" else (Generator.map(seed, 1) if seed != 0 else Generator.classic(1))
	if lot >= 0:
		# One kind alone on one lot, built exactly as check_kinds builds it.
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([seed, kind, lot])
		var m: Dictionary = Generator.build(kind, Generator.LOTS[lot], Generator.LOT_SIZE[lot], 1, 20000, rng, kind)
		var only: Array[Structure] = [m.structure]
		map = {"structures": only}
	var t0 := Time.get_ticks_msec()
	pw.build(get_root().get_child(0).get_child(0), map.structures)
	print("built in ", Time.get_ticks_msec() - t0, " ms; check in use: ", pw.check_in_use())
	var sv := pw.solver as FrameSolver
	if sv == null:
		push_error("frame check not available")
		quit(1)
		return true
	print("at build: ", pw.stats.freed, " pieces fell, ", pw.pending.size(), " overloaded")
	# Check the untouched block: everything built stands again for this look.
	var mask := PackedByteArray()
	mask.resize(pw.pieces.size())
	mask.fill(1)
	var total_bad := 0
	for k in pw.ranges.size():
		var a: int = pw.ranges[k][0]
		var c: int = pw.ranges[k][1]
		sv.frame_ms = 0.0
		sv.torn = {}
		sv.broken.clear()
		sv.debug_frame = map.structures[k].name == "hotel"
		for i in range(a, a + c):
			sv.util[i] = 0.0; sv.disp[i] = Vector3.ZERO; sv.sag[i] = 0.0
			sv.crush_r[i] = 0.0; sv.bend_r[i] = 0.0; sv.shear_r[i] = 0.0
		sv.tension_r.clear()
		var failed := sv._support_pass(a, c, mask)
		sv.debug_frame = false
		var name: String = map.structures[k].name
		var bad: Array = []
		var modelled := 0
		var umax := 0.0
		var sagmax := 0.0
		for i in range(a, a + c):
			if sv.modelled[i]:
				modelled += 1
			umax = maxf(umax, sv.util[i])
			sagmax = maxf(sagmax, sv.sag[i])
			if sv.util[i] > 1.0:
				bad.append(i)
		bad.sort_custom(func(x, y): return sv.util[x] > sv.util[y])
		total_bad += bad.size() + failed.size()
		print("%-14s %5d pieces, %5d modelled, %6d dofs, %7.1f ms, util max %.2f, sag max %.3f m, %d over, %d fail, %d torn" % [
			name, c, modelled, sv.native.get_last_dofs(), sv.frame_ms, umax, sagmax, bad.size(), failed.size(), sv.broken.size()])
		var by_sag: Array = []
		for i in range(a, a + c):
			if sv.sag[i] > 0.05:
				by_sag.append(i)
		by_sag.sort_custom(func(x, y): return sv.sag[x] > sv.sag[y])
		if not by_sag.is_empty():
			print("    rounds ", sv.native.get_last_rounds(), "; ", by_sag.size(), " pieces bow over 5 cm")
		for i in by_sag.slice(0, 4):
			var p: Structure.Piece = pw.pieces[i]
			print("    sag %.3f disp %s %s/%s size %s at %s util %.2f" % [sv.sag[i], sv.disp[i], p.role, p.mat, p.size, p.pos, sv.util[i]])
		for b in sv.broken.keys().slice(0, 4):
			var i: int = b / 1000003
			var j: int = b % 1000003
			print("    torn ", sv.broken[b], " ", pw.pieces[i].role, "/", pw.pieces[i].mat, " - ", pw.pieces[j].role, "/", pw.pieces[j].mat, " at ", pw.pieces[i].pos)
		for i in bad.slice(0, top):
			var p: Structure.Piece = pw.pieces[i]
			print("    %.2f %-12s %-10s size %s at %s  crush %.2f bend %.2f shear %.2f tens %.2f load %.1f" % [
				sv.util[i], p.role if p.role != "" else p.kind, p.mat, p.size, p.pos, sv.crush_r[i], sv.bend_r[i], sv.shear_r[i],
				float(sv.tension_r.get(i, 0.0)), sv.load_of[i]])
	print("total over or failing: ", total_bad)
	quit(0)
	return true
