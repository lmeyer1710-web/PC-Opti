extends SceneTree
## Lists what the member checks (MemberChecks) find in an untouched seeded map: every piece working past a share of its
## limit, with its role, material, size, buckling figures, punching and grain. For tuning; not part of the checks.
##   godot --headless --path . --script res://tools/member_probe.gd -- <seed> [min_util]

var f := 0
var holder: Node3D
var world: World


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	var args := OS.get_cmdline_user_args()
	var seed := int(args[0]) if args.size() > 0 else 2
	var lim := float(args[1]) if args.size() > 1 else 0.9
	var m := Generator.map(seed, 1) if seed >= 0 else {}
	var pw := PieceWorld.new()
	holder.add_child(pw)
	pw.build(world, m.structures)
	world.dig(m.pits)
	var sv := pw.solver
	for a in args:
		if a == "nobuckle": sv.buckle_on = false
		if a == "nopunch": sv.punch_on = false
		if a == "nohang": sv.hang_on = false
	var mask := pw._still_mask()
	# Start clean: what the first check at build time found and tore is forgotten, so this shows the checks as set.
	pw.torn.clear()
	sv.torn = {}
	for r in pw.ranges.size():
		sv.torn = {}
		sv.failures([r], mask.duplicate())
		var worst := {}
		for i in range(pw.ranges[r][0], pw.ranges[r][0] + pw.ranges[r][1]):
			if sv.util[i] >= lim or sv.punch_r[i] >= lim * 0.7 or sv.hanging.has(i) or sv.punched.has(i):
				var q: Structure.Piece = pw.pieces[i]
				var key := "%s %s %s" % [q.role, q.mat, q.size]
				if worst.has(key) and worst[key][0] >= sv.util[i]:
					worst[key][2] += 1
					continue
				var c: int = worst[key][2] + 1 if worst.has(key) else 1
				worst[key] = [sv.util[i], "util %.2f crush %.2f bend %.2f shear %.2f buckle %.2f chi %.2f L %.1f punch %.2f grain %.2f hang %s punched %s at %s" % [
					sv.util[i], sv.crush_r[i], sv.bend_r[i], sv.shear_r[i], sv.buckle_r[i], sv.chi_of[i], sv.eff_len[i], sv.punch_r[i],
					sv.crush_k[i], sv.hanging.has(i), sv.punched.has(i), q.pos], c]
		print("building ", r, ": ", pw.structures[r].label if pw.structures[r].label != "" else pw.structures[r].name)
		for key in worst:
			print("   x%d %s: %s" % [worst[key][2], key, worst[key][1]])
	quit(0)
	return true
