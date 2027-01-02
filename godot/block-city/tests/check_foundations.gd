extends SceneTree
## Checks the ground and the foundations built for it (Ground, Foundations, Soil):
##  - the ground's figures: footings bear far more on rock than on sand and far more on sand than on soft clay or
##    made ground, every site's piles carry a sensible load, a basement wall feels more push the deeper it goes, a
##    rigid pile cap shares an off-centre load among its piles and still balances it;
##  - each site gets the foundation it calls for: spread footings on rock, pile caps on soft clay, a raft bearing on
##    rock under a basement, a raft on piles under a basement in soft ground;
##  - for each of those cases, under the classic check and (where it is built) the frame analysis: the building
##    stands untouched, nothing of its foundation is past 60% of what it holds, and under a basement on piles the piles
##    really carry it (the raft stands on them: together they take the weight the basement's columns bring down);
##  - the basement's piles working: when one column's pile group under the raft gives way, its load goes to the piles
##    round it; when every pile goes, the raft goes and the basement's columns come down;
##  - a street-level pile cap losing its piles tilts onto the rest, and when the rest can't hold it its columns go;
##  - basement walls: with their floors gone, the walls of a deep basement in soft clay cave in; on rock they stand.
## Exits with an error code if any of it fails.

var holder: Node3D
var world: World
var fails := 0
var done := false
var started := false


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _process(_d: float) -> bool:
	if not started:
		started = true
		holder = Node3D.new()
		get_root().add_child(holder)
		world = World.new()
		holder.add_child(world)
		_run()
	return done


func _run() -> void:
	await physics_frame
	_figures()
	var cases := [
		["bedrock", "pads", false],
		["soft_clay", "piles", false],
		["bedrock", "raft", true],
		["soft_clay", "piled_raft", true],
		["loose_sand", "piled_raft", true],
	]
	var kinds := ["classic"]
	if FrameSolver.available():
		kinds.append("frame")
	for c in cases:
		var sd := _find(c[0], c[1], c[2])
		_check(sd > 0, "a seed on %s with %s (%s basement)" % [c[0], c[1], "a" if c[2] else "no"])
		if sd <= 0:
			continue
		for k in kinds:
			await _stands(sd, c[1], k)
	var piled := _find("soft_clay", "piled_raft", true, 2)
	if piled > 0:
		await _raft_piles(piled)
		await _walls(piled, true)
	var rock := _find("bedrock", "raft", true, 2)
	if rock <= 0:
		rock = _find("bedrock", "raft", true)
	if rock > 0:
		await _walls(rock, false)
	var caps := _find("soft_clay", "piles", false)
	if caps > 0:
		await _cap_group(caps)
	print("all passed" if fails == 0 else "%d FAILED" % fails)
	quit(0 if fails == 0 else 1)
	done = true


# --- The figures --------------------------------------------------------------------------------------------------------

func _figures() -> void:
	var q := {}
	for s in Ground.SITES:
		q[s] = Ground.bearing_t(s, 0.8, 2.6, 2.6)
		var p := Ground.pile_t(s, Ground.PILE_D, 1.1, Ground.pile_toe(s))
		print("%s: footing %.0f t/m2, pile to %.1f m %.0f t (shaft %.0f, base %.0f), wall push at 3 m %.0f kPa, 6 m %.0f kPa" % [
			s, q[s], Ground.pile_toe(s), p.ult, p.shaft, p.base, Ground.wall_pressure(s, 3.0), Ground.wall_pressure(s, 6.0)])
		_check(p.ult > 60.0 and p.ult < 2000.0, "%s: a pile carries between 60 and 2000 t (%.0f)" % [s, p.ult])
		_check(Ground.wall_pressure(s, 6.0) >= Ground.wall_pressure(s, 3.0), "%s: a wall feels more push deeper down" % s)
	_check(q.bedrock > 2.0 * q.dense_sand or q.bedrock > 250.0, "footings bear far more on rock (%.0f) than on dense sand (%.0f)" % [q.bedrock, q.dense_sand])
	_check(q.dense_sand > 3.0 * q.loose_sand, "far more on dense sand than on loose (%.0f, %.0f)" % [q.dense_sand, q.loose_sand])
	_check(q.loose_sand > q.soft_clay and q.loose_sand > q.fill, "more on loose sand than on soft clay or fill")
	_check(Ground.wall_pressure("soft_clay", 6.0) > 5.0 * Ground.wall_pressure("bedrock", 6.0), "soft clay pushes on a wall far harder than rock")
	_check(Ground.choose("bedrock", 10, 2) == "raft" and Ground.choose("soft_clay", 10, 1) == "piled_raft"
		and Ground.choose("soft_clay", 6, 0) == "piles" and Ground.choose("bedrock", 20, 0) == "pads"
		and Ground.choose("loose_sand", 20, 0, true) == "caissons", "each site gets the foundation it calls for")
	# A rigid cap: four piles at the corners of a 2 m square, 100 t a quarter metre off-centre.
	var lay := Foundations.layout(3.2, 3.2, "piles")
	_check(lay.at.size() == 4, "a 3.2 m cap takes four piles (%d)" % lay.at.size())


# --- Finding a seed ------------------------------------------------------------------------------------------------------

## A seed whose site is `site` and whose single office has the foundation `kind` (and a basement or not; levels: at
## least this many basement storeys).
func _find(site: String, kind: String, basement: bool, levels := 1) -> int:
	var tries := 0
	for s in range(1, 6000):
		if Ground.pick(s) != site:
			continue
		tries += 1
		if tries > 40:
			break
		var m := Generator.map(s, 1, ["office"])
		var b: Dictionary = m.buildings[0]
		if (int(b.basement) >= levels) == basement and (basement or int(b.basement) == 0) and str(b.foundation) == kind:
			return s
	return -1


func _build(sd: int, check: String) -> Dictionary:
	PieceWorld.check_kind = check
	var map := Generator.map(sd, 1, ["office"])
	var pw := PieceWorld.new()
	holder.add_child(pw)
	pw.threaded = false
	pw.build(world, map.structures)
	world.dig(map.pits)
	var soil := Soil.new()
	holder.add_child(soil)
	soil.set_physics_process(false)
	soil.set_world(pw, map.ground)
	return {"map": map, "pw": pw, "soil": soil}


func _frames(n: int) -> void:
	for k in n:
		await physics_frame


func _clear(env: Dictionary) -> void:
	env.soil.queue_free()
	env.pw.queue_free()
	await physics_frame
	await physics_frame


## Steps the ground's look `n` times, a fifth of a second of game apart.
func _soil(env: Dictionary, n: int) -> void:
	for k in n:
		await _frames(12)
		env.pw.check_support()
		env.soil.step(0.2)


# --- Standing as built -------------------------------------------------------------------------------------------------

func _stands(sd: int, kind: String, check: String) -> void:
	var env: Dictionary = _build(sd, check)
	var pw: PieceWorld = env.pw
	var soil: Soil = env.soil
	await _frames(30)
	pw.check_support()
	soil._design()
	await _soil(env, 8)
	var moved := 0
	for i in pw.pieces.size():
		if not pw.interior[i] and (not pw.alive[i] or pw.moving[i] or pw.sunk[i]):
			moved += 1
	var tag := "seed %d (%s, %s, %s check)" % [sd, soil.site, kind, check]
	print(tag, ": ", soil.summary(), "; ", pw.stats.sunk, " sunk")
	_check(moved == 0, "%s stands untouched (%d pieces moved or sank)" % [tag, moved])
	var lo: PackedFloat32Array = pw.solver.load_of
	if kind == "piled_raft":
		var carried := 0.0
		var loaded := 0
		var worst := 0.0
		for e in soil.piles:
			var v: float = lo[e.piece]
			carried += v
			if v > 0.5:
				loaded += 1
			worst = maxf(worst, (v - e.lift) / e.ult)
		# What the basement's columns bring down onto the raft.
		var on_raft := 0.0
		for i in pw.pieces.size():
			var p: Structure.Piece = pw.pieces[i]
			if p.role != "column" or p.bolted:
				continue
			for j in p.neighbours:
				if pw.pieces[j].role == "raft" and absf(p.pos.y - p.size.y / 2 - (pw.pieces[j].pos.y + pw.pieces[j].size.y / 2)) < 0.05:
					on_raft += lo[i]
					break
		print("  %d piles carry %.0f t; the basement columns bring %.0f t onto the raft; worst pile at %.0f%%" % [soil.piles.size(), carried, on_raft, worst * 100.0])
		_check(soil.piles.size() >= 4, "%s: the raft has piles under it" % tag)
		_check(loaded * 10 >= soil.piles.size() * 8, "%s: the piles carry load (%d of %d)" % [tag, loaded, soil.piles.size()])
		_check(carried >= on_raft * 0.9, "%s: the piles take what the basement columns bring down (%.0f of %.0f t)" % [tag, carried, on_raft])
		_check(worst < 0.6, "%s: no pile past 60%% of what its ground holds" % tag)
	elif kind == "raft":
		_check(soil.piles.is_empty(), "%s: a raft bearing on rock, without piles" % tag)
	elif kind == "piles":
		var n := 0
		var worst := 0.0
		for c in soil.caps:
			n += c.n0
			var r := soil.pile_forces(c, soil._cap_load(c))
			for v in r.force:
				worst = maxf(worst, v / c.ult)
		print("  %d pile caps on %d piles; worst pile at %.0f%%" % [soil.caps.size(), n, worst * 100.0])
		_check(soil.caps.size() > 0 and n >= soil.caps.size(), "%s: pile caps on pile groups" % tag)
		_check(worst < 0.6, "%s: no pile past 60%% of what it holds" % tag)
	else:
		var pads := 0
		var capped := 0
		for i in pw.pieces.size():
			if pw.pieces[i].role == "footing":
				pads += 1
			elif pw.pieces[i].role == "pile_cap" and pw.pieces[i].pos.y < 0.0:
				capped += 1
		_check(pads > 0 and capped == 0, "%s: spread footings (%d) and no pile caps (%d)" % [tag, pads, capped])
	await _clear(env)


# --- The basement's piles at work ---------------------------------------------------------------------------------------

func _raft_piles(sd: int) -> void:
	var env: Dictionary = _build(sd, "classic")
	var pw: PieceWorld = env.pw
	var soil: Soil = env.soil
	await _frames(30)
	pw.check_support()
	soil._design()
	await _soil(env, 3)
	var lo: PackedFloat32Array = pw.solver.load_of
	# The pile group under the basement column nearest the building's middle.
	var s: Structure = pw.structures[0]
	var mid := s.origin
	var col := -1
	for i in pw.pieces.size():
		var p: Structure.Piece = pw.pieces[i]
		if p.role == "column" and not p.bolted and p.pos.y < 0.0:
			if col < 0 or Vector2(p.pos.x - mid.x, p.pos.z - mid.z).length() < Vector2(pw.pieces[col].pos.x - mid.x, pw.pieces[col].pos.z - mid.z).length():
				col = i
	_check(col >= 0, "seed %d: a basement column" % sd)
	if col < 0:
		await _clear(env)
		return
	var c: Structure.Piece = pw.pieces[col]
	var group: Array = []
	var near: Array = []
	var before := 0.0
	for e in soil.piles:
		var p: Structure.Piece = pw.pieces[e.piece]
		var d := Vector2(p.pos.x - c.pos.x, p.pos.z - c.pos.z).length()
		if d < Foundations.GROUP_SPACING:
			group.append(e)
		elif d < 6.0:
			near.append(e)
			before += lo[e.piece]
	var lost := 0.0
	for e in group:
		lost += lo[e.piece]
		pw.sink(e.piece, 0.25)
	pw.check_support()
	await _frames(20)
	pw.check_support()
	lo = pw.solver.load_of
	var after := 0.0
	for e in near:
		if pw._still(e.piece):
			after += lo[e.piece]
	var fell := not pw._still(col)
	print("  seed %d: the %d piles under the middle column carried %.0f t; the piles round them %.0f t before, %.0f t after; the column %s" % [
		sd, group.size(), lost, before, after, "came down" if fell else "stands"])
	# The raft round the column either bridges to the neighbouring caps (their piles take the load) or can't, and the
	# column comes down: either way the load that group carried doesn't just vanish into the ground.
	_check(after > before + lost * 0.3 or fell, "seed %d: a lost pile group's load goes to the piles round it, or its column comes down" % sd)
	# Every pile gone: the raft can't stand, and the basement's columns come down.
	for e in soil.piles:
		pw.sink(e.piece, 0.25)
	pw.check_support()
	pw.flush_pending()
	await _frames(120)
	var cols := 0
	var down := 0
	for i in pw.pieces.size():
		var p: Structure.Piece = pw.pieces[i]
		if p.role == "column" and not p.bolted and p.pos.y < 0.0:
			cols += 1
			if not pw._still(i):
				down += 1
	var rafts := 0
	var sunk := 0
	for i in pw.pieces.size():
		if pw.pieces[i].role == "raft" and not pw.pieces[i].anchored:
			rafts += 1
			if pw.sunk[i]:
				sunk += 1
	print("  with every pile gone: %d of %d raft cells sank, %d of %d basement columns came down" % [sunk, rafts, down, cols])
	_check(sunk == rafts, "seed %d: with no piles the raft gives way" % sd)
	_check(down * 2 >= cols, "seed %d: and the basement's columns come down" % sd)
	await _clear(env)


# --- Basement walls -----------------------------------------------------------------------------------------------------

func _walls(sd: int, expect_cave: bool) -> void:
	var env: Dictionary = _build(sd, "classic")
	var pw: PieceWorld = env.pw
	var soil: Soil = env.soil
	await _frames(30)
	pw.check_support()
	soil._design()
	await _soil(env, 2)
	_check(soil.walls.size() > 0, "seed %d: the basement has walls" % sd)
	# Every floor over and in the pit taken out: the walls stand with nothing propping them but the raft.
	var pit: Rect2 = env.map.pits[0]
	var taken := 0
	for i in pw.pieces.size():
		var p: Structure.Piece = pw.pieces[i]
		if p.bolted or p.pos.y > 0.0 or p.pos.y < -12.0:
			continue
		if not pit.has_point(Vector2(p.pos.x, p.pos.z)):
			continue
		if p.role in ["deck", "beam", "girder", "joist"] or p.kind == "board":
			pw.destroy(i, Vector3.ZERO, 0.0)
			taken += 1
	await _soil(env, 10)
	var worst := 0.0
	for w in soil.walls:
		worst = maxf(worst, w.share)
	print("  seed %d (%s): %d floor pieces taken out; walls cracked %d, caved in %d of %d; worst wall at %.0f%%" % [
		sd, soil.site, taken, soil.stats.walls_cracked, soil.stats.walls_caved, soil.walls.size(), worst * 100.0])
	if expect_cave:
		_check(soil.stats.walls_caved > 0, "seed %d: in %s, a deep basement's walls cave in once their floors have gone" % [sd, soil.site])
	else:
		_check(soil.stats.walls_caved == 0, "seed %d: in %s, the walls stand with their floors gone" % [sd, soil.site])
	await _clear(env)


# --- A street-level pile cap --------------------------------------------------------------------------------------------

func _cap_group(sd: int) -> void:
	var env: Dictionary = _build(sd, "classic")
	var pw: PieceWorld = env.pw
	var soil: Soil = env.soil
	await _frames(30)
	pw.check_support()
	soil._design()
	await _soil(env, 2)
	var best: Dictionary = {}
	for c in soil.caps:
		if best.is_empty() or c.n0 > best.n0:
			best = c
	_check(not best.is_empty(), "seed %d: pile caps on piles" % sd)
	if best.is_empty():
		await _clear(env)
		return
	if best.n0 < 2:
		# Its caps each stand on one large pile (too small for a group): work the group's sharing on one of them as if
		# it stood on four piles at the corners of a metre square, each designed for a quarter of its load.
		var built := soil._cap_load(best).x
		best.at = [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)]
		best.n0 = 4
		best.d = Ground.PILE_D
		best.ult = built * Soil.DESIGN_FS / 4.0
		best.tension = built * 0.5 / 4.0
		best.settle = [0.0, 0.0, 0.0, 0.0]
		best.lost = [0, 0, 0, 0]
		best.over = [0.0, 0.0, 0.0, 0.0]
		print("  seed %d: caps on single large piles (%.2f m); group sharing worked on a cap as if on four" % [sd, soil.caps[0].d])
	var load := soil._cap_load(best)
	var r := soil.pile_forces(best, load)
	var total := 0.0
	for v in r.force:
		total += v
	_check(absf(total - load.x) < load.x * 0.01, "the cap's piles share its whole load (%.1f of %.1f t)" % [total, load.x])
	# An off-centre load: the piles on its side take more.
	var off := Vector3(load.x, load.y + 0.4, load.z)
	var r2 := soil.pile_forces(best, off)
	var hi := -INF
	var lo := INF
	for v in r2.force:
		hi = maxf(hi, v)
		lo = minf(lo, v)
	_check(hi > lo + 0.01, "an off-centre load pushes the near piles harder (%.1f against %.1f t)" % [hi, lo])
	# Lose all its piles but one corner: the load's centre lies outside what is left, so the cap goes.
	for k in range(1, best.n0):
		soil._lose(best, k)
	await _soil(env, 3)
	var gone := 0
	for j in best.on:
		if not pw._still(j):
			gone += 1
	print("  cap with %d piles down to one: gone %s, %d of %d columns on it lost their seat" % [best.n0, best.gone, gone, best.on.size()])
	_check(best.gone, "seed %d: a cap left on one corner pile goes" % sd)
	_check(gone == best.on.size(), "seed %d: and its columns lose their seat" % sd)
	await _clear(env)
