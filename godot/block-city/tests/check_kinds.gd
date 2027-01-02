extends SceneTree
## Checks the further building kinds (more_buildings.gd, and the towers in towers.gd): each kind is built on every lot for several seeds, alone,
## and must stand untouched (nothing unsupported, nothing comes loose, nothing overloaded) with no two pieces
## overlapping. Then, unless --quick, one of each kind is cut twice and the physics run: its whole ground storey (most
## of the building must come down), and its left half with the middle line of columns (how much follows is printed:
## that depends on the frame; the stepped tower, whose weight then lies outside what is left, must go over).
## Prints each kind's piece count, the solver's time for the whole building, and for the cut how long until nothing
## was moving (frame times come from main.gd's --bench, with --kind). Exits with an error code if anything fails.
##
##   godot --headless --path godot/block-city --script res://tests/check_kinds.gd [-- --quick] [-- --ci] [-- --kind terrace]
##   [-- --only slab_block,mill]
## --ci checks two seeds instead of six (CI's time), and still cuts one of each kind.

const KINDS := ["terrace", "house", "factory", "car_park", "shaped", "stepped", "petal", "bays", "diagrid", "tapered", "leaning",
	"slab_block", "podium_tower", "courtyard", "braced_tower", "flats_block", "mixed_use", "timber_tower", "mill"]
const SEEDS := [1, 2, 3, 5, 8, 13]
const RUN_FOR := 30.0

var holder: Node3D
var world: World
var bad := 0
var f := 0
var queue: Array = []        # [kind, seed, lot] still to check standing
var cuts: Array = []         # kinds still to cut
var quick := false
var only := ""
# The cut in progress.
var pw: PieceWorld
var cut_kind := ""
var cut_how := ""
var t := 0.0
var over: PackedInt32Array
var still_for := 0.0
var settled_at := -1.0
var t0 := 0


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	quick = "--quick" in args
	var seeds: Array = SEEDS.slice(0, 2) if "--ci" in args else SEEDS
	var k := args.find("--kind")
	if k >= 0 and k + 1 < args.size():
		only = args[k + 1]
	# --only a,b,c: just those kinds (CI checks the large variations under the frame solver this way).
	var several: Array = []
	var o := args.find("--only")
	if o >= 0 and o + 1 < args.size():
		several = Array(args[o + 1].split(","))
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)
	for kind in KINDS:
		if (only != "" and kind != only) or (not several.is_empty() and not kind in several):
			continue
		for seed in seeds:
			for lot in Generator.LOTS.size():
				queue.append([kind, seed, lot])
		if not quick:
			cuts.append([kind, "half"])
			cuts.append([kind, "all"])


func _make(kind: String, seed: int, lot: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, kind, lot])
	return Generator.build(kind, Generator.LOTS[lot], Generator.LOT_SIZE[lot], 1, 20000, rng, kind)


## Overlapping pairs (more than 2 cm every way), found through a grid of 2 m cells.
static func overlaps(s: Structure) -> int:
	var grid := {}
	var count := 0
	for i in s.pieces.size():
		var p: Structure.Piece = s.pieces[i]
		var lo := ((p.pos - p.size / 2) / 2.0).floor()
		var hi := ((p.pos + p.size / 2) / 2.0).floor()
		var seen := {}
		for x in range(int(lo.x), int(hi.x) + 1):
			for y in range(int(lo.y), int(hi.y) + 1):
				for z in range(int(lo.z), int(hi.z) + 1):
					var key := Vector3i(x, y, z)
					for j in grid.get(key, []):
						if seen.has(j):
							continue
						seen[j] = true
						var q: Structure.Piece = s.pieces[j]
						var gap := (p.size + q.size) / 2 - (p.pos - q.pos).abs()
						if gap.x > 0.02 and gap.y > 0.02 and gap.z > 0.02:
							count += 1
							if count <= 4:
								print("    overlap in %s: %s %s at %s size %s and %s %s at %s size %s" % [s.label, p.mat, p.kind, p.pos, p.size, q.mat, q.kind, q.pos, q.size])
					if not grid.has(key):
						grid[key] = []
					grid[key].append(i)
	return count


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	if not queue.is_empty():
		var job: Array = queue.pop_front()
		_check_standing(job[0], job[1], job[2])
		return false
	if pw == null and not cuts.is_empty():
		var c: Array = cuts.pop_front()
		_start_cut(c[0], c[1])
		return false
	if pw != null:
		return false
	print("kinds failing checks: ", bad)
	quit(1 if bad > 0 else 0)
	return true


func _check_standing(kind: String, seed: int, lot: int) -> void:
	var m := _make(kind, seed, lot)
	var s: Structure = m.structure
	var problems: Array = []
	var ov := overlaps(s)
	if ov > 0:
		problems.append("%d overlapping pairs" % ov)
	var w := PieceWorld.new()
	holder.add_child(w)
	w.build(world, [s])
	if m.basement > 0:
		world.dig([Rect2(Generator.LOTS[lot].x - m.size.x / 2, Generator.LOTS[lot].y - m.size.z / 2, m.size.x, m.size.z)])
	var mask := w._still_mask()
	var t1 := Time.get_ticks_usec()
	var fall := 0
	for r in w.ranges.size():
		fall += w.solver._support_pass(w.ranges[r][0], w.ranges[r][1], mask).size()
	var solve_ms := (Time.get_ticks_usec() - t1) / 1000.0
	w.check_support()
	w.flush_pending()
	if fall > 0 or w.stats.freed > 0 or not w.solver.over.is_empty():
		problems.append("%d unsupported, %d freed, %d overloaded" % [fall, w.stats.freed, w.solver.over.size()])
		var shown := 0
		for i in w.pieces.size():
			if not w._still(i) and shown < 5:
				var p: Structure.Piece = w.pieces[i]
				print("    came loose: %s %s at %s size %s" % [p.mat, p.kind, p.pos - s.origin, p.size])
				shown += 1
		for i in w.solver.over:
			if shown < 5:
				var p: Structure.Piece = w.pieces[i]
				print("    overloaded: %s %s at %s size %s" % [p.mat, p.kind, p.pos - s.origin, p.size])
				shown += 1
	print("%s seed %d lot %d: %s, %d storeys%s, %d pieces, %.0f x %.0f x %.0f m, solver %.1f ms%s" % [kind, seed, lot, s.label, m.storeys,
		", %d below" % m.basement if m.basement > 0 else "", s.pieces.size(), m.size.x, m.size.z, m.size.y, solve_ms,
		"" if problems.is_empty() else "  FAILED: " + "; ".join(problems)])
	if not problems.is_empty():
		bad += 1
	w.free()
	world.dig([])


## Builds one of the kind, takes out its ground storey's bearing pieces on its left half, the middle line of columns
## included (as a row of charges would), and lets the physics run.
func _start_cut(kind: String, how: String) -> void:
	cut_kind = kind
	cut_how = how
	var m := _make(kind, 7, 0)
	var s: Structure = m.structure
	pw = PieceWorld.new()
	pw.threaded = false
	holder.add_child(pw)
	pw.build(world, [s])
	if m.basement > 0:
		world.dig([Rect2(Generator.LOTS[0].x - m.size.x / 2, Generator.LOTS[0].y - m.size.z / 2, m.size.x, m.size.z)])
	var o := s.origin
	over = PackedInt32Array()
	var cut := 0
	for i in pw.pieces.size():
		var p: Structure.Piece = pw.pieces[i]
		if pw.interior[i] or p.mat == "glass" or p.trim:
			continue
		var rel := p.pos - o
		if rel.y > 4.5 and (rel.x < -1.0 or how == "all"):
			over.append(i)
		if rel.y > 0.0 and rel.y < 2.6 and (rel.x < 0.5 or how == "all") and p.bearing and pw._still(i):
			pw.destroy(i)
			cut += 1
	pw.check_support()
	print("cut %s (%s), %s: %d ground pieces taken out, %d pieces stood over the cut" % [kind, s.label,
		"its left half and middle" if how == "half" else "its whole ground storey", cut, over.size()])
	t = 0.0
	still_for = 0.0
	settled_at = -1.0
	t0 = Time.get_ticks_msec()


func _physics_process(dt: float) -> bool:
	if pw == null:
		return false
	t += dt
	# Settled: nothing left moving for half a second.
	var moving := 0
	for i in pw.pieces.size():
		if pw.alive[i] and pw.moving[i]:
			moving += 1
	if moving == 0:
		still_for += dt
		if still_for > 0.5 and settled_at < 0.0:
			settled_at = t - still_for
	else:
		still_for = 0.0
	if t < RUN_FOR and settled_at < 0.0:
		return false
	var fell := 0
	for i in over:
		if not pw.alive[i] or not pw._still(i) or pw.transform_of(i).origin.y < pw.pieces[i].pos.y - 1.5:
			fell += 1
	var share := fell / maxf(1.0, over.size())
	print("  %s: %.0f%% of what stood over the cut came down; %s" % [cut_kind, share * 100.0,
		"still after %.1f s" % settled_at if settled_at >= 0.0 else "still moving at %.0f s" % RUN_FOR])
	# Cut all round, a building must come down. Cut on one side, how much follows depends on its frame (a steel frame
	# can hang a long way off what is left): printed, not judged.
	if cut_how == "all" and share < 0.5:
		push_error("%s did not come down when its whole ground storey was cut" % cut_kind)
		bad += 1
	# The stepped tower (seed 7, lot 0) is a narrow steel frame: cut along its left half and middle columns, the weight
	# of the 13 storeys over them lies outside the one line of columns left, so it must go over that way (StructureSolver
	# ._section_tip). Before, its welded beams held 95% of it out over the cut.
	if cut_how == "half" and cut_kind == "stepped" and share < 0.5:
		push_error("the stepped tower cut along its left half still stood out over the cut")
		bad += 1
	pw.queue_free()
	pw = null
	world.dig([])
	return false
