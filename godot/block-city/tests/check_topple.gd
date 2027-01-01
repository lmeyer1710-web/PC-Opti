extends SceneTree
## Checks that a building can be toppled onto the one beside it. On the classic block the hotel's ground storey is cut
## on its south side first (the front and middle rows of columns, toward the warehouse across the square) and on its
## north side 1.5 s later. The storeys above must go over as one mass toward the cut side (the roof leaning well over,
## its centre of mass moving south) and turn on over the edge its base lands on. How far it reaches toward the warehouse
## and what damage the warehouse takes are printed: the warehouse stands about 17 m off the hotel's front, and the
## toppled storeys come down on it (furthest piece z 18 to 23, the wall at z 8.5), so some of its pieces must be freed
## or damaged. Exits with an error code if the hotel does not topple or the warehouse comes through untouched.

const G := 4.2   # the hotel's ground storey (buildings.gd)
const SECOND_CUT := 1.5
const RUN_FOR := 11.0

var top: Node3D
var pw: PieceWorld
var f := 0
var t := 0.0
var stage := 0
var roof := -1
var upper := PackedInt32Array()
var start_com := Vector3.ZERO
var max_lean := 0.0
var max_south := 0.0
var lean_at_cut := 0.0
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
	if stage == 0:
		pw = PieceWorld.new()
		pw.threaded = false
		top.add_child(pw)
		pw.build(top.get_child(0), Buildings.layout(1))
		pw.solver.debug_tip = OS.get_environment("TOPPLE_DEBUG") != ""
		var r := _range("hotel")
		var hi := -INF
		for i in range(r[0], r[0] + r[1]):
			var p: Structure.Piece = pw.pieces[i]
			if p.pos.y > G + 0.5 and not pw.interior[i] and p.mat != "glass":
				upper.append(i)
				if p.pos.y > hi and _flat(p):
					hi = p.pos.y
					roof = i
		start_com = _com()
		_cut(func(p: Structure.Piece): return p.pos.z > H.y - 2.2)
		stage = 1
		t0 = Time.get_ticks_msec()
		return false
	t += dt
	var tr := pw.transform_of(roof)
	var lean := tr.basis.y.angle_to(Vector3.UP)
	max_lean = maxf(max_lean, lean)
	max_south = maxf(max_south, _com().z - start_com.z)
	if trace and int(t / 0.25) != int((t - dt) / 0.25):
		print("t %.2f lean %.1f deg, centre moved %.2f m, masses %d, struck %d, crushed %d, reach %.1f" % [t, rad_to_deg(lean), _com().z - start_com.z, pw.stats.toppled, pw.stats.struck, pw.stats.crushed, _reach()])
	if stage == 1 and t >= SECOND_CUT:
		lean_at_cut = max_lean
		_cut(func(p: Structure.Piece): return true)
		stage = 2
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
	var reach := -INF
	for i in upper:
		if pw.alive[i]:
			reach = maxf(reach, pw.transform_of(i).origin.z)
	print("toppled masses: %d; roof leaned %.0f deg by the second cut, %.0f deg at most; upper storeys' centre moved %.1f m south; furthest piece at z %.1f (warehouse wall at z %.1f)" % [
		pw.stats.toppled, rad_to_deg(lean_at_cut), rad_to_deg(max_lean), max_south, reach, Buildings.SITES.warehouse.y - 4.5])
	print("warehouse: %d pieces freed, %d damaged, of %d (struck %d times); %.1f s wall clock for %.0f s" % [freed, hurt, wr[1], pw.stats.struck, (Time.get_ticks_msec() - t0) / 1000.0, RUN_FOR])
	var ok := true
	# A live structure (LiveFrame) goes over by the physics as the one structure it is, not as a toppling mass.
	if (pw.stats.toppled < 1 and pw.live == null) or lean_at_cut < deg_to_rad(0.5):
		push_error("the hotel did not start to go over as one mass after the first cut")
		ok = false
	if max_lean < deg_to_rad(45.0) or max_south < 4.0:
		push_error("the hotel's upper storeys did not topple toward the cut side")
		ok = false
	if freed + hurt < 1:
		push_error("the toppled hotel did not damage the warehouse beside it")
		ok = false
	quit(0 if ok else 1)
	return true


func _reach() -> float:
	var reach := -INF
	for i in upper:
		if pw.alive[i]:
			reach = maxf(reach, pw.transform_of(i).origin.z)
	return reach


static func _flat(p: Structure.Piece) -> bool:
	return p.size.y <= 0.6 and minf(p.size.x, p.size.z) >= 0.8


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


## Takes out the hotel's ground-storey pieces (above the ground, below the first floor's beams) that `test` picks, and
## lets the structural check run.
func _cut(test: Callable) -> void:
	var r := _range("hotel")
	for i in range(r[0], r[0] + r[1]):
		var p: Structure.Piece = pw.pieces[i]
		if pw._still(i) and p.pos.y > 0.0 and p.pos.y < G - 0.3 and test.call(p):
			pw.destroy(i)
	pw.check_support()
