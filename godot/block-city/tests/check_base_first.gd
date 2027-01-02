extends SceneTree
## Checks that a building whose ground storey is cut gives from the bottom: the lowest storeys left standing start to
## move no later than the top ones (the roof, its parapet and trim don't come apart first), and the storeys above come
## down mostly joined, breaking up where they land. Run on the classic hotel and on a tall seeded building, each with a
## full cut of the ground storey and a partial one (the columns and walls along one side). For every storey it prints
## when its first piece and a tenth of its pieces moved more than 0.2 m in the first RUN_FOR seconds, and how much of
## the upper storeys' falling mass was in one body (sections joined by their folding hinges count as one) when the
## first floor had come down to the ground storey's height. Exits with an error code if a case fails.

const RUN_FOR := 2.5
const MOVED := 0.2
## The lowest standing storey may start this much later than the top one and still count as first (one physics step
## and the structural check's own delays are well under it).
const SLACK := 0.05
## How much of the upper storeys' falling mass must be in one body as it reaches the ground storey's height.
const JOINED := 0.6
const SEED := 9   # one brick building of 8 storeys on a concrete frame, about 30 m tall

var top: Node3D
var pw: PieceWorld
var f := 0
var t := 0.0
var case_n := -1
var cases: Array = []
var levels: Array = []          # heights of the floors' undersides, lowest first (above the ground storey)
var storey_of := {}             # piece -> storey (1 is the first floor's)
var count_of := {}              # storey -> structural pieces in it
var first_any := {}             # storey -> time its first piece moved
var first_tenth := {}           # storey -> time a tenth of its pieces moved
var moved := {}                 # piece -> true once moved
var moved_n := {}               # storey -> pieces moved
var joined := -1.0
var joined_t := -1.0
var upper_mass := 0.0
var bad := 0
var trace := OS.get_environment("BASE_TRACE") != ""


func _init() -> void:
	top = Node3D.new()
	get_root().add_child(top)
	top.add_child(World.new())
	var H: Vector2 = Buildings.SITES.hotel
	cases = [
		{"name": "hotel, whole ground storey", "map": "classic", "building": "hotel", "cut": func(_p): return true},
		{"name": "hotel, west columns (6 of 15)", "map": "classic", "building": "hotel", "cut": func(p): return p.pos.x < H.x - 1.0},
		{"name": "seed %d, whole ground storey" % SEED, "map": "seed", "building": "building 1", "cut": func(_p): return true},
		{"name": "seed %d, west third" % SEED, "map": "seed", "building": "building 1", "cut": null},
	]


func _physics_process(dt: float) -> bool:
	f += 1
	if f < 2:
		return false
	if case_n < 0 or t >= RUN_FOR:
		if case_n >= 0:
			_finish()
			pw.queue_free()
			pw = null
		case_n += 1
		if case_n >= cases.size():
			print("cases failing: ", bad)
			quit(1 if bad > 0 else 0)
			return true
		_start(cases[case_n])
		return false
	t += dt
	_watch()
	return false


func _start(c: Dictionary) -> void:
	t = 0.0
	first_any.clear(); first_tenth.clear(); moved.clear(); moved_n.clear(); storey_of.clear(); count_of.clear()
	joined = -1.0
	joined_t = -1.0
	pw = PieceWorld.new()
	pw.threaded = false
	top.add_child(pw)
	if c.map == "classic":
		pw.build(top.get_child(0), Buildings.layout(1))
	else:
		pw.build(top.get_child(0), Generator.map(SEED, 1, [], false).structures)
	var r := _range(c.building)
	# The floors: undersides of the broad flat pieces that hold something up, at least six at one height.
	var at := {}
	for i in range(r[0], r[0] + r[1]):
		var p: Structure.Piece = pw.pieces[i]
		if _structural(i) and p.size.y <= 0.6 and minf(p.size.x, p.size.z) >= 0.8 and p.pos.y > 1.0:
			var y := snappedf(p.pos.y - p.size.y / 2, 0.1)
			at[y] = at.get(y, 0) + 1
	levels = []
	for y in at:
		if at[y] >= 6:
			levels.append(y)
	levels.sort()
	var g: float = levels[0]
	upper_mass = 0.0
	for i in range(r[0], r[0] + r[1]):
		if not _structural(i):
			continue
		var p: Structure.Piece = pw.pieces[i]
		var s := 0
		for y in levels:
			if p.pos.y - p.size.y / 2 >= y - 0.05:
				s += 1
		if s == 0:
			continue
		storey_of[i] = s
		count_of[s] = count_of.get(s, 0) + 1
		upper_mass += p.mass
	var cut: Variant = c.cut
	if cut == null:
		# A third of the way across from the west end.
		var x0 := INF
		var x1 := -INF
		for i in range(r[0], r[0] + r[1]):
			x0 = minf(x0, pw.pieces[i].pos.x)
			x1 = maxf(x1, pw.pieces[i].pos.x)
		var edge := x0 + (x1 - x0) / 3.0
		cut = func(p): return p.pos.x < edge
	var n := 0
	for i in range(r[0], r[0] + r[1]):
		var p: Structure.Piece = pw.pieces[i]
		if pw._still(i) and not pw.interior[i] and p.pos.y > 0.0 and p.pos.y < g - 0.3 and cut.call(p):
			pw.destroy(i)
			n += 1
	pw.check_support()
	print("%s: %d pieces cut; floors at %s; %d storeys above the cut" % [c.name, n, str(levels), levels.size()])


func _structural(i: int) -> bool:
	return not pw.interior[i] and pw.pieces[i].mat != "glass"


func _watch() -> void:
	for i in storey_of:
		if moved.has(i):
			continue
		var gone: bool = not pw.alive[i] or pw.transform_of(i).origin.distance_to(pw.pieces[i].pos) > MOVED
		if not gone:
			continue
		moved[i] = true
		var s: int = storey_of[i]
		moved_n[s] = moved_n.get(s, 0) + 1
		if not first_any.has(s):
			first_any[s] = t
			if trace:
				print("    storey %d first: %s %s at %s alive %d cluster %d moving %d" % [s, pw.pieces[i].mat, pw.pieces[i].kind, pw.pieces[i].pos, pw.alive[i], pw.cluster_of[i], pw.moving[i]])
		if not first_tenth.has(s) and moved_n[s] >= maxi(1, count_of[s] / 10):
			first_tenth[s] = t
	if joined >= 0.0:
		return
	# Has the first floor come down to the ground storey's height (fallen most of the way through it)?
	var drop := 0.0
	var m := 0.0
	for i in storey_of:
		if storey_of[i] == 1 and pw.alive[i]:
			drop += (pw.pieces[i].pos.y - pw.transform_of(i).origin.y) * pw.pieces[i].mass
			m += pw.pieces[i].mass
	if m <= 0.0 or drop / m < levels[0] * 0.6:
		return
	joined_t = t
	# Bodies joined by folding hinges count as one.
	var root := {}
	for k in pw.clusters.size():
		root[k] = k
	for l in pw.links:
		var a := _find(root, l[1])
		var b := _find(root, l[2])
		if a != b:
			root[a] = b
	var by := {}
	var falling := 0.0
	for i in storey_of:
		if not moved.has(i) or not pw.alive[i]:
			continue
		falling += pw.pieces[i].mass
		var k: int = pw.cluster_of[i]
		if k < 0:
			continue
		var g := _find(root, k)
		by[g] = by.get(g, 0.0) + pw.pieces[i].mass
	var most := 0.0
	for g in by:
		most = maxf(most, by[g])
	joined = most / maxf(falling, 1e-6)


func _find(root: Dictionary, k: int) -> int:
	while root[k] != k:
		k = root[k]
	return k


func _finish() -> void:
	var c: Dictionary = cases[case_n]
	var top_s: int = levels.size()
	var line := "  storeys (first piece / a tenth moved, s):"
	for s in range(1, top_s + 1):
		line += " %d: %s/%s" % [s, _ts(first_any.get(s, -1.0)), _ts(first_tenth.get(s, -1.0))]
	print(line)
	if joined >= 0.0:
		print("  first floor reached the ground storey's height at %.2f s; %.0f%% of the falling upper mass in one body" % [joined_t, joined * 100.0])
	else:
		print("  the first floor did not come down through the ground storey in %.1f s" % RUN_FOR)
	var ok := true
	# The lowest storey to move at all must not start after the top one does.
	var low: float = first_tenth.get(1, INF)
	var high: float = first_tenth.get(top_s, INF)
	var low_any: float = first_any.get(1, INF)
	var high_any: float = first_any.get(top_s, INF)
	if high < INF and low > high + SLACK:
		push_error("%s: the top storey came apart (%.2f s) before the first floor gave (%.2f s)" % [c.name, high, low])
		ok = false
	if high_any < INF and low_any > high_any + SLACK:
		push_error("%s: a piece of the top storey moved (%.2f s) before any of the first floor (%.2f s)" % [c.name, high_any, low_any])
		ok = false
	if joined >= 0.0 and joined < JOINED:
		push_error("%s: only %.0f%% of the upper storeys came down joined" % [c.name, joined * 100.0])
		ok = false
	if not ok:
		bad += 1


static func _ts(v: float) -> String:
	return "-" if v < 0.0 else "%.2f" % v


func _range(name: String) -> Array:
	var base := 0
	for s in pw.structures:
		if s.name == name:
			return [base, s.pieces.size()]
		base += s.pieces.size()
	return [0, 0]
