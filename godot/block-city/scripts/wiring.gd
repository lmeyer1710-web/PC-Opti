class_name Wiring
extends Node3D
## The wiring inside the buildings, and the lights on it. Nothing of it is drawn: it is followed through the structure.
## Each building on the grid takes its supply where its service drop is tied, and from there the circuits run through
## the pieces that touch (columns, beams, slabs, walls: never glass, trim or the fixtures themselves), by the shortest
## way, to every light fixture. A fixture is lit while its building is on the grid (cables.gd) and every piece on its
## circuit, back to the supply, still stands where it was built. Cut one (blown out, fallen, knocked loose) and every
## light beyond it flickers out; while the building is still live, the cut wiring arcs in the rubble for a while.
##
## A window is lit while a fixture near it, on its storey, is lit. A few real lights (no shadows) sit among the lit
## fixtures, one for each group of them, so lit rooms throw light on their walls and ceilings; each goes out with its
## group. They are the only cost beyond the fixtures' own small pieces.

const STEP := 0.2                  # s between checks of the circuits
const ON_SHARE := 24               # % of fixtures switched on (the rest of the rooms are empty)
const WINDOW_REACH := 2.6         # m: a lit fixture lights the windows of its room, this near it on its storey
const MAX_LIGHTS := 40             # real lights on the whole block
const GROUP := 7.0                 # m: fixtures on a storey within one cell this wide share a real light
const LIGHT_RANGE := 6.5
const LIGHT_ENERGY := 0.9
const MAX_ARCS := 8                # cut wires arcing at once
const ARC_FOR := 18.0              # s a cut wire in a live building keeps arcing

var pw: PieceWorld
var cables: Cables
var parent := {}                   # piece -> the piece its supply comes through (-1 at the supply)
var fixtures: Array = []           # {i, mount, building, on}
var windows: Array = []            # {i, feeds: fixture entries that light it, lit}
var lights: Array = []             # {light, feeds}
var arcs: Array = []               # [piece, seconds left, seconds to the next arc]
var arced := {}                    # pieces that have already arced
var acc := 0.0
var rng := RandomNumberGenerator.new()


func build(world: PieceWorld, c: Cables) -> void:
	pw = world
	cables = c
	rng.seed = 7
	parent.clear()
	fixtures.clear()
	windows.clear()
	arcs.clear()
	arced.clear()
	for l in lights:
		l.light.queue_free()
	lights.clear()
	# The circuits: a tree through each building from where its drop is tied.
	var fed := {}
	for cb in cables.cables:
		if cb.kind != "drop" or cb.building < 0 or fed.has(cb.building):
			continue
		fed[cb.building] = true
		_trace(cb.b.i, cb.building)
	# The fixtures, and which are switched on.
	for i in pw.pieces.size():
		var p: Structure.Piece = pw.pieces[i]
		if p.mat != "fixture":
			continue
		var mount := -1
		for j in p.neighbours:
			var q: Structure.Piece = pw.pieces[j]
			if q.mat != "fixture" and q.pos.y > p.pos.y:
				mount = j
		var k: int = pw.owner_of[i]
		var on := mount >= 0 and parent.has(mount) and fed.has(k) and ((p.id * 2654435761) & 0xFFFFFFFF) % 100 < ON_SHARE
		fixtures.append({"i": i, "mount": mount, "building": k, "on": on})
		pw.set_glow(i, 1.0 if on else 0.0)
	# The windows of the buildings with fixtures: lit by the lit fixtures near them, on their storey.
	var by_building := {}
	for f in fixtures:
		if not by_building.has(f.building):
			by_building[f.building] = []
		by_building[f.building].append(f)
	for k in by_building:
		var first: int = pw.ranges[k][0]
		for i in range(first, first + pw.ranges[k][1]):
			var p: Structure.Piece = pw.pieces[i]
			if p.mat != "glass":
				continue
			var feeds: Array = []
			var top := p.pos.y + p.size.y / 2
			for f in by_building[k]:
				if not f.on:
					continue
				var q: Structure.Piece = pw.pieces[f.i]
				# Above the middle of the pane and not far over its head: the lights of its own storey, whether
				# they hang under the slab or sit in a suspended ceiling below the window's head.
				if q.pos.y > p.pos.y and q.pos.y < top + 1.6 and Vector2(q.pos.x - p.pos.x, q.pos.z - p.pos.z).length() < WINDOW_REACH:
					feeds.append(f)
			var lit := not feeds.is_empty()
			windows.append({"i": i, "feeds": feeds, "lit": lit})
			pw.set_glow(i, 0.75 + (((p.id * 40503) & 0xFFFFFFFF) % 100) / 100.0 * 0.5 if lit else 0.0)
	_make_lights()


## Lays the circuits of building k out from the piece its drop is tied to: a breadth-first walk over the pieces that
## touch, so each piece's supply comes the shortest way.
func _trace(entry: int, k: int) -> void:
	parent[entry] = -1
	var queue := PackedInt32Array([entry])
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		for j in pw.pieces[i].neighbours:
			if parent.has(j) or pw.owner_of[j] != k:
				continue
			var q: Structure.Piece = pw.pieces[j]
			if q.mat == "glass" or q.mat == "fixture" or q.trim:
				continue
			parent[j] = i
			queue.append(j)


func _make_lights() -> void:
	var groups := {}
	for f in fixtures:
		if not f.on:
			continue
		var p: Structure.Piece = pw.pieces[f.i]
		var key := Vector4i(f.building, roundi(p.pos.y * 2.0), floori(p.pos.x / GROUP), floori(p.pos.z / GROUP))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(f)
	var keys := groups.keys()
	var every := maxf(1.0, keys.size() / float(MAX_LIGHTS))
	var n := 0.0
	while int(n) < keys.size() and lights.size() < MAX_LIGHTS:
		var feeds: Array = groups[keys[int(n)]]
		n += every
		var at := Vector3.ZERO
		for f in feeds:
			at += pw.pieces[f.i].pos
		at /= feeds.size()
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.85, 0.65)
		l.light_energy = LIGHT_ENERGY
		l.omni_range = LIGHT_RANGE
		l.omni_attenuation = 1.4
		l.shadow_enabled = false
		l.light_volumetric_fog_energy = 0.0
		l.distance_fade_enabled = true
		l.distance_fade_begin = 90.0
		l.distance_fade_length = 20.0
		l.position = at + Vector3(0, -0.5, 0)
		add_child(l)
		lights.append({"light": l, "feeds": feeds})


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_draw(dt)
	Perf.add("wiring.draw", Time.get_ticks_usec() - t0)


func _frame_draw(dt: float) -> void:
	if pw == null:
		return
	_step_arcs(dt)
	acc += dt
	if acc < STEP:
		return
	acc = 0.0
	var memo := {}
	var changed := false
	for f in fixtures:
		if not f.on:
			continue
		var live: bool = cables.live.has(f.building)
		var cut := -1
		if live:
			cut = f.i if not _standing(f.i) else _cut_on(f.mount, memo)
		if live and cut < 0:
			continue
		f.on = false
		changed = true
		pw.dim(f.i)
		if live and cut >= 0 and cut != f.i and not arced.has(cut):
			arced[cut] = true
			if arcs.size() < MAX_ARCS:
				arcs.append([cut, ARC_FOR, rng.randf_range(0.0, 0.4)])
	if not changed:
		return
	for w in windows:
		if w.lit and not w.feeds.any(func(f): return f.on):
			w.lit = false
			pw.dim(w.i, 1.2)
	for l in lights:
		if l.light.visible and not l.feeds.any(func(f): return f.on):
			l.light.visible = false


## A piece still where it was built: not blown away, not moving, not fallen and come to rest elsewhere.
func _standing(i: int) -> bool:
	return pw.alive[i] and not pw.moving[i] and not pw.hardened[i] and pw.cluster_of[i] < 0


## The first piece on the way from piece i back to its supply that no longer stands (i itself included), or -1 when
## the whole way stands. memo keeps what is known this check: a piece -> its answer.
func _cut_on(i: int, memo: Dictionary) -> int:
	if i < 0 or not parent.has(i):
		return i
	var path := PackedInt32Array()
	var at := i
	var answer := -1
	while at >= 0:
		if memo.has(at):
			answer = memo[at]
			break
		if not _standing(at):
			answer = at
			break
		path.append(at)
		at = parent[at]
	for j in path:
		memo[j] = answer
	return answer


## Cut wiring in a building that still has power: blue-white arcs where it was cut, now and then, for a while.
func _step_arcs(dt: float) -> void:
	if arcs.is_empty():
		return
	for a in arcs.duplicate():
		var i: int = a[0]
		var k: int = pw.owner_of[i]
		a[1] -= dt
		a[2] -= dt
		if a[1] <= 0.0 or not cables.live.has(k):
			arcs.erase(a)
			continue
		if a[2] <= 0.0:
			a[2] = rng.randf_range(0.6, 2.6)
			cables.arc(pw.transform_of(i).origin, rng.randi_range(14, 30))
