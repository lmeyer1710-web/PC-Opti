extends SceneTree
## Checks the loads from outside a building's own frame (scripts/loads.gd):
##  (1) a landing's blow grows with its energy, is softer on timber than on concrete, and is twice the weight for a
##      load dropped from no height (the suddenly applied load);
##  (2) every footing on the classic block and two seeds is found, designed with its safety factor, and none settles
##      with the block left alone; loaded past its working pressure a footing settles, and past its capacity it
##      punches in and what stood on it loses its seat;
##  (3) a heavy landing's ground shock breaks the windows nearest it, none beyond its reach, and brings down no frame
##      of the buildings round it; a small knock shakes nothing;
##  (4) a fire on the warehouse's timber roof spreads, chars and burns members through, heats the steel lintels near
##      it past 400 C so they weaken (Eurocode curve), and leaves the brick walls barely warm.
## Exits with an error code if not.

var f := 0
var top: Node3D
var ok := true


func _init() -> void:
	top = Node3D.new()
	get_root().add_child(top)
	top.add_child(World.new())


func _fail(msg: String) -> void:
	push_error(msg)
	ok = false


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	_check_blow()
	_check_soil()
	_check_shock()
	_check_fire()
	quit(0 if ok else 1)
	return true


func _fresh(seed := 0) -> Array:
	var pw := PieceWorld.new()
	top.add_child(pw)
	var map: Dictionary = Generator.map(seed, 1) if seed != 0 else Generator.classic(1)
	pw.build(top.get_child(0), map.structures)
	var ld := OuterLoads.new()
	top.add_child(ld)
	ld.set_world(pw)
	return [pw, ld]


func _drop(pair: Array) -> void:
	pair[1].free()
	pair[0].free()


func _range(pw: PieceWorld, name: String) -> Array:
	var base := 0
	for s in pw.structures:
		if s.name == name:
			return [base, s.pieces.size()]
		base += s.pieces.size()
	return [0, 0]


# (1) -----------------------------------------------------------------------------------------------------------------
func _check_blow() -> void:
	var rest := OuterLoads.blow(100.0, 0.0, "concrete")
	var slow := OuterLoads.blow(100.0, 3.0, "concrete")
	var fast := OuterLoads.blow(100.0, 7.0, "concrete")
	var timber := OuterLoads.blow(100.0, 7.0, "wood")
	print("(1) blow of 100 t on concrete at 0, 3, 7 m/s: %.0f, %.0f, %.0f t over its weight; on timber at 7 m/s: %.0f t" % [rest, slow, fast, timber])
	if absf(rest - 100.0) > 0.01:
		_fail("a load dropped from no height should add its own weight again (amplification 2)")
	if not (fast > slow and slow > rest):
		_fail("the blow should grow with speed")
	if timber >= fast:
		_fail("a timber floor gives more than a concrete one and should feel a smaller blow")
	print("(1) steel strength at 400, 550, 700 C: %.2f, %.2f, %.2f" % [OuterLoads.steel_strength(400.0), OuterLoads.steel_strength(550.0), OuterLoads.steel_strength(700.0)])
	if OuterLoads.steel_strength(400.0) != 1.0 or absf(OuterLoads.steel_strength(600.0) - 0.47) > 0.001 or OuterLoads.steel_strength(700.0) > 0.25:
		_fail("steel's strength at temperature doesn't follow the Eurocode curve")


# (2) -----------------------------------------------------------------------------------------------------------------
func _check_soil() -> void:
	for seed in [0, 7, 21]:
		var pair := _fresh(seed)
		var pw: PieceWorld = pair[0]
		var ld: OuterLoads = pair[1]
		for k in 30:
			ld._step_soil(0.2)
		var worst := 0.0
		var settled := 0
		for ft in ld.footings:
			worst = maxf(worst, ld.pressure(ft) / ft.capacity)
			if ft.settle > 0.0 or ft.punched:
				settled += 1
		print("(2) seed %d: %d footings, highest share of capacity as built %.2f, %d settled left alone" % [seed, ld.footings.size(), worst, settled])
		if ld.footings.is_empty():
			_fail("seed %d: no footings found under the buildings" % seed)
		if worst > 1.0 / OuterLoads.SOIL_FS + 0.01:
			_fail("seed %d: a footing works past its design pressure as built" % seed)
		if settled > 0:
			_fail("seed %d: footings settle with nothing done to the block" % seed)
		if seed != 0:
			_drop(pair)
			continue
		# Overload: the hotel's ground-floor columns. Load one footing's column a little past working pressure: it
		# settles but holds. Then far past its capacity: it punches in.
		var r := _range(pw, "hotel")
		var target: Dictionary = {}
		for ft in ld.footings:
			if ft.piece >= r[0] and ft.piece < r[0] + r[1] and not ft.pile and ft.on.size() == 1:
				target = ft
				break
		if target.is_empty():
			_fail("no column footing found under the hotel")
			_drop(pair)
			continue
		var col: int = target.on[0]
		var cap: float = target.capacity * target.area
		var now: float = ld.pressure(target) * target.area
		pw.impact_load[col] = cap * 0.75 - now
		pw.dirty[pw.owner_of[col]] = true
		pw.check_support()
		for k in 10:
			ld._step_soil(0.2)
		print("(2) hotel column footing at 75%% of capacity: settled %.3f m, punched %s" % [target.settle, target.punched])
		if target.settle <= 0.0 or target.punched:
			_fail("a footing at 75% of its capacity should settle but hold")
		var above := 0
		for i in range(r[0], r[0] + r[1]):
			if pw._still(i):
				above += 1
		pw.impact_load[col] = cap * 1.6
		pw.dirty[pw.owner_of[col]] = true
		pw.check_support()
		for k in 5:
			ld._step_soil(0.2)
		for k in 6:
			pw.check_support()
			pw.flush_pending()
		var left := 0
		for i in range(r[0], r[0] + r[1]):
			if pw._still(i):
				left += 1
		print("(2) the same footing at 160%%: punched %s, column freed %s, hotel pieces standing %d of %d" % [target.punched, not pw._still(col), left, above])
		if not target.punched or pw._still(col):
			_fail("a footing past its capacity should punch in and drop the column on it")
		_drop(pair)


# (3) -----------------------------------------------------------------------------------------------------------------
func _check_shock() -> void:
	var pair := _fresh()
	var pw: PieceWorld = pair[0]
	var ld: OuterLoads = pair[1]
	var H: Vector2 = Buildings.SITES.hotel
	# A small knock first: below what is worth working out.
	ld.landed(Vector3(H.x, 0.5, H.y + 12.0), 2.0, 3.0)
	ld._step(1.0 / 60.0)
	if not ld.shocks.is_empty():
		_fail("a 2 t knock should shake nothing")
	var glass_before := _glass(pw, Vector3.ZERO, 1e9)
	var frame_before := _frame_standing(pw)
	# 600 t landing at 9 m/s in the street 3 m out from the hotel's lowest outside pane.
	var pane := -1
	var r := _range(pw, "hotel")
	for i in range(r[0], r[0] + r[1]):
		var p: Structure.Piece = pw.pieces[i]
		if p.mat == "glass" and not pw.interior[i] and p.pos.z > H.y and (pane < 0 or p.pos.y < pw.pieces[pane].pos.y - 0.1 or (absf(p.pos.y - pw.pieces[pane].pos.y) < 0.1 and p.pos.z > pw.pieces[pane].pos.z)):
			pane = i
	var at := Vector3(pw.pieces[pane].pos.x, 0.0, pw.pieces[pane].pos.z + 3.0)
	var e := 0.5 * 600.0 * 81.0
	ld.landed(at, 600.0, 9.0)
	var t0 := Time.get_ticks_usec()
	ld._step(1.0 / 60.0)
	var first_ms := (Time.get_ticks_usec() - t0) / 1000.0
	for k in 120:
		ld._step_shocks(1.0 / 60.0)
	print("(3) the shock's first step (finding what it reaches): %.1f ms" % first_ms)
	var reach := OuterLoads.reach(e)
	var near_left := _glass(pw, at, 6.0)
	var near_all := _glass(pw, at, 6.0, true)
	var far_lost := _glass(pw, at, 1e9, true) - _glass(pw, at, 1e9) - (near_all - near_left)
	var lost := glass_before - _glass(pw, Vector3.ZERO, 1e9)
	print("(3) 600 t at 9 m/s (%.0f kJ, felt to %.0f m): %d panes broke, %d of %d within 6 m left; %d pieces shaken; frame standing %d of %d" % [e, reach, lost, near_left, near_all, ld.stats.shaken, _frame_standing(pw), frame_before])
	if lost <= 0:
		_fail("the shock of a heavy landing should break the nearest windows")
	var beyond := 0
	for i in pw.pieces.size():
		if pw.pieces[i].mat == "glass" and not pw.alive[i] and _dist(pw, i, at) > reach:
			beyond += 1
	if beyond > 0:
		_fail("%d panes broke beyond the shock's reach" % beyond)
	if _frame_standing(pw) < frame_before:
		_fail("the shock alone brought down part of a building's frame")
	_drop(pair)


func _dist(pw: PieceWorld, i: int, at: Vector3) -> float:
	var q := (at - pw.pieces[i].pos).abs() - pw.pieces[i].size / 2
	return Vector3(maxf(q.x, 0), maxf(q.y, 0), maxf(q.z, 0)).length()


## Glass panes within r of at: still standing (or all of them with every_pane).
func _glass(pw: PieceWorld, at: Vector3, r: float, every_pane := false) -> int:
	var c := 0
	for i in pw.pieces.size():
		if pw.pieces[i].mat == "glass" and not pw.interior[i] and (every_pane or pw.alive[i]) and _dist(pw, i, at) <= r:
			c += 1
	return c


func _frame_standing(pw: PieceWorld) -> int:
	var c := 0
	for i in pw.pieces.size():
		if pw._still(i) and pw.solver.holds[i] and not pw.interior[i] and pw.pieces[i].mat != "glass":
			c += 1
	return c


# (4) -----------------------------------------------------------------------------------------------------------------
func _check_fire() -> void:
	var pair := _fresh()
	var pw: PieceWorld = pair[0]
	var ld: OuterLoads = pair[1]
	var r := _range(pw, "warehouse")
	# The highest timber of the warehouse roof, near one end.
	var start := -1
	var best := -1e9
	for i in range(r[0], r[0] + r[1]):
		var p: Structure.Piece = pw.pieces[i]
		if Structure.family(p.mat) == "wood" and not pw.interior[i] and p.pos.y - absf(p.pos.x - Buildings.SITES.warehouse.x + 6.0) > best:
			best = p.pos.y - absf(p.pos.x - Buildings.SITES.warehouse.x + 6.0)
			start = i
	if start < 0:
		_fail("no timber found in the warehouse roof")
		_drop(pair)
		return
	var n0 := ld.ignite_at(pw.pieces[start].pos, 1.0)
	var hottest_steel := 0.0
	var steel_weak := 0
	for k in 160:   # 40 s of play at 4 steps a second: 40 minutes of fire
		ld._step_heat(OuterLoads.HEAT_EVERY)
		if k % 8 == 7:
			pw.check_support()
			pw.flush_pending()
	var brick_hot := 0.0
	for j in ld.temp:
		var p: Structure.Piece = pw.pieces[j]
		var fam := Structure.family(p.mat)
		if fam == "steel":
			hottest_steel = maxf(hottest_steel, ld.temp[j])
		elif fam == "brick":
			brick_hot = maxf(brick_hot, ld.temp[j])
	for i in pw.pieces.size():
		if Structure.family(pw.pieces[i].mat) == "steel" and pw.damage[i] > 0.1 and ld.temp.has(i):
			steel_weak += 1
	print("(4) warehouse roof fire, 40 s: lit %d, caught %d in all, %d burnt through, %d burning; hottest steel %.0f C (%d weakened), hottest brick %.0f C" % [n0, ld.stats.ignited, ld.stats.burnt_out, ld.burning.size(), hottest_steel, steel_weak, brick_hot])
	if n0 < 1:
		_fail("the roof timber didn't catch")
	if ld.stats.ignited < n0 + 3:
		_fail("the fire didn't spread through the roof timber")
	if ld.stats.burnt_out < 1:
		_fail("nothing burnt through in 40 minutes of fire")
	if brick_hot > 300.0:
		_fail("the brick walls heated far faster than masonry does")
	_drop(pair)
	# Steel beside a fire weakens: an office floor of the glass tower set alight round one of its steel members.
	pair = _fresh()
	pw = pair[0]
	ld = pair[1]
	var steel := -1
	for i in pw.pieces.size():
		if Structure.family(pw.pieces[i].mat) == "steel" and pw.solver.holds[i] and not pw.interior[i] and pw.pieces[i].pos.y > 3.0:
			# A member with something that burns near it (desks, chairs, partitions).
			for j in pw._near(pw.pieces[i].pos, 2.5):
				if pw.interior[j] and (Structure.family(pw.pieces[j].mat) == "wood" or pw.pieces[j].mat == "fabric"):
					steel = i
					break
		if steel >= 0:
			break
	if steel < 0:
		print("(4) no steel member with furniture near it on the classic block: steel check skipped")
	else:
		ld.ignite_at(pw.pieces[steel].pos, 2.5)
		for k in 80:   # 20 s: 20 minutes of fire
			ld._step_heat(OuterLoads.HEAT_EVERY)
		print("(4) steel %s at %s beside burning furniture, 20 s: %.0f C, damage %.2f" % [pw.pieces[steel].role, pw.pieces[steel].pos.snapped(Vector3.ONE * 0.1), ld.temp.get(steel, 20.0), pw.damage[steel]])
		if ld.temp.get(steel, 20.0) < 400.0 or pw.damage[steel] < 0.2:
			_fail("a steel member beside a burning office should heat past 400 C and weaken")
	_drop(pair)
	# Heat handed in by another system (heat_from): this file only weakens what it heats, and lights nothing itself.
	pair = _fresh()
	pw = pair[0]
	ld = pair[1]
	var beam := -1
	for i in pw.pieces.size():
		if Structure.family(pw.pieces[i].mat) == "steel" and pw.solver.holds[i] and not pw.interior[i]:
			beam = i
			break
	ld.heat_from = func(): return {beam: 650.0}
	ld.ignite_at(pw.pieces[beam].pos, 3.0)
	ld._step_heat(OuterLoads.HEAT_EVERY)
	print("(4) steel at 650 C handed in from outside: damage %.2f (strength left %.2f), fires of its own %d" % [pw.damage[beam], OuterLoads.steel_strength(650.0), ld.burning.size()])
	if absf(pw.damage[beam] - (1.0 - OuterLoads.steel_strength(650.0)) / StructureSolver.DAMAGE_WEAKENS) > 0.03 or not ld.burning.is_empty():
		_fail("heat handed in from another system should weaken the steel by the curve and start no fire here")
	_drop(pair)
