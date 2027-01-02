extends SceneTree
## Checks live structures (LiveFrame: every building one physical structure in Jolt the whole time), and the frame
## check's handling of a building free to move as a whole. Four cases, each on its own classic block:
##   stands  - live, frame check: the hotel's front-left corner columns cut. It must stay standing (not break into
##             falling sections or rubble) and lean no more than a few degrees.
##   topple  - live, frame check: every hotel ground column but the back row cut, then the back row 1.5 s later (as
##             check_topple cuts). The hotel must lean, then go over toward the warehouse as one structure (most of its
##             blocks still joined when it passes 30 degrees), lean past 45, and strike the warehouse.
##   tower   - live, frame check: the glass tower's ground storey cut but for its back row of columns. It must go over
##             as a unit: past 45 degrees, its top storeys' centre moving metres sideways, with most of its blocks still
##             joined when it passes 30 degrees.
##   frame   - not live, frame check: the hotel's front-left half of the ground storey cut. Before the fix the frame
##             analysis found the rest free to rock, read every piece of it as loose and dropped all ~1,100 one by one:
##             the hotel crumbled straight down. It must now either stand or go over as one mass.
##   godot --headless --path godot/block-city --script res://tests/check_live.gd -- [case ...]   (all four when none)
## Exits with an error code if any case fails.

const RUN_FOR := {"stands": 8.0, "topple": 11.0, "tower": 9.0, "frame": 4.0}

var cases: Array = []
var case_i := -1
var name := ""
var top: Node3D
var pw: PieceWorld
var f := 0
var t := 0.0
var stage := 0
var who := ""
var site := Vector2.ZERO
var ground_h := 4.2
var upper := PackedInt32Array()
var roof := -1
var c0 := Vector3.ZERO
var max_lean := 0.0
var max_move := 0.0
var joined_at_30 := -1.0
var still0 := 0
var ok := true
var t_wall := 0


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if RUN_FOR.has(a):
			cases.append(a)
	if cases.is_empty():
		cases = ["stands", "topple", "tower", "frame"]


func _physics_process(dt: float) -> bool:
	f += 1
	if f < 2:
		return false
	if pw == null:
		case_i += 1
		if case_i >= cases.size():
			quit(0 if ok else 1)
			return true
		_start(cases[case_i])
		return false
	t += dt
	_track()
	if name == "topple" and stage == 1 and t >= 1.5:
		stage = 2
		_cut(func(_p): return true)
	if t >= RUN_FOR[name]:
		_finish()
	return false


func _start(c: String) -> void:
	name = c
	t = 0.0
	stage = 1
	max_lean = 0.0
	max_move = 0.0
	joined_at_30 = -1.0
	PieceWorld.check_kind = "frame"
	PieceWorld.live_mode = c != "frame"
	who = "glass tower" if c == "tower" else "hotel"
	site = Buildings.SITES.glass if c == "tower" else Buildings.SITES.hotel
	ground_h = 3.2 if c == "tower" else 4.2
	top = Node3D.new()
	get_root().add_child(top)
	top.add_child(World.new())
	pw = PieceWorld.new()
	pw.threaded = false
	top.add_child(pw)
	pw.build(top.get_child(0), Buildings.layout(1))
	if pw.check_in_use() != "frame":
		push_error("%s: the frame check isn't available (build native/ first)" % c)
		ok = false
	var r := _range(who)
	var hi := -INF
	upper = PackedInt32Array()
	for i in range(r[0], r[0] + r[1]):
		var p: Structure.Piece = pw.pieces[i]
		if p.pos.y > ground_h + 0.5 and not pw.interior[i] and p.mat != "glass":
			upper.append(i)
			if p.pos.y > hi and p.size.y <= 0.6 and minf(p.size.x, p.size.z) >= 0.8:
				hi = p.pos.y
				roof = i
	c0 = _com()
	match c:
		"stands": _cut(func(p): return p.pos.z > site.y - 2.2 and p.pos.x < site.x - 4.0)
		"topple": _cut(func(p): return p.pos.z > site.y - 2.2)
		"tower": _cut(func(p): return p.pos.z > site.y - 2.5)
		"frame": _cut(func(p): return p.pos.z > site.y - 2.2 and p.pos.x < site.x)
	still0 = _still_count()
	t_wall = Time.get_ticks_msec()


func _track() -> void:
	var lean := pw.transform_of(roof).basis.y.angle_to(Vector3.UP)
	max_lean = maxf(max_lean, lean)
	var d := _com() - c0
	max_move = maxf(max_move, Vector2(d.x, d.z).length())
	if joined_at_30 < 0.0 and lean > deg_to_rad(30.0) and pw.live != null:
		var census := pw.live.census(_owner(who))
		joined_at_30 = float(census.blocks) / maxf(float(_blocks_of(who)), 1.0)


func _finish() -> void:
	var still := _still_count()
	var d := _com() - c0
	var census := pw.live.census(_owner(who)) if pw.live != null else {}
	var secs := (Time.get_ticks_msec() - t_wall) / 1000.0
	print("%s: %s %d of %d still standing pieces stand, roof leaned %.0f deg at most, top storeys' centre moved %.1f m (most %.1f m sideways), toppled masses %d; live %s; %.1f s wall clock for %.0f s" % [
		name, who, still, still0, rad_to_deg(max_lean), d.length(), max_move, pw.stats.toppled, census, secs, RUN_FOR[name]])
	if pw.live != null:
		print("  live check: peak %.2f ms, torn %d, yielded %d, crushed %d, hinged %d, let go %d, handed over %d" % [
			pw.live.stats.check_ms_peak, pw.live.stats.torn, pw.live.stats.yielded, pw.live.stats.crushed,
			pw.live.stats.hinged, pw.live.stats.let_go, pw.live.stats.handed])
	match name:
		"stands":
			if still < still0 * 0.9:
				_fail("the hotel with a corner cut broke up: %d of %d pieces still stand" % [still, still0])
			if max_lean > deg_to_rad(4.0):
				_fail("the hotel with a corner cut leaned %.1f degrees" % rad_to_deg(max_lean))
		"topple", "tower":
			var wr := _range("warehouse")
			var struck := 0
			for i in range(wr[0], wr[0] + wr[1]):
				if not pw._still(i) or pw.damage[i] > 0.05:
					struck += 1
			print("  joined when it passed 30 degrees: %s; warehouse pieces off or damaged: %d" % [
				"%.0f%% of its blocks" % (joined_at_30 * 100.0) if joined_at_30 >= 0.0 else "never passed", struck])
			if max_lean < deg_to_rad(45.0):
				_fail("%s did not go over (leaned %.0f degrees at most)" % [who, rad_to_deg(max_lean)])
			if joined_at_30 < 0.7:
				_fail("%s did not go over as one structure (%.0f%% of its blocks joined at 30 degrees)" % [who, maxf(joined_at_30, 0.0) * 100.0])
			if max_move < (4.0 if name == "topple" else 8.0):
				_fail("%s's top storeys moved only %.1f m sideways" % [who, max_move])
			if name == "topple" and struck < 1:
				_fail("the toppled hotel did not reach the warehouse")
		"frame":
			if still < still0 * 0.6 and pw.stats.toppled < 1:
				_fail("the frame check dropped the hotel piece by piece: %d of %d pieces stand and nothing went over as one mass" % [still, still0])
	top.queue_free()
	pw = null


func _fail(msg: String) -> void:
	push_error("%s: %s" % [name, msg])
	ok = false


func _still_count() -> int:
	var r := _range(who)
	var n := 0
	for i in range(r[0], r[0] + r[1]):
		if pw._still(i):
			n += 1
	return n


func _blocks_of(building: String) -> int:
	var k := _owner(building)
	var n := 0
	for b in pw.live.blocks:
		if b.owner == k:
			n += 1
	return n


func _com() -> Vector3:
	var m := 0.0
	var c := Vector3.ZERO
	for i in upper:
		if pw.alive[i]:
			c += pw.transform_of(i).origin * pw.pieces[i].mass
			m += pw.pieces[i].mass
	return c / maxf(m, 1e-6)


func _owner(building: String) -> int:
	for k in pw.structures.size():
		if pw.structures[k].name == building:
			return k
	return -1


func _range(building: String) -> Array:
	var base := 0
	for s in pw.structures:
		if s.name == building:
			return [base, s.pieces.size()]
		base += s.pieces.size()
	return [0, 0]


## Takes out the building's ground-storey pieces (above the ground, below the first floor) that `test` picks.
func _cut(test: Callable) -> void:
	var r := _range(who)
	for i in range(r[0], r[0] + r[1]):
		var p: Structure.Piece = pw.pieces[i]
		if pw._still(i) and p.pos.y > 0.0 and p.pos.y < ground_h - 0.3 and test.call(p):
			pw.destroy(i)
