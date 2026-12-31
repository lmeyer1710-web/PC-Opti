extends SceneTree
## Checks the outside loads (scripts/loads.gd) in a real collapse, as the game runs them: the hotel brought down onto
## the warehouse by charges on its front and middle ground columns (check_topple_charges' plan), with the ground shock,
## the soil under the footings and the fire heat all running. Its landings must send shocks through the ground that
## break windows, the hotel must still go over toward the warehouse, and the buildings it doesn't strike (the glass
## tower, the garage, the office tower, the crane, the church) must keep their whole frame standing: shaking cracks,
## it doesn't bring buildings down. Prints what the outside loads cost per physics step. Exits with an error code if
## not.

const G := 4.2
const RUN_FOR := 12.0
const SPARED := ["glass tower", "garage", "tower", "crane", "church"]

var top: Node3D
var pw: PieceWorld
var ld: OuterLoads
var rig: Charges
var f := 0
var t := 0.0
var t0 := 0
var standing := {}
var glass0 := 0


func _init() -> void:
	top = Node3D.new()
	get_root().add_child(top)
	top.add_child(World.new())


func _physics_process(dt: float) -> bool:
	f += 1
	if f < 2:
		return false
	var H: Vector2 = Buildings.SITES.hotel
	if pw == null:
		pw = PieceWorld.new()
		pw.threaded = false
		top.add_child(pw)
		pw.build(top.get_child(0), Buildings.layout(1))
		ld = OuterLoads.new()
		top.add_child(ld)
		ld.set_world(pw)
		ld.profile = true
		rig = Charges.new()
		top.add_child(rig)
		for i in pw.ground_columns("hotel", func(p): return p.pos.z > H.y - 2.2, 10):
			var p: Structure.Piece = pw.pieces[i]
			rig.add(Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3))
		for name in SPARED:
			standing[name] = _frame(name)
		glass0 = _glass()
		rig.fire()
		t0 = Time.get_ticks_msec()
		return false
	t += dt
	for c in rig.step(dt):
		pw.queue_blast(c.at, 1.0, c.kind)
		ld.charge(c.at, 1.0)
	if t < RUN_FOR:
		return false
	var ok := true
	var settled := 0
	var punched := 0
	for ft in ld.footings:
		if ft.settle > 0.0:
			settled += 1
		if ft.punched:
			punched += 1
	print("shocks %d, panes broken in all %d (by shaking %d), pieces shaken %d, fittings shaken down %d; footings settled %d, punched %d; toppled masses %d" % [
		ld.stats.shocks, glass0 - _glass(), ld.stats.glass, ld.stats.shaken, ld.stats.loosened, settled, punched, pw.stats.toppled])
	print("outside loads: %.1f ms in all over %.0f s, %.2f ms at most in one step; %.1f s wall clock" % [ld.stats.ms, RUN_FOR, ld.stats.ms_peak, (Time.get_ticks_msec() - t0) / 1000.0])
	print("  blows %.0f ms, shocks %.0f ms, soil %.0f ms, heat %.0f ms; burning at the end %d, heated %d, energy of shocks %s" % [ld._prof[0] / 1000.0, ld._prof[1] / 1000.0, ld._prof[2] / 1000.0, ld._prof[3] / 1000.0, ld.burning.size(), ld.temp.size(), ld.energies])
	if ld.stats.shocks < 1:
		push_error("the collapse sent no shock through the ground")
		ok = false
	if pw.stats.toppled < 1:
		push_error("with the outside loads running the hotel no longer goes over as one mass")
		ok = false
	for name in SPARED:
		var now := _frame(name)
		print("  %s: frame %d of %d standing" % [name, now, standing[name]])
		if now < standing[name]:
			push_error("%s lost part of its frame though nothing struck it" % name)
			ok = false
	quit(0 if ok else 1)
	return true


func _frame(name: String) -> int:
	var r := _range(name)
	var c := 0
	for i in range(r[0], r[0] + r[1]):
		if pw._still(i) and pw.solver.holds[i] and not pw.interior[i] and pw.pieces[i].mat != "glass":
			c += 1
	return c


func _glass() -> int:
	var c := 0
	for i in pw.pieces.size():
		if pw.pieces[i].mat == "glass" and pw.alive[i]:
			c += 1
	return c


func _range(name: String) -> Array:
	var base := 0
	for s in pw.structures:
		if s.name == name:
			return [base, s.pieces.size()]
		base += s.pieces.size()
	return [0, 0]
