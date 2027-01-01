extends SceneTree
## Checks that the hotel topples onto the warehouse with real charges, as a player would set it up: one standard charge
## at the foot of each of its ten front and middle ground columns (the --topple shot's plan, every column but the back
## row), placed and fired through Charges and set off by PieceWorld's blasts exactly as the game does. check_topple cuts
## the same columns out directly; here the blasts decide what goes, what is only knocked loose and what is left. The
## storeys above must go over as one mass toward the cut side (the roof leaning past 45 degrees, the upper storeys'
## centre of mass moving several metres south) and the warehouse across the square must lose pieces. Exits with an error
## code if not.

const G := 4.2   # the hotel's ground storey (buildings.gd)
const RUN_FOR := 12.0

var top: Node3D
var pw: PieceWorld
var rig: Charges
var f := 0
var t := 0.0
var roof := -1
var upper := PackedInt32Array()
var start_com := Vector3.ZERO
var max_lean := 0.0
var max_south := 0.0
var lean_at := -1.0      # seconds after firing when the roof first leaned past 45 degrees
var t0 := 0
var trace := OS.get_environment("TOPPLE_TRACE") != ""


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
		pw.solver.debug_tip = OS.get_environment("TOPPLE_DEBUG") != ""
		rig = Charges.new()
		top.add_child(rig)
		var r := _range("hotel")
		var hi := -INF
		for i in range(r[0], r[0] + r[1]):
			var p: Structure.Piece = pw.pieces[i]
			if p.pos.y > G + 0.5 and not pw.interior[i] and p.mat != "glass":
				upper.append(i)
				if p.pos.y > hi and p.size.y <= 0.6 and minf(p.size.x, p.size.z) >= 0.8:
					hi = p.pos.y
					roof = i
		# The --topple shot's plan (main.gd, script_hotel): a charge just off the south face of each column's foot.
		var cols := pw.ground_columns("hotel", func(p): return p.pos.z > H.y - 2.2, 10)
		for i in cols:
			var p: Structure.Piece = pw.pieces[i]
			rig.add(Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3))
		if rig.count() != 10:
			push_error("expected 10 charges on the hotel's front and middle columns, placed %d" % rig.count())
			quit(1)
			return true
		start_com = _com()
		rig.fire()
		t0 = Time.get_ticks_msec()
		return false
	t += dt
	for c in rig.step(dt):
		pw.queue_blast(c.at, 1.0, c.kind)
	var lean := pw.transform_of(roof).basis.y.angle_to(Vector3.UP)
	max_lean = maxf(max_lean, lean)
	if lean_at < 0.0 and lean > deg_to_rad(45.0):
		lean_at = t
	max_south = maxf(max_south, _com().z - start_com.z)
	if trace and int(t / 0.5) != int((t - dt) / 0.5):
		print("t %.1f lean %.1f deg, centre moved %.2f m, masses %d, crushed %d" % [t, rad_to_deg(lean), _com().z - start_com.z, pw.stats.toppled, pw.stats.crushed])
	if t < RUN_FOR:
		return false
	var wr := _range("warehouse")
	var hurt := 0
	var freed := 0
	for i in range(wr[0], wr[0] + wr[1]):
		if not pw._still(i):
			freed += 1
		elif pw.damage[i] > 0.05:
			hurt += 1
	print("charges: %d fired; toppled masses: %d; roof leaned %.0f deg at most (past 45 at %.1f s); upper storeys' centre moved %.1f m south" % [
		rig.history.size(), pw.stats.toppled, rad_to_deg(max_lean), lean_at, max_south])
	print("warehouse: %d pieces freed, %d damaged, of %d; %.1f s wall clock for %.0f s" % [freed, hurt, wr[1], (Time.get_ticks_msec() - t0) / 1000.0, RUN_FOR])
	var ok := true
	# A live structure (LiveFrame) goes over by the physics as the one structure it is, not as a toppling mass.
	if pw.stats.toppled < 1 and pw.live == null:
		push_error("the charged hotel did not go over as one mass")
		ok = false
	if max_lean < deg_to_rad(45.0) or max_south < 4.0:
		push_error("the charged hotel's upper storeys did not topple toward the cut side")
		ok = false
	if freed < 1:
		push_error("the toppled hotel did not knock any of the warehouse's pieces loose")
		ok = false
	quit(0 if ok else 1)
	return true


func _com() -> Vector3:
	var m := 0.0
	var c := Vector3.ZERO
	for i in upper:
		if pw.alive[i]:
			c += pw.transform_of(i).origin * pw.pieces[i].mass
			m += pw.pieces[i].mass
	return c / maxf(m, 1e-6)


func _range(name: String) -> Array:
	var base := 0
	for s in pw.structures:
		if s.name == name:
			return [base, s.pieces.size()]
		base += s.pieces.size()
	return [0, 0]
