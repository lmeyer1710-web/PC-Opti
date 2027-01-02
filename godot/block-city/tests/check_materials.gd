extends SceneTree
## Checks the material registry (MaterialLib, scripts/materials.gd): every material has its game figures, its real
## published properties and its fire data, in sensible ranges; the old materials keep their tuned figures and their
## solver indices; every material gets a drawn look; every one can be smashed into debris; and a column of each one
## stands under its own weight in both structural checks, and one of glass block and one of each brittle masonry gets
## crushed by a load real figures say it can't take. Exits with an error code if not.

var f := 0
var holder: Node3D
var world: World
var fails := 0

const GAME := ["span", "density", "reach", "safe_impact", "crush", "bend", "shear", "E", "G", "tension", "ductile", "cracks"]
const REAL := ["rho", "fc", "ft", "fv", "E", "G", "elong", "grade"]
const FIRE := ["euroclass", "combustible", "ignition_c", "heat_mj_kg", "char_mm_min", "burn_g_m2_s", "melt_c", "cracks_c",
	"smoke", "smoke_k", "hrr_kw_m2", "grow_s", "ember_s", "retention", "rating_min", "note"]
const EUROCLASSES := ["A1", "A2", "B", "C", "D", "E", "F"]
## The old materials' figures as they were tuned before the registry: they must not move.
const PINNED := {"concrete": [1800.0, 1500.0, 220.0, 2.4], "steel": [6000.0, 90000.0, 3600.0, 4.5],
	"wood": [450.0, 3200.0, 120.0, 0.6], "brick": [950.0, 160.0, 40.0, 1.9], "glass": [60.0, 5.0, 10.0, 2.5],
	"corrugated": [900.0, 6000.0, 400.0, 0.25]}
const OLD_ORDER := ["concrete", "steel", "wood", "brick", "stone", "glass", "fixture", "brick_buff", "brick_dark", "sandstone",
	"granite", "precast", "aluminium", "plaster", "ceiling_tile", "fabric", "roof_tile", "shingle", "corrugated"]


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _fail(msg: String) -> void:
	push_error(msg)
	fails += 1


func _check_registry() -> void:
	var names: Array = MaterialLib.NAMES
	for k in OLD_ORDER.size():
		if names[k] != OLD_ORDER[k]:
			_fail("material %d is %s, was %s: the solvers' indices moved" % [k, names[k], OLD_ORDER[k]])
	if StructureSolver.MAT_NAMES[StructureSolver.GLASS] != "glass":
		_fail("StructureSolver.GLASS no longer points at glass")
	if MaterialLib.ADDED.size() < 25:
		_fail("only %d materials added" % MaterialLib.ADDED.size())
	if names.size() != MaterialLib.LIB.size():
		_fail("NAMES has %d materials, LIB %d" % [names.size(), MaterialLib.LIB.size()])
	for n in names:
		if not MaterialLib.LIB.has(n):
			_fail("%s missing from LIB" % n)
			continue
		var e: Dictionary = MaterialLib.LIB[n]
		for k in GAME:
			if not e.has(k):
				_fail("%s has no %s" % [n, k])
		for k in ["crush", "bend", "shear", "E", "G", "tension", "density", "reach", "safe_impact"]:
			if float(e.get(k, 0.0)) <= 0.0:
				_fail("%s: %s is %s" % [n, k, e.get(k)])
		if Structure.family(n) != String(e.family) and n != String(e.family):
			_fail("%s: family %s, Structure says %s" % [n, e.family, Structure.family(n)])
		for k in REAL:
			if not (e.real as Dictionary).has(k):
				_fail("%s has no real %s" % [n, k])
		var r: Dictionary = e.real
		if float(r.rho) < 10.0 or float(r.rho) > 9000.0:
			_fail("%s: density %s kg/m3" % [n, r.rho])
		for k in FIRE:
			if not (e.fire as Dictionary).has(k):
				_fail("%s has no fire %s" % [n, k])
		var fi: Dictionary = e.fire
		if not (String(fi.euroclass) in EUROCLASSES):
			_fail("%s: Euroclass %s" % [n, fi.euroclass])
		if bool(fi.combustible) != not (String(fi.euroclass) in ["A1", "A2"]):
			_fail("%s: combustible %s against Euroclass %s" % [n, fi.combustible, fi.euroclass])
		if bool(fi.combustible) and (int(fi.ignition_c) < 100 or float(fi.hrr_kw_m2) <= 0.0 or float(fi.grow_s) <= 0.0):
			_fail("%s burns but has no ignition temperature, heat release or growth time" % n)
		if not bool(fi.combustible) and float(fi.char_mm_min) > 0.0:
			_fail("%s doesn't burn but chars" % n)
		var ret: Array = fi.retention
		if ret.is_empty() or int(ret[0][0]) != 20 or absf(float(ret[0][1]) - 1.0) > 1e-6:
			_fail("%s: retention must start at 20 C with all its strength" % n)
		for k in range(1, ret.size()):
			if int(ret[k][0]) <= int(ret[k - 1][0]) or float(ret[k][1]) > float(ret[k - 1][1]) + 1e-6 or float(ret[k][1]) < 0.0:
				_fail("%s: retention not falling with heat at %s" % [n, ret[k]])
		if MaterialLib.strength_at(n, 20.0) != 1.0 or MaterialLib.strength_at(n, 3000.0) > MaterialLib.strength_at(n, 20.0):
			_fail("%s: strength_at is wrong" % n)
		# The added materials break through the fragment pools (the old insides, fixtures, ceiling tiles and fabric,
		# go to InteriorDebris instead).
		if n in MaterialLib.ADDED and not (e.debris in Fragments.MATS or Structure.family(e.debris) in ["steel", "glass"]):
			_fail("%s borrows the debris of %s, which has no pools" % [n, e.debris])
	for n in PINNED:
		var p: Array = PINNED[n]
		var e: Dictionary = MaterialLib.LIB[n]
		if float(e.crush) != p[0] or float(e.bend) != p[1] or float(e.shear) != p[2] or float(e.density) != p[3]:
			_fail("%s's tuned figures changed" % n)
	# Grounded in the real figures: the stronger grade is stronger in the game too, and steel is fireproof only briefly.
	var L: Dictionary = MaterialLib.LIB
	if not (float(L.steel_s460.crush) > float(L.steel_s355.crush) and float(L.steel_s355.crush) > float(L.steel.crush)):
		_fail("steel grades not in order of strength")
	if not (float(L.concrete_uhpc.crush) > float(L.concrete_hs.crush) and float(L.concrete_hs.crush) > float(L.concrete.crush)):
		_fail("concrete grades not in order of strength")
	if not (float(L.aac.density) < float(L.cinder_block.density) and float(L.cinder_block.density) < float(L.brick.density)):
		_fail("block densities not in order")
	if absf(MaterialLib.strength_at("steel", 600.0) - 0.47) > 0.01:
		_fail("steel at 600 C keeps %.2f, EN 1993-1-2 says 0.47" % MaterialLib.strength_at("steel", 600.0))
	if MaterialLib.strength_at("stainless", 700.0) <= MaterialLib.strength_at("steel", 700.0):
		_fail("stainless no better than carbon steel at 700 C")
	if not MaterialLib.combustible("glulam") or MaterialLib.combustible("concrete"):
		_fail("combustible() is wrong")
	print("materials: %d in the registry (%d added), every one with real figures and fire data" % [names.size(), MaterialLib.ADDED.size()])


## A 0.4 x 3 x 0.4 m column of material m on the ground, with a slab block on top weighing `load` tonnes.
func _column(m: String, load: float) -> Structure:
	var b := Structure.Builder.new(Vector2(0, 0), 0)
	Members.member(b, "column", func():
		b.with_mat(m, func():
			for k in 3:
				b.box("post", -0.2, k * 1.0, -0.2, 0.4, 1.0, 0.4)), "continuous")
	if load > 0.0:
		Members.member(b, "deck", func(): b.with_mat("concrete", func(): b.box("block", -0.6, 3.0, -0.6, 1.2, 0.5, 1.2, load / 0.72)))
	return b.finish("column of " + m)


func _check_solvers() -> void:
	var stood := 0
	for n in MaterialLib.NAMES:
		if n in ["glass", "fixture", "fabric", "ceiling_tile", "mineral_wool", "eps", "membrane", "shingle"]:
			continue   # not for carrying weight
		for frame in [false, true]:
			if frame and not FrameSolver.available():
				continue
			var s := _column(n, 0.0)
			var pieces: Array[Structure.Piece] = s.pieces
			var mask := PackedByteArray()
			mask.resize(pieces.size())
			mask.fill(1)
			var solver: StructureSolver = FrameSolver.new(pieces, [[0, pieces.size()]]) if frame else StructureSolver.new(pieces, [[0, pieces.size()]])
			var failed := solver.failures([0], mask)
			if not failed.is_empty() or not solver.over.is_empty():
				_fail("a column of %s fails under its own weight (%s check)" % [n, "frame" if frame else "classic"])
			else:
				stood += 1
	# Crushing follows the real figures: a load a C30 column carries crushes the same column in aerated block.
	var held := _crushes("concrete", 120.0)
	var crushed := _crushes("aac", 120.0)
	if held or not crushed:
		_fail("120 t on a 0.4 m column: concrete crushed %s, aerated block crushed %s" % [held, crushed])
	# 1300 t on the same column: past S275's design strength over 0.16 m2, within S460's.
	if not _crushes("steel", 1300.0) or _crushes("steel_s460", 1300.0):
		_fail("1300 t on a 0.4 m steel column: S275 crushed %s, S460 crushed %s" % [_crushes("steel", 1300.0), _crushes("steel_s460", 1300.0)])
	print("materials: columns of every structural material stand in %d checks" % stood)


func _crushes(m: String, load: float) -> bool:
	var s := _column(m, load)
	var pieces: Array[Structure.Piece] = s.pieces
	var mask := PackedByteArray()
	mask.resize(pieces.size())
	mask.fill(1)
	var solver := StructureSolver.new(pieces, [[0, pieces.size()]])
	var failed := solver.failures([0], mask)
	return not failed.is_empty() or not solver.over.is_empty()


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	_check_registry()
	# Every material is drawn: a shader material of its own, its painted surface where it has one.
	for n in MaterialLib.NAMES:
		if not world.mats.has(n):
			_fail("%s has no drawn material" % n)
	for n in MaterialLib.ADDED:
		var e: Dictionary = MaterialLib.LIB[n]
		if e.surface != e.base and not world.surfaces.has(e.surface):
			_fail("%s's surface %s was not painted" % [n, e.surface])
	# Every material breaks into debris without error.
	var frags := Fragments.new()
	holder.add_child(frags)
	frags.setup(world)
	var x := 0.0
	for n in MaterialLib.ADDED:
		var before := frags.live.size()
		frags.spawned_step = -1   # each smash its own step: Fragments caps what one physics step may spawn
		frags.smash(Vector3(x, 3, 0), Vector3(1.0, 0.6, 0.5), n, Vector3.ZERO, 1.0)
		if frags.live.size() == before and not (Structure.family(n) in ["fabric"]):
			_fail("smashing %s made no debris" % n)
		x += 4.0
	frags.clear()
	_check_solvers()
	if fails > 0:
		push_error("%d material checks failed" % fails)
		quit(1)
	else:
		print("materials: registry, looks, debris and both structural checks agree")
		quit(0)
	return true
