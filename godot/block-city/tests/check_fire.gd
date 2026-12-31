extends SceneTree
## Checks fire (scripts/fire.gd, stepped by OuterLoads):
##  (1) fire ratings: timber, fabric and shingle burn, concrete, steel, brick and glass don't; a material's own rating
##      in Structure.MATERIALS wins over the fallback table;
##  (2) spread and burn-out in what stands: timber lit at one end of the warehouse roof spreads to its neighbours,
##      chars, burns members through (they drop, as embers), and every piece that caught is out (charcoal) once the
##      fire has run its course; a burnt-out piece never catches again;
##  (3) spread over fallen rubble: two loose timber pieces lying close, one alight, the other catches from the hot air
##      (OuterLoads' grid of pieces as built can't see either);
##  (4) a charge's fireball sets fabric and thin timber close to it alight, and nothing far from it;
##  (5) caps: however much is lit at once, no more than Fire.MAX_BURNING burn, and the effects' particle pools never
##      grow.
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
	_check_props()
	_check_burn()
	_check_rubble()
	_check_fireball()
	_check_caps()
	quit(0 if ok else 1)
	return true


func _fresh() -> Array:
	var pw := PieceWorld.new()
	top.add_child(pw)
	pw.build(top.get_child(0), Generator.classic(1).structures)
	var ld := OuterLoads.new()
	top.add_child(ld)
	var fire := Fire.new()
	top.add_child(fire)
	fire.loads = ld
	ld.heat_from = fire.heat_map
	ld.char_from = fire.char_map
	ld.set_world(pw)
	fire.set_world(pw)
	pw.ignited.connect(func(i): fire.ignite(i, 0.2))
	return [pw, ld, fire]


## One step of a quarter of a second: the fire, then what its heat does (as the game runs them).
func _step(pair: Array) -> void:
	pair[2].step_fire(OuterLoads.HEAT_EVERY)
	pair[1]._step_heat(OuterLoads.HEAT_EVERY)


func _drop(pair: Array) -> void:
	pair[2].free()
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
func _check_props() -> void:
	for m in ["wood", "fabric", "shingle"]:
		if Fire.props(m).is_empty():
			_fail("%s should burn" % m)
	for m in ["concrete", "steel", "brick", "glass", "stone", "plaster"]:
		if not Fire.props(m).is_empty():
			_fail("%s should not burn" % m)
	var w := Fire.props("wood")
	var fab := Fire.props("fabric")
	print("(1) wood ignites at %.0f C, chars %.1f mm/min, full flame in %.0f fire-s; fabric %.0f C, %.0f mm/min, %.0f fire-s" % [w.ignite_c, w.char_mm_min, w.grow_s, fab.ignite_c, fab.char_mm_min, fab.grow_s])
	if fab.grow_s >= w.grow_s or fab.char_mm_min <= w.char_mm_min:
		_fail("upholstery should flare up and burn away far faster than timber")
	# A material's own rating wins (the materials' fire ratings, when they carry them).
	var own: Dictionary = Structure.MATERIALS.wood.duplicate()
	own["combustible"] = true
	own["ignite_c"] = 280.0
	if absf(Fire.rating(own, "wood").ignite_c - 280.0) > 0.01:
		_fail("a material's own ignition temperature should win over the fallback")
	# The material registry's shape: the fire entry one level down, with its own names.
	var reg := {"fire": {"combustible": true, "ignition_c": 260.0, "char_mm_min": 0.65, "hrr_kw_m2": 180.0, "smoke_k": 0.4, "grow_s": 200.0, "ember_s": 700.0}}
	var rr := Fire.rating(reg, "glulam")
	if absf(rr.ignite_c - 260.0) > 0.01 or absf(rr.hrr - 180.0) > 0.01 or absf(rr.char_mm_min - 0.65) > 0.001:
		_fail("the material registry's fire entry should be read")
	reg.fire.combustible = false
	if not Fire.rating(reg, "glulam").is_empty():
		_fail("a material the registry rates not combustible should not burn")
	own["combustible"] = false
	if not Fire.rating(own, "wood").is_empty():
		_fail("a material rated not combustible should not burn")


# (2) -----------------------------------------------------------------------------------------------------------------
func _check_burn() -> void:
	var pair := _fresh()
	var pw: PieceWorld = pair[0]
	var ld: OuterLoads = pair[1]
	var fire: Fire = pair[2]
	var r := _range(pw, "warehouse")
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
	var n0 := fire.ignite_at(pw.pieces[start].pos, 1.0)
	var caught_at := {}
	var max_burning := 0
	var looks := 0
	var steps := 0
	# Up to 6 minutes of play (6 fire-hours) at 4 steps a second, until nothing burns or glows.
	for k in 1440:
		_step(pair)
		steps += 1
		max_burning = maxi(max_burning, fire.burning.size())
		for i in fire.burning:
			if not caught_at.has(i):
				caught_at[i] = k
		if k % 8 == 7:
			pw.check_support()
			pw.flush_pending()
		if fire.burning.is_empty() and fire.embers.is_empty() and k > 40:
			break
	for i in caught_at:
		if pw.burn_look.has(i):
			looks += 1
	var still_burning := fire.burning.size() + fire.embers.size()
	var hottest_steel := 0.0
	var steel_weak := 0
	for j in fire.temp:
		if Structure.family(pw.pieces[j].mat) == "steel":
			hottest_steel = maxf(hottest_steel, fire.temp[j])
			if pw.damage[j] > 0.1:
				steel_weak += 1
	print("(2) hottest steel near it %.0f C, %d steel members weakened by the heat (OuterLoads, from the fire's heat)" % [hottest_steel, steel_weak])
	print("(2) warehouse roof fire: lit %d, caught %d in all (most at once %d), %d burnt through, %d out; %d drawn charred; done after %.0f s of play, %.1f ms of fire step at most" % [
		n0, fire.stats.ignited, max_burning, fire.stats.burnt_out, fire.stats.out, looks, steps * OuterLoads.HEAT_EVERY, fire.stats.ms_peak])
	if n0 < 1:
		_fail("the roof timber didn't catch")
	if fire.stats.ignited < n0 + 3:
		_fail("the fire didn't spread through the roof timber")
	if fire.stats.burnt_out < 1:
		_fail("nothing burnt through")
	if still_burning > 0:
		_fail("%d pieces were still burning or glowing after 6 fire-hours: the fire should burn itself out" % still_burning)
	if looks < caught_at.size() * 0.9:
		_fail("pieces that burned should be drawn charred")
	# Out is out: charcoal doesn't catch again.
	if not fire.out.is_empty():
		var i: int = fire.out.keys()[0]
		fire.ignite(i, 1.0)
		if fire.burning.has(i):
			_fail("a burnt-out piece caught fire again")
	_drop(pair)


# (3) -----------------------------------------------------------------------------------------------------------------
func _check_rubble() -> void:
	var pair := _fresh()
	var pw: PieceWorld = pair[0]
	var ld: OuterLoads = pair[1]
	var fire: Fire = pair[2]
	# Two timber pieces close together that can come loose.
	var a := -1
	var b := -1
	for i in fire.flammable:
		if pw.pieces[i].bolted or pw.pieces[i].mat == "fabric":
			continue
		for j in pw.pieces[i].neighbours:
			if j != i and not Fire.props(pw.pieces[j].mat).is_empty() and not pw.pieces[j].bolted:
				a = i
				b = j
				break
		if a >= 0:
			break
	if a < 0:
		_fail("no two touching timber pieces to try")
		_drop(pair)
		return
	pw.free_piece(a)
	pw.free_piece(b)
	if not (pw.moving[a] and pw.moving[b]):
		print("(3) the pair couldn't be loosened; rubble spread check skipped")
		_drop(pair)
		return
	fire.ignite(a, 0.6)
	var caught := -1
	for k in 240:
		_step(pair)
		if fire.burning.has(b) or fire.embers.has(b) or fire.out.has(b):
			caught = k
			break
		if OS.get_environment("FIRE_DBG") != "" and k % 8 == 0:
			print("  k=%d a burning %s inten %.2f at %s; b at %s temp %.0f; air cells %d, loose cells %d" % [k, fire.burning.has(a), fire.intensity(a), pw.transform_of(a).origin, pw.transform_of(b).origin, fire.temp.get(b, 20.0), fire.air.size(), fire._loose.size()])
	print("(3) loose timber beside a loose fire: caught after %s s of play (%d caught from the hot air in all)" % [str(caught * OuterLoads.HEAT_EVERY) if caught >= 0 else "never", fire.stats.spread_loose])
	if caught < 0:
		_fail("a loose piece of timber lying against a burning one should catch")
	_drop(pair)


# (4) -----------------------------------------------------------------------------------------------------------------
func _check_fireball() -> void:
	var pair := _fresh()
	var pw: PieceWorld = pair[0]
	var ld: OuterLoads = pair[1]
	var fire: Fire = pair[2]
	fire.rng.seed = 5
	# Furniture: the first piece of fabric inside a building, with the fireball a metre from it.
	var target := -1
	for i in fire.flammable:
		if pw.interior[i] and pw.pieces[i].mat == "fabric":
			target = i
			break
	if target < 0:
		for i in fire.flammable:
			if pw.interior[i]:
				target = i
				break
	if target < 0:
		_fail("no furniture that burns on the classic block")
		_drop(pair)
		return
	var at: Vector3 = pw.pieces[target].pos + Vector3(0.8, 0.3, 0)
	var tries := 0
	while not fire.burning.has(target) and tries < 6:
		fire.fireball(at, 1.0)
		tries += 1
	var far := 0
	for i in fire.burning:
		if pw.pieces[i].pos.distance_to(at) > 3.2 + pw.pieces[i].size.length():
			far += 1
	print("(4) fireball beside %s: alight after %d fireball(s); %d caught in all, %d far from it" % [pw.pieces[target].mat, tries, fire.burning.size(), far])
	if not fire.burning.has(target):
		_fail("a fireball a metre from furniture should set it alight")
	if far > 0:
		_fail("a fireball set things alight far beyond its reach")
	_drop(pair)


# (5) -----------------------------------------------------------------------------------------------------------------
func _check_caps() -> void:
	var pair := _fresh()
	var pw: PieceWorld = pair[0]
	var ld: OuterLoads = pair[1]
	var fire: Fire = pair[2]
	for i in fire.flammable:
		fire.ignite(i, 1.0)
	for k in 20:
		_step(pair)
	print("(5) %d pieces that burn on the block, all lit at once: %d burning (cap %d)" % [fire.flammable.size(), fire.burning.size(), Fire.MAX_BURNING])
	if fire.burning.size() > Fire.MAX_BURNING:
		_fail("more pieces burning than the cap")
	_drop(pair)
	var fx := Fx.new()
	top.add_child(fx)
	fx.setup(top.get_child(0) as World)
	fx.steady = true
	var before := {}
	for k in fx.debris_by:
		before[k] = (fx.debris_by[k] as GPUParticles3D).amount
	for n in 400:
		fx.burst(Vector3(n % 20, 6, n / 20), Vector3(0.6, 0.6, 0.6), ["concrete", "brick", "wood", "glass", "steel"][n % 5], Vector3(4, 6, 0), 1.0)
	var grew := false
	for k in fx.debris_by:
		if (fx.debris_by[k] as GPUParticles3D).amount != before[k]:
			grew = true
	print("(5) 400 pieces burst: %d pieces of solid debris thrown into fixed pools of %s" % [fx.debris_thrown, str(before)])
	if fx.debris_thrown < 400:
		_fail("bursting pieces should throw solid debris")
	if grew:
		_fail("the debris pools grew")
	fx.free()
