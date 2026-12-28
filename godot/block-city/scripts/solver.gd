class_name StructureSolver
extends RefCounted
## The structural check: works out which still pieces are no longer held up. It only reads the pieces and a copy of
## which of them still stand, so it can run on a worker thread while the game goes on.
##
## Weight flows down from every still piece to the ground: straight down through what it stands on, or sideways
## through what it is joined to, the way a real building carries its loads (slabs on columns, walls on slabs, bricks
## over a window on a steel lintel). A piece falls when there is no way down to the ground without reaching out
## sideways further than its material spans, or when the weight on it crushes it or bends a sideways joint past what
## that material holds. Failures are taken out and the check runs again, so a collapse spreads the way it would.

## How much of a material's span (Structure.MATERIALS) a piece may reach out from what holds it up before it falls.
const SPAN_K := 1.0
## How much of a support's reach a piece standing squarely on it takes back (metres).
const STACK_RELIEF := 0.8

## Every piece, copied into flat arrays when the block is built: reading objects from a worker thread is slow in
## GDScript, plain arrays are not.
const MAT_NAMES := ["concrete", "steel", "wood", "brick", "stone", "glass", "fixture", "brick_buff", "brick_dark", "sandstone", "granite", "precast", "aluminium", "plaster", "ceiling_tile", "fabric"]
const GLASS := 5
var n := 0
var pos := PackedVector3Array()
var size := PackedVector3Array()
var mass := PackedFloat64Array()
var mat := PackedInt32Array()
var bearing := PackedByteArray()
var holds := PackedByteArray()       ## 0 for glass and trim: held up by what they touch, holding nothing up
var grounded := PackedByteArray()
var hangs := PackedByteArray()       ## 1 for what is fixed under the piece above it (a light and its rod)
## 1 for the insides (partitions, ceilings, furniture, lights: PieceWorld.is_interior). They are held up like
## anything else, but they hold up nothing of the structure, only other insides, and their weight goes straight to
## the structural piece they stand on (host) instead of being worked through the load pass one by one.
var inner := PackedByteArray()
var host := PackedInt32Array()
var nb_start := PackedInt32Array()
var nb := PackedInt32Array()
var span_of := PackedFloat64Array()
var bend_of := PackedFloat64Array()
var crush_of := PackedFloat64Array()
var ranges: Array
var debug_support := false
var dbg_parent := PackedInt32Array()
var dbg_best := PackedFloat64Array()
var last_ms := 0.0
var result := PackedInt32Array()
## How hard each piece is working, from the last run: the larger of the weight on it against its crushing strength and
## the bending at its worst sideways joint against what that joint holds. 0 idle, 1 at its limit. Floors draw their
## sag from it, and overloaded pieces wait a moment before they give.
var util := PackedFloat32Array()
## Overloaded pieces from the last run (piece -> how far over, util), kept standing for now: they give after a delay.
var over := {}
## With delays on, overloaded pieces are reported in `over` instead of failing at once; only pieces with no way left
## to the ground fail straight away (and whatever then loses its way down with them).
var delayed := false

## How strong each material is, in game units tuned so the buildings stand with room to spare and fail the way real
## ones do. crush: tonnes per square metre of cross-section a piece carries straight down. bend: how hard a sideways
## joint resists bending, per unit of its section (width times depth squared over six, as for a real beam), so a deep
## joint holds far more than a thin one. Concrete's reinforcing bars make it many times brick or stone.
const STRENGTH := {
	"concrete": {"crush": 1800.0, "bend": 1500.0},
	"steel": {"crush": 6000.0, "bend": 90000.0},
	"wood": {"crush": 450.0, "bend": 3200.0},
	"brick": {"crush": 950.0, "bend": 160.0},
	"stone": {"crush": 750.0, "bend": 320.0},
	"glass": {"crush": 60.0, "bend": 5.0},
	"fixture": {"crush": 40.0, "bend": 4.0},
	"brick_buff": {"crush": 800.0, "bend": 140.0},
	"brick_dark": {"crush": 1500.0, "bend": 220.0},
	"sandstone": {"crush": 600.0, "bend": 260.0},
	"granite": {"crush": 1600.0, "bend": 480.0},
	"precast": {"crush": 2100.0, "bend": 1800.0},
	"aluminium": {"crush": 2500.0, "bend": 30000.0},
	# Partitions carry nothing but themselves and the wall over a door, so they need little strength, and they have
	# little.
	"plaster": {"crush": 120.0, "bend": 60.0},
	"ceiling_tile": {"crush": 8.0, "bend": 1.5},
	"fabric": {"crush": 30.0, "bend": 3.0},
}


## inside: which pieces are the insides (PieceWorld.interior); left out, they are told by PieceWorld.is_interior.
func _init(p: Array[Structure.Piece], r: Array, inside := PackedByteArray()) -> void:
	ranges = r
	n = p.size()
	pos.resize(n); size.resize(n); mass.resize(n); mat.resize(n); bearing.resize(n); grounded.resize(n); holds.resize(n); hangs.resize(n); inner.resize(n)
	nb_start.resize(n + 1)
	for i in n:
		var q := p[i]
		pos[i] = q.pos
		size[i] = q.size
		mass[i] = q.mass
		mat[i] = MAT_NAMES.find(q.mat)
		bearing[i] = 1 if q.bearing else 0
		holds[i] = 0 if (q.trim or q.mat == "glass") else 1
		grounded[i] = 1 if (q.anchored or q.bolted) else 0
		hangs[i] = 1 if q.hangs else 0
		inner[i] = inside[i] if inside.size() == n else (1 if PieceWorld.is_interior(q) else 0)
		nb_start[i] = nb.size()
		nb.append_array(q.neighbours)
	nb_start[n] = nb.size()
	util.resize(n)
	_find_hosts()
	for m in MAT_NAMES:
		span_of.append(Structure.MATERIALS[m].span * SPAN_K)
		bend_of.append(STRENGTH[m].bend)
		crush_of.append(STRENGTH[m].crush)


## Damage per piece (0 to 1) for the next run: a damaged piece keeps only part of its strength.
var damage := PackedFloat32Array()
const DAMAGE_WEAKENS := 0.7

## For a worker thread: runs the check and keeps the answer in result.
## Extra weight (tonnes) landing on pieces right now: a falling floor hitting the one below loads it far more than
## its weight at rest would.
var impact := {}

## Joints torn apart (key: smaller piece index * 1000003 + larger): they carry nothing any more, though both pieces
## may still stand.
var torn := {}

func run(which: Array, mask: PackedByteArray, dmg := PackedFloat32Array(), hits := {}, tears := {}) -> void:
	damage = dmg
	impact = hits
	torn = tears
	result = failures(which, mask)


func _strength(i: int) -> float:
	if damage.size() <= i:
		return 1.0
	return 1.0 - DAMAGE_WEAKENS * damage[i]


## Runs the check over the given buildings until nothing more fails (a collapse spreading), on a copy of which
## pieces are still standing. Safe to run on a worker thread: it only reads its own arrays.
func failures(which: Array, mask: PackedByteArray) -> PackedInt32Array:
	var t0 := Time.get_ticks_usec()
	var all := PackedInt32Array()
	over.clear()
	for k in which:
		for i in range(ranges[k][0], ranges[k][0] + ranges[k][1]):
			util[i] = 0.0
	for pass_n in 6:
		var failed := PackedInt32Array()
		_over_now.clear()
		for k in which:
			failed.append_array(_support_pass(ranges[k][0], ranges[k][1], mask))
		for i in _over_now:
			over[i] = maxf(over.get(i, 0.0), _over_now[i])
		if failed.is_empty():
			break
		for i in failed:
			if mask[i]:
				mask[i] = 0
				all.append(i)
	last_ms = (Time.get_ticks_usec() - t0) / 1000.0
	return all


var _over_now := {}

## Records how hard piece i works; past 1 it is overloaded: failed now, or (with delays) noted in _over_now.
func _strain(i: int, ratio: float, failed: PackedInt32Array) -> void:
	util[i] = maxf(util[i], ratio)
	if ratio <= 1.0:
		return
	if delayed:
		_over_now[i] = maxf(_over_now.get(i, 0.0), ratio)
	elif not failed.has(i):
		failed.append(i)


func _support_pass(first: int, count: int, mask: PackedByteArray) -> PackedInt32Array:
	var last := first + count
	# 1. Can each piece reach the ground? A search outwards from the pieces on the ground. Standing on something
	#    (its centre over what is under it) takes back part of the reach; hanging off a neighbour adds the distance
	#    between them, limited by the hanging piece's material span.
	var best := PackedFloat64Array()
	best.resize(n)
	best.fill(INF)
	var done := PackedByteArray()
	done.resize(n)
	var order := PackedInt32Array()
	var parent := PackedInt32Array()
	if debug_support:
		parent.resize(n)
		parent.fill(-1)
	hc.clear()
	hi.clear()
	for i in range(first, last):
		if mask[i] and grounded[i]:
			best[i] = 0.0
			_push(0.0, i)
	while not hi.is_empty():
		var cost := hc[0]
		var i := hi[0]
		_pop()
		if done[i]:
			continue
		done[i] = 1
		order.append(i)
		# Glass is held by its frame and holds nothing up itself; nor does trim on a face.
		if not holds[i]:
			continue
		var ap := pos[i]
		var asz := size[i]
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if done[j] or not mask[j]:
				continue
			if not torn.is_empty() and torn.has(mini(i, j) * 1000003 + maxi(i, j)):
				continue
			var bp := pos[j]
			var bsz := size[j]
			# A light fixed under a ceiling hangs from it, straight down: it reaches no further than the ceiling does.
			# What hangs is worked through at once, with whatever hangs under it, rather than put on the heap: it
			# holds nothing else up, and that way the number of lamps, rods and ceilings in a building can't change
			# the order in which pieces of equal cost come off the heap (standing on something takes reach back, so
			# that order matters at the margin: a window sill elsewhere in the building could lose its support).
			if hangs[j] and absf(bp.y + bsz.y / 2 - (ap.y - asz.y / 2)) < 0.04:
				_hang_down(j, i, cost, best, done, order, parent, mask)
				continue
			# The insides hold up only other insides (a lamp on a desk, a panel beside the next): never the structure.
			if inner[i] and not inner[j]:
				continue
			# What hangs holds up only what hangs under it: a ceiling's rod can't prop up the floor it hangs from, and a
			# rod standing on its ceiling panel must not carry a way down from one slab, through the ceiling, to another.
			if hangs[i]:
				continue
			# Nothing is held up by what rests on top of it: a floor can't hang from the wall standing on it.
			if bp.y + bsz.y / 2 <= ap.y - asz.y / 2 + 0.03:
				continue
			# Standing on something takes back only part of how far the support has reached out: a wall on a
			# well-held floor is fine, but weight can't zig-zag sideways for free, wall to lintel to wall to lintel.
			var top_of := _on_top(i, j)
			var c2 := maxf(cost - STACK_RELIEF, 0.0) if top_of else cost + Vector2(ap.x - bp.x, ap.z - bp.z).length()
			if not top_of:
				var sp := span_of[mat[j]]
				if bearing[j]:
					sp = maxf(sp, 1.0)
				if c2 > sp + 0.01:
					continue
			if c2 < best[j] - 1e-6:
				best[j] = c2
				if debug_support:
					parent[j] = i
				_push(c2, j)
	if debug_support:
		dbg_parent = parent
		dbg_best = best
	var failed := PackedInt32Array()
	for i in range(first, last):
		if mask[i] and not done[i]:
			failed.append(i)
	# 2. Weight. Each piece passes its own weight and everything resting on it down to what holds it: shared among
	#    everything it stands squarely on (a slab on three columns puts a third on each), or, if it stands squarely
	#    on nothing, among what it rests on off-centre and the neighbours it hangs off, nearer a support than itself.
	#    The pieces are taken from the top down (and at one height furthest from a support first), so every piece
	#    has all its load before it passes it on.
	var load := PackedFloat64Array()
	load.resize(n)
	var carried := PackedFloat64Array()   # weight arriving from above, for crushing
	carried.resize(n)
	# The insides put their weight straight onto the structural piece they stand on, while both still stand.
	var seq: Array = []
	for i in order:
		if not inner[i]:
			seq.append(i)
			continue
		var h := host[i]
		if h >= 0 and done[h]:
			load[h] += mass[i]
			carried[h] += mass[i]
	seq.sort_custom(func(x, y):
		var hx := pos[x].y - size[x].y / 2
		var hy := pos[y].y - size[y].y / 2
		if absf(hx - hy) > 0.01:
			return hx > hy
		return best[x] > best[y])
	var at := PackedInt32Array()
	at.resize(n)
	at.fill(-1)
	for k in seq.size():
		at[seq[k]] = k
	for k in seq.size():
		var i: int = seq[k]
		load[i] += mass[i]
		if impact.has(i):
			load[i] += impact[i]
			carried[i] += impact[i]
		if grounded[i] or hangs[i]:
			continue   # standing on the ground: the ground takes it (a hanging light's few kilos go uncounted)
		var bp := pos[i]
		var bsz := size[i]
		var holders: Array = []   # [index, weight, kind: 0 squarely under, 1 off-centre under, 2 side]
		var total := 0.0
		var square_total := 0.0
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if at[j] <= k or not holds[j] or hangs[j]:
				continue   # a hanging light holds up only the lamp on it, which weighs next to nothing
			if not torn.is_empty() and torn.has(mini(i, j) * 1000003 + maxi(i, j)):
				continue
			var ap := pos[j]
			var asz := size[j]
			var resting := bp.y > ap.y and absf(absf(ap.y - bp.y) - (asz.y + bsz.y) / 2) < 0.04
			var f := _face_area(j, i)
			var w := 0.0
			var kind := 0
			if resting and _on_top(j, i):
				w = f
			elif resting:
				w = f * 0.5; kind = 1
			elif ap.y - asz.y / 2 < bp.y + bsz.y / 2 - 0.02:
				w = f * 0.3; kind = 2
			else:
				continue
			if kind > 0 and best[j] >= best[i] - 1e-6:
				continue
			holders.append([j, w, kind])
			total += w
			if kind == 0:
				square_total += w
		if holders.is_empty():
			continue
		# Something standing squarely on supports gives them all its weight (a brick on the course below doesn't
		# hang off the bricks beside it); only what has nothing squarely under it leans on the rest.
		var only_square := square_total > 0.0
		if only_square:
			total = square_total
		var worst := 0.0
		for u in holders:
			if only_square and u[2] != 0:
				continue
			var j: int = u[0]
			var part: float = load[i] * u[1] / total
			load[j] += part
			if u[2] < 2:
				carried[j] += part
			if u[2] == 0 or mat[i] == GLASS:
				continue
			var ap := pos[j]
			var asz := size[j]
			var lever := 0.0
			var hold := 0.0
			if u[2] == 1:
				# Off-centre: how far its centre sits beyond the edge of what it rests on, bending its own section.
				lever = Vector2(maxf(absf(bp.x - ap.x) - asz.x / 2, 0.0), maxf(absf(bp.z - ap.z) - asz.z / 2, 0.0)).length() * 2.0
				hold = bend_of[mat[i]] * minf(bsz.x, bsz.z) * bsz.y * bsz.y / 6.0 * 3.0 * _strength(i)
			else:
				lever = Vector2(ap.x - bp.x, ap.z - bp.z).length()
				hold = bend_of[mat[i]] * _section(j, i) * _strength(i)
			var ratio := part * lever * 0.5 / maxf(hold, 1e-6)
			if ratio > worst:
				worst = ratio
			if ratio > 1.0 and debug_support:
				print("bend ", MAT_NAMES[mat[j]], "-", MAT_NAMES[mat[i]], " kind ", u[2], " part ", part, " lever ", lever, " hold ", hold, " at ", bp)
		_strain(i, worst, failed)
	# 3. Crushing: everything standing on a piece against its own cross-section.
	for i in order:
		if mat[i] == GLASS or inner[i] or carried[i] <= 0.0:
			continue
		var crush := crush_of[mat[i]] * size[i].x * size[i].z * _strength(i)
		_strain(i, carried[i] / crush, failed)
		if carried[i] > crush and debug_support: print("crush ", MAT_NAMES[mat[i]], " load ", carried[i], " cap ", crush, " at ", pos[i])
	return failed


## For each interior piece, the structural piece its weight ends up on: the one it stands on, or failing that the host
## of the interior piece it stands on (a lamp on a desk on a floor) or, for a panel held only at its sides, of the
## one beside it. What hangs, and whatever finds no host, adds no weight (a light's few kilos go uncounted, as before).
func _find_hosts() -> void:
	host.resize(n)
	host.fill(-1)
	for i in n:
		if not inner[i] or hangs[i]:
			continue
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if not inner[j] and _rests_on(i, j):
				host[i] = j
				break
	for pass_n in 8:
		var changed := false
		for i in n:
			if not inner[i] or hangs[i] or host[i] >= 0:
				continue
			var side := -1
			for e in range(nb_start[i], nb_start[i + 1]):
				var j := nb[e]
				if not inner[j] or host[j] < 0:
					continue
				if _rests_on(i, j):
					side = host[j]
					break
				if side < 0:
					side = host[j]
			if side >= 0:
				host[i] = side
				changed = true
		if not changed:
			break


## Whether piece b rests on top of piece a's upper face.
func _rests_on(b: int, a: int) -> bool:
	return pos[b].y > pos[a].y and absf(absf(pos[a].y - pos[b].y) - (size[a].y + size[b].y) / 2) < 0.04


## Marks piece j, hanging from `from` at `cost`, as held, and with it everything that hangs under it in turn (a rod,
## the ceiling panel on it, the lights under that).
func _hang_down(j: int, from: int, cost: float, best: PackedFloat64Array, done: PackedByteArray, order: PackedInt32Array, parent: PackedInt32Array, mask: PackedByteArray) -> void:
	var stack := PackedInt32Array([j])
	var up := PackedInt32Array([from])
	while not stack.is_empty():
		var x := stack[-1]
		var u := up[-1]
		stack.resize(stack.size() - 1)
		up.resize(up.size() - 1)
		if done[x] or cost >= best[x] - 1e-6:
			continue
		best[x] = cost
		done[x] = 1
		order.append(x)
		if debug_support:
			parent[x] = u
		if not holds[x]:
			continue
		var low := pos[x].y - size[x].y / 2
		for e in range(nb_start[x], nb_start[x + 1]):
			var y := nb[e]
			if done[y] or not mask[y] or not hangs[y]:
				continue
			if not torn.is_empty() and torn.has(mini(x, y) * 1000003 + maxi(x, y)):
				continue
			if absf(pos[y].y + size[y].y / 2 - low) < 0.04:
				stack.append(y)
				up.append(x)


## Whether piece b stands on piece a: resting on its top face, with b's centre over it (give or take 25 cm).
func _on_top(a: int, b: int) -> bool:
	var ap := pos[a]
	var bp := pos[b]
	var asz := size[a]
	if bp.y <= ap.y or absf(absf(ap.y - bp.y) - (asz.y + size[b].y) / 2) > 0.04:
		return false
	return absf(bp.x - ap.x) <= asz.x / 2 + 0.25 and absf(bp.z - ap.z) <= asz.z / 2 + 0.25


func _overlap(a: int, b: int) -> Vector3:
	var lo := (pos[a] - size[a] / 2).max(pos[b] - size[b] / 2)
	var hi := (pos[a] + size[a] / 2).min(pos[b] + size[b] / 2)
	return (hi - lo).abs()


## The area where two pieces touch: the two largest extents of their overlap (the third is about zero).
func _face_area(a: int, b: int) -> float:
	var e := _overlap(a, b)
	var lo := minf(e.x, minf(e.y, e.z))
	return maxf(_two_largest(e), 0.01)


func _two_largest(e: Vector3) -> float:
	var v := [e.x, e.y, e.z]
	v.sort()
	return v[1] * v[2]


## The bending section of the joint between two pieces: width times depth squared over six. Depth is the joint's
## height (a slab bends over its thickness), width the other way along the face.
func _section(a: int, b: int) -> float:
	var e := _overlap(a, b)
	return maxf(maxf(e.x, e.z) * e.y * e.y / 6.0, 0.0005)


## A binary heap of (cost, piece) in two flat arrays, cheapest on top. Equal costs come off lowest piece first, so
## the order the search takes (which, with standing on something taking back part of the reach, can decide where a
## marginal piece is held from) depends only on the pieces and costs themselves, never on what else happens to be in
## the heap: furnishing a building's insides, whose pieces lead to nothing of the structure, can't change whether
## its sills and lintels stand.
var hc := PackedFloat64Array()
var hi := PackedInt32Array()

func _before(a: int, b: int) -> bool:
	return hc[a] < hc[b] or (hc[a] == hc[b] and hi[a] < hi[b])


func _push(c: float, i: int) -> void:
	hc.append(c)
	hi.append(i)
	var k := hc.size() - 1
	while k > 0:
		var p := (k - 1) >> 1
		if not _before(k, p):
			break
		var tc := hc[p]; hc[p] = hc[k]; hc[k] = tc
		var ti := hi[p]; hi[p] = hi[k]; hi[k] = ti
		k = p


func _pop() -> void:
	var last := hc.size() - 1
	hc[0] = hc[last]
	hi[0] = hi[last]
	hc.resize(last)
	hi.resize(last)
	var k := 0
	var sz := last
	while true:
		var l := 2 * k + 1
		var r := l + 1
		var m := k
		if l < sz and _before(l, m): m = l
		if r < sz and _before(r, m): m = r
		if m == k: break
		var tc := hc[m]; hc[m] = hc[k]; hc[k] = tc
		var ti := hi[m]; hi[m] = hi[k]; hi[k] = ti
		k = m
