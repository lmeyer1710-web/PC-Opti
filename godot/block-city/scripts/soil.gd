class_name Soil
extends Node3D
## The ground under the buildings as it carries them (Ground for the site's layers and figures, Foundations for how
## the foundations were built). Three things, all worked from the structural check's loads (PieceWorld.solver.load_of):
##
## - Piles under a basement raft (real pieces): each carries what the check brings down into it, less the water's lift
##   on the raft where the raft is below the water table. Pushed past what the ground round it takes (shaft friction
##   and end bearing) it settles, then plunges; pulled past what its shaft holds (the water lifting a raft whose
##   building has gone) it pulls out. Either way it gives way where it is (PieceWorld.sink) and the raft over it finds
##   its neighbours or sinks with it. A pile the check crushes gives way the same way.
## - Pile groups under a street-level building's pile caps (drawn here, not pieces): the column load on each cap is
##   shared among its piles as a rigid cap shares it, by their positions about the load's centre, so a load off-centre
##   (a neighbouring column lost, the building leaning) pushes the piles on one side down and pulls those on the other
##   up. A pile pushed or pulled past what it holds gives way; the cap shares the load among the rest, tilting; once
##   the rest can't hold it, or the load's centre falls outside them, the cap goes and its columns lose their seat.
##   The groups are designed when the block is built, from the load the check finds on each cap then: enough piles of
##   the site's length for a factor of safety of 2.5 on the ground, as an engineer sizes them.
## - Basement walls holding the earth back: the earth's and the water's push on each, against the bending a reinforced
##   concrete wall takes, spanning between the floors that prop it (or standing up from the floor below when the one
##   above has gone). A wall worked past 60% cracks; past what it takes it caves in, into the pit.
##
## The footings under street-level buildings settle and punch in under OuterLoads (loads.gd), with the bearing
## capacity of this site's ground (capacity_for, which main.gd hands to OuterLoads.capacity_from).

signal gave(at: Vector3, what: String)

var pw: PieceWorld
var fx: Fx
var site := Ground.CLASSIC
var stats := {"piles_gave": 0, "piles_pulled": 0, "caps_gave": 0, "group_piles_gave": 0, "walls_cracked": 0, "walls_caved": 0,
	"ms": 0.0, "ms_peak": 0.0}

## How often (s) the ground is looked at.
const EVERY := 0.2
## A pile or a pile cap's pile starts to settle past this share of what it holds, faster as the share grows, and has
## plunged in at the full share (after OVER_TIME of it) or once it has settled PLUNGE_AT.
const YIELD := 0.6
const SINK_RATE := 0.05      # m/s at the full share
const PLUNGE_AT := 0.1
const OVER_TIME := 0.3
## Factor of safety the street-level pile groups are designed to (on the ground's capacity).
const DESIGN_FS := 2.5
## A basement wall cracks past this share of its bending strength, and caves in at the full share held OVER_TIME.
const WALL_CRACK := 0.6
## Reinforcing steel's design strength (kPa) and a basement wall's bar (share of its section) where none was set.
const STEEL_FY := 500000.0
const WALL_REBAR := 0.007

## Real piles: {piece, ult, tension (t), lift (t of the water's push on the raft shared to this pile), settle, over,
## raft: the pile cap (or raft cells) over it}.
var piles: Array = []
## Street-level pile caps: {piece, on (the columns on it), kind, d, at (pile offsets, Vector2), top and toe (depths, m),
## ult, tension (t per pile), settle, lost, over (one entry per pile), gone, n0 (piles as designed; 0 until then)}.
var caps: Array = []
## Basement walls: {piece, stack (key), in (unit vector into the pit), top, bottom (depth m below the street), t
## (thickness), cracked, over, share}.
var walls: Array = []
var _stacks := {}         # stack key -> wall entries, lowest first
var _clock := 0.0
var _acc := 0.0
var _designed := false
var _pushed := {}         # structure -> the clock when its drawn settlement was last pushed to PieceWorld
var _drawn := {}          # piece -> settlement pushed last
var cutaway := false
var _pile_mm: MultiMeshInstance3D
var _strata: Node3D


# --- Building the picture of the ground -------------------------------------------------------------------------------

## The block was (re)built on this site.
func set_world(world: PieceWorld, ground_name: String) -> void:
	pw = world
	site = ground_name if Ground.SITES.has(ground_name) else Ground.CLASSIC
	piles.clear()
	caps.clear()
	walls.clear()
	_stacks.clear()
	_pushed.clear()
	_drawn.clear()
	_clock = 0.0
	_acc = 0.0
	_designed = false
	for k in stats:
		stats[k] = 0
	_find()
	pw.piece_sunk.connect(_on_sunk)
	_draw_piles()
	if _strata != null:
		_strata.queue_free()
		_strata = null
	if cutaway:
		_make_strata()


func _find() -> void:
	var raft_area := {}       # structure -> plan area of its raft (m2)
	var raft_under := {}      # structure -> depth of the raft's underside
	var pile_count := {}      # structure -> piles under its raft
	for i in pw.pieces.size():
		var p := pw.pieces[i]
		if not p.bolted:
			continue
		var k: int = pw.owner_of[i]
		match p.role:
			"raft":
				raft_area[k] = float(raft_area.get(k, 0.0)) + p.size.x * p.size.z
				raft_under[k] = -(p.pos.y - p.size.y / 2)
			"pile":
				pile_count[k] = int(pile_count.get(k, 0)) + 1
	for i in pw.pieces.size():
		var p := pw.pieces[i]
		if not p.bolted:
			continue
		var k: int = pw.owner_of[i]
		var top := -(p.pos.y + p.size.y / 2)
		var bottom := -(p.pos.y - p.size.y / 2)
		match p.role:
			"pile":
				var cap := Ground.pile_t(site, minf(p.size.x, p.size.z), top, bottom, false)
				# The water under a raft below the water table pushes it up: that lift is shared by its piles.
				var lift := 0.0
				var hw := float(raft_under.get(k, 0.0)) - float(Ground.site(site).water)
				if hw > 0.0 and pile_count.get(k, 0) > 0:
					lift = Ground.WATER * hw * float(raft_area.get(k, 0.0)) / Ground.G / float(pile_count[k])
				var rafts := PackedInt32Array()
				for j in p.neighbours:
					if pw.pieces[j].role == "raft" or pw.pieces[j].role == "pile_cap":
						rafts.append(j)
				piles.append({"piece": i, "ult": cap.ult, "tension": cap.tension, "lift": lift, "settle": 0.0, "over": 0.0,
					"raft": rafts, "top": top, "toe": bottom})
			"pile_cap":
				if p.pos.y + p.size.y / 2 < -0.3:
					continue
				var on := PackedInt32Array()
				var cap_top := p.pos.y + p.size.y / 2
				for j in p.neighbours:
					var q := pw.pieces[j]
					if not q.bolted and absf(q.pos.y - q.size.y / 2 - cap_top) < 0.05 and pw.solver.holds[j]:
						on.append(j)
				if on.is_empty():
					continue
				var s: Structure = pw.structures[k]
				var kind := "caissons" if s.foundation == "caissons" else "piles"
				var high := 0.0
				for j in range(pw.ranges[k][0], pw.ranges[k][0] + pw.ranges[k][1]):
					high = maxf(high, pw.pieces[j].pos.y + pw.pieces[j].size.y / 2)
				var toe := Ground.pile_toe(site, kind == "caissons" or high > 40.0)
				caps.append({"piece": i, "on": on, "kind": kind, "toe": maxf(toe, bottom + 3.0), "top": bottom,
					"d": Ground.PILE_D, "at": [], "ult": 0.0, "tension": 0.0, "settle": [], "lost": [], "over": [],
					"gone": false, "n0": 0})
			"retaining_wall":
				var s: Structure = pw.structures[k]
				var c := Vector3(s.origin.x, p.pos.y, s.origin.z)
				var thin := 0 if p.size.x < p.size.z else 2
				var inward := Vector3.ZERO
				inward[thin] = signf(c[thin] - p.pos[thin])
				var key := "%d:%.2f:%.2f" % [k, p.pos.x, p.pos.z]
				var w := {"piece": i, "stack": key, "inward": inward, "top": top, "bottom": bottom, "t": p.size[thin],
					"cracked": false, "over": 0.0, "share": 0.0}
				walls.append(w)
				if not _stacks.has(key):
					_stacks[key] = []
				_stacks[key].append(w)
	for key in _stacks:
		_stacks[key].sort_custom(func(a, b): return a.bottom > b.bottom)


## The street-level pile groups, designed from the load the check found on each cap as built: enough piles of the
## site's length for DESIGN_FS on the ground (more of them closer together where they fit, then down to rock).
func _design() -> void:
	if pw.solver.load_of.is_empty():
		return
	_designed = true
	for c in caps:
		var p := pw.pieces[c.piece]
		var built := _cap_load(c).x
		var one := Ground.pile_t(site, Ground.PILE_D, c.top, c.toe)
		var need := ceili(built * DESIGN_FS / maxf(one.ult, 1.0))
		var lay := Foundations.layout(p.size.x, p.size.z, c.kind, need)
		var n: int = lay.at.size()
		var d: float = lay.d
		var per := Ground.pile_t(site, d, c.top, c.toe)
		# A cap too small for a group stands on one large bored pile, as wide as it needs to be (up to what the cap
		# takes) to carry its column.
		if n == 1 and c.kind != "caissons":
			var widest := clampf(minf(p.size.x, p.size.z) - 0.3, Ground.PILE_D, 1.2)
			while per.ult < built * DESIGN_FS and d < widest - 0.01:
				d = minf(d + 0.15, widest)
				per = Ground.pile_t(site, d, c.top, c.toe)
		if per.ult * n < built * DESIGN_FS:
			# Too few fit: down to rock, where the site has it in reach.
			var rock := Ground.rock_depth(site)
			if rock < 40.0:
				c.toe = maxf(c.toe, rock + 2.0)
				per = Ground.pile_t(site, d, c.top, c.toe)
		c.d = d
		c.at = lay.at
		c.n0 = n
		# Never less than the designer's floor: a group carries its column with at least a factor of two however it fits.
		c.ult = maxf(per.ult, built * 2.0 / n)
		c.tension = maxf(per.tension, built * 0.5 / n)
		c.settle = _zeros(n, 0.0)
		c.lost = _zeros(n, 0)
		c.over = _zeros(n, 0.0)
	_draw_piles()


static func _zeros(n: int, v: Variant) -> Array:
	var a := []
	a.resize(n)
	a.fill(v)
	return a


## What OuterLoads asks of a street-level footing (its entry and the pressure under it as built, t/m2): the ultimate
## bearing capacity of this site's ground under it (t/m2), never less than three times what it carried as built (the
## footing was sized for its ground with the usual factor of safety of three on bearing). So on rock a footing all but
## never punches in, while on weaker ground it has only that design margin to take the load a lost column moves onto
## it. A pile cap is this file's own (its piles give, not the soil under it): it never punches there.
func capacity_for(f: Dictionary, built: float) -> float:
	var p := pw.pieces[f.piece]
	if p.role == "pile_cap":
		return 1.0e9
	var base := -(p.pos.y - p.size.y / 2)
	return maxf(Ground.bearing_t(site, base, p.size.x, p.size.z), maxf(built * OuterLoads.SOIL_FS, OuterLoads.SOIL_MIN))


# --- Each step ----------------------------------------------------------------------------------------------------------

func _physics_process(dt: float) -> void:
	if pw == null or not is_instance_valid(pw):
		return
	_clock += dt
	_acc += dt
	if _acc < EVERY:
		return
	var elapsed := _acc
	_acc = 0.0
	var t0 := Time.get_ticks_usec()
	if not _designed:
		_design()
	else:
		step(elapsed)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	stats.ms += ms
	stats.ms_peak = maxf(stats.ms_peak, ms)


## One look at the ground, `step` seconds after the last.
func step(dt: float) -> void:
	var lo: PackedFloat32Array = pw.solver.load_of
	if lo.is_empty():
		return
	for e in piles:
		_step_pile(e, lo, dt)
	for c in caps:
		if not c.gone and c.n0 > 0:
			_step_cap(c, dt)
	if not walls.is_empty():
		_step_walls(dt)
	_push_settlement()


func _step_pile(e: Dictionary, lo: PackedFloat32Array, dt: float) -> void:
	var i: int = e.piece
	if not pw._still(i) or i >= lo.size():
		return
	var net: float = lo[i] - e.lift
	var share: float = net / e.ult if net >= 0.0 else -net / e.tension
	if share >= 1.0:
		e.over += dt
		if e.over >= OVER_TIME:
			_give_pile(e, net < 0.0)
		return
	e.over = 0.0
	if share > YIELD and net > 0.0:
		var t: float = (share - YIELD) / (1.0 - YIELD)
		e.settle += SINK_RATE * t * t * dt
		if e.settle >= PLUNGE_AT:
			_give_pile(e, false)


func _give_pile(e: Dictionary, pulled: bool) -> void:
	var i: int = e.piece
	if pulled:
		stats.piles_pulled += 1
	else:
		stats.piles_gave += 1
	# A pile pulled out rises with the raft the water lifts; one that plunges goes down.
	pw.sink(i, -0.06 if pulled else 0.25)
	var head := pw.pieces[i].pos + Vector3(0, pw.pieces[i].size.y / 2, 0)
	if fx != null:
		fx.crack(head + Vector3(0, 0.7, 0), "concrete")
	gave.emit(head, "pile")


## The load on cap c (t) and where its centre is (x, z) as (load, x, z): the cap's own weight and what its columns
## bring down.
func _cap_load(c: Dictionary) -> Vector3:
	var p := pw.pieces[c.piece]
	var lo: PackedFloat32Array = pw.solver.load_of
	var total := p.mass
	var mx := p.mass * p.pos.x
	var mz := p.mass * p.pos.z
	for j in c.on:
		if pw._still(j) and j < lo.size():
			total += lo[j]
			mx += lo[j] * pw.pieces[j].pos.x
			mz += lo[j] * pw.pieces[j].pos.z
	return Vector3(total, mx / total, mz / total)


## The force (t, + pushing down, - pulling up) on each of cap c's piles still holding: a rigid cap on a pile group,
## each pile taking N/n plus the moment of the load's offset from the group's centre shared by its distance from it.
## Returns {force: PackedFloat32Array (0 for a lost pile), stable: false once the load's centre lies outside the
## piles still holding}.
func pile_forces(c: Dictionary, load: Vector3) -> Dictionary:
	var p := pw.pieces[c.piece]
	var n: int = c.at.size()
	var f := PackedFloat32Array()
	f.resize(n)
	var live: Array[Vector2] = []
	var gc := Vector2.ZERO
	for k in n:
		if not c.lost[k]:
			live.append(c.at[k])
			gc += c.at[k]
	if live.is_empty():
		return {"force": f, "stable": false}
	gc /= live.size()
	var e := Vector2(load.y - p.pos.x, load.z - p.pos.z) - gc
	var sxx := 0.0
	var szz := 0.0
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for q in live:
		sxx += (q.x - gc.x) * (q.x - gc.x)
		szz += (q.y - gc.y) * (q.y - gc.y)
		lo = lo.min(q)
		hi = hi.max(q)
	var nl := float(live.size())
	for k in n:
		if c.lost[k]:
			continue
		var q: Vector2 = c.at[k]
		var v := load.x / nl
		if sxx > 1e-4:
			v += load.x * e.x * (q.x - gc.x) / sxx
		if szz > 1e-4:
			v += load.x * e.y * (q.y - gc.y) / szz
		f[k] = v
	# A single pile, or a row, holds a load off its line only by bending, which a pile takes little of.
	var c2 := Vector2(load.y - p.pos.x, load.z - p.pos.z)
	var margin: float = c.d * 0.75
	var stable := c2.x > lo.x - margin and c2.x < hi.x + margin and c2.y > lo.y - margin and c2.y < hi.y + margin
	return {"force": f, "stable": stable}


func _step_cap(c: Dictionary, dt: float) -> void:
	var any_on := false
	for j in c.on:
		if pw._still(j):
			any_on = true
			break
	if not any_on:
		return
	var load := _cap_load(c)
	var r := pile_forces(c, load)
	if not r.stable:
		_give_cap(c)
		return
	var forces: PackedFloat32Array = r.force
	var lost_now := false
	for k in forces.size():
		if c.lost[k]:
			continue
		var v: float = forces[k]
		var share: float = v / c.ult if v >= 0.0 else -v / c.tension
		if share >= 1.0:
			c.over[k] += dt
			if c.over[k] >= OVER_TIME:
				_lose(c, k)
				lost_now = true
			continue
		c.over[k] = 0.0
		if share > YIELD and v > 0.0:
			var t: float = (share - YIELD) / (1.0 - YIELD)
			c.settle[k] += SINK_RATE * t * t * dt
			if c.settle[k] >= PLUNGE_AT:
				_lose(c, k)
				lost_now = true
	var left := 0
	for k in c.lost.size():
		if not c.lost[k]:
			left += 1
	if left == 0:
		_give_cap(c)
	elif lost_now:
		# The rest take its share at once: look again now rather than at the next step.
		var again := pile_forces(c, load)
		if not again.stable:
			_give_cap(c)


func _lose(c: Dictionary, k: int) -> void:
	c.lost[k] = 1
	c.settle[k] = 0.3
	stats.group_piles_gave += 1
	var p := pw.pieces[c.piece]
	var at := Vector3(p.pos.x + c.at[k].x, p.pos.y, p.pos.z + c.at[k].y)
	if fx != null:
		fx.crack(at + Vector3(0, 0.8, 0), "concrete")
	gave.emit(at, "pile")
	_draw_piles()


## Cap c can't stand on what is left of its piles: it goes down and over, and its columns lose their seat (they drop
## and are crushed at the foot, and the check finds what that brings down).
func _give_cap(c: Dictionary) -> void:
	c.gone = true
	stats.caps_gave += 1
	var p := pw.pieces[c.piece]
	for j in c.on:
		if pw._still(j):
			pw._hurt(j, 0.6)
			pw.free_piece(j, Vector3(0, -1.5, 0))
	pw.sink(c.piece, 0.35)
	if fx != null:
		fx.impact(p.pos + Vector3(0, p.size.y / 2 + 0.3, 0), "concrete", 4.0)
	gave.emit(p.pos, "cap")
	_draw_piles()


## The settlement (m) under a cap at a point (x, z offset from its centre): fitted to its piles' settlements.
func _cap_settle_at(c: Dictionary, q: Vector2) -> float:
	var n: int = c.settle.size()
	if n == 0:
		return 0.0
	var mean := 0.0
	for k in n:
		mean += float(c.settle[k])
	mean /= n
	if n < 2:
		return mean
	# A plane through the piles' settlements (least squares about their centre).
	var gc := Vector2.ZERO
	for k in n:
		gc += c.at[k]
	gc /= n
	var sxx := 0.0
	var szz := 0.0
	var sx := 0.0
	var sz := 0.0
	for k in n:
		var d: Vector2 = c.at[k] - gc
		sxx += d.x * d.x
		szz += d.y * d.y
		sx += d.x * (float(c.settle[k]) - mean)
		sz += d.y * (float(c.settle[k]) - mean)
	var gx := sx / sxx if sxx > 1e-4 else 0.0
	var gz := sz / szz if szz > 1e-4 else 0.0
	return maxf(mean + gx * (q.x - gc.x) + gz * (q.y - gc.y), 0.0)


# --- Basement walls ---------------------------------------------------------------------------------------------------

## The horizontal members a wall can be propped by: floors and the beams under them.
const PROPS := ["deck", "beam", "girder", "joist", "transfer", "raft", "slab"]

func _props(w: Dictionary) -> PackedFloat32Array:
	# The depths (m below the street) at which still floors and beams touch this wall.
	var out := PackedFloat32Array()
	var p := pw.pieces[w.piece]
	for j in p.neighbours:
		var q := pw.pieces[j]
		if q.role == "retaining_wall" or not pw._still(j):
			continue
		if not (q.role in PROPS or q.kind == "board" or q.kind == "beam"):
			continue
		if q.size.y > minf(q.size.x, q.size.z):
			continue      # standing, not lying: not a prop
		out.append(clampf(-q.pos.y, w.top, w.bottom))
	return out


func _step_walls(dt: float) -> void:
	for key in _stacks:
		var stack: Array = _stacks[key]
		# The props along the stack, from the floors and beams touching any of its walls still standing; the lowest
		# wall stands on the raft (a fixed foot).
		var props := PackedFloat32Array()
		var top := INF
		var foot := -INF
		var standing := 0
		for w in stack:
			if not pw._still(w.piece):
				continue
			standing += 1
			top = minf(top, w.top)
			foot = maxf(foot, w.bottom)
			props.append_array(_props(w))
		if standing == 0:
			continue
		props.append(foot)
		props.sort()
		for w in stack:
			if not pw._still(w.piece):
				continue
			var mid: float = (w.top + w.bottom) / 2.0
			var above := -INF
			var below := INF
			for z in props:
				if z <= mid + 0.05 and z > above:
					above = z
				if z >= mid - 0.05 and z < below:
					below = z
			var m := 0.0
			if above > -INF and below < INF and below - above > 0.3:
				m = _span_moment(above, below)
			elif below < INF:
				m = _cantilever_moment(top, below)
			var share := m / _wall_strength(w)
			w.share = share
			if share > WALL_CRACK and not w.cracked:
				w.cracked = true
				stats.walls_cracked += 1
				pw._hurt(w.piece, 0.15)
				if fx != null:
					fx.crack(pw.pieces[w.piece].pos + (w.inward as Vector3) * 0.3, "concrete")
			if share >= 1.0:
				w.over += dt
				if w.over >= OVER_TIME:
					_cave_in(w)
			else:
				w.over = 0.0


## The largest bending moment (kNm per metre of wall) in a wall spanning between props at depths z0 and z1 under the
## earth's and the water's push: a simply supported strip, the moment found along it a quarter metre at a time.
func _span_moment(z0: float, z1: float) -> float:
	var span := z1 - z0
	var n := maxi(4, ceili(span / 0.25))
	var dz := span / n
	var total := 0.0
	var arm := 0.0
	var loads := PackedFloat32Array()
	loads.resize(n)
	for k in n:
		var z := z0 + (k + 0.5) * dz
		loads[k] = Ground.wall_pressure(site, z) * dz
		total += loads[k]
		arm += loads[k] * (k + 0.5) * dz
	var r0 := total - arm / span      # the reaction at the top prop
	var best := 0.0
	var shear := r0
	var m := 0.0
	for k in n:
		m += shear * dz - loads[k] * dz / 2.0
		shear -= loads[k]
		best = maxf(best, absf(m))
	return best


## The moment (kNm per metre) at the foot of a wall standing up from its prop at depth z1 to its top at z0 with nothing
## propping it above: the push on everything above the foot, each by its lever arm.
func _cantilever_moment(z0: float, z1: float) -> float:
	var m := 0.0
	var z := z0
	while z < z1 - 0.001:
		var dz := minf(0.25, z1 - z)
		var zm := z + dz / 2.0
		m += Ground.wall_pressure(site, zm) * dz * (z1 - zm)
		z += dz
	return m


## The bending strength (kNm per metre) of a reinforced concrete wall: its bars' design strength at a lever arm of
## eight tenths of its thickness, less what damage has taken.
func _wall_strength(w: Dictionary) -> float:
	var p := pw.pieces[w.piece]
	var rho := p.rebar if p.rebar > 0.0 else WALL_REBAR
	var t: float = w.t
	var m := 0.87 * STEEL_FY * rho * t * 0.8 * t
	return m * (1.0 - 0.7 * pw.damage[w.piece])


## The earth pushes a wall in: it comes away from the ground and falls into the pit, turning about its foot.
func _cave_in(w: Dictionary) -> void:
	var i: int = w.piece
	var p := pw.pieces[i]
	stats.walls_caved += 1
	p.bolted = false
	var inward: Vector3 = w.inward
	var along := inward.cross(Vector3.UP)
	pw.free_piece(i, inward * 1.8 + Vector3(0, -0.3, 0), along * 1.2)
	if fx != null:
		fx.impact(p.pos + inward * 0.4, "brick", 3.0)
	gave.emit(p.pos, "wall")


# --- Drawing ------------------------------------------------------------------------------------------------------------

## A foundation member gave way: what stood on it and what it carried are drawn lower with it.
func _on_sunk(i: int) -> void:
	var p := pw.pieces[i]
	if p.role == "pile":
		for e in piles:
			if e.piece == i:
				e.settle = maxf(e.settle, 0.25)


## Pushes the settlement of every foundation member that has settled (and what stands on it) to PieceWorld to draw,
## at most twice a second for each building.
func _push_settlement() -> void:
	var want := {}
	for e in piles:
		if e.settle > 0.003:
			for r in e.raft:
				want[r] = maxf(float(want.get(r, 0.0)), e.settle * 0.6)
	for c in caps:
		if c.n0 == 0:
			continue
		var p := pw.pieces[c.piece]
		var s0 := _cap_settle_at(c, Vector2.ZERO)
		if s0 > 0.003:
			want[c.piece] = s0
			for j in c.on:
				var q := pw.pieces[j]
				want[j] = _cap_settle_at(c, Vector2(q.pos.x - p.pos.x, q.pos.z - p.pos.z))
	for i in want:
		if absf(float(want[i]) - float(_drawn.get(i, 0.0))) < 0.004:
			continue
		var k: int = pw.owner_of[i]
		if _clock - float(_pushed.get(k, -9.0)) < 0.5:
			continue
		_drawn[i] = want[i]
		pw.ground_settle[i] = want[i]
		pw.dirty[k] = true
		pw.support_dirty = true
	for i in want:
		if _drawn.has(i):
			_pushed[pw.owner_of[i]] = _clock


## The street-level pile groups, drawn as concrete shafts down from their caps (seen in the ground cutaway).
func _draw_piles() -> void:
	if _pile_mm == null:
		_pile_mm = MultiMeshInstance3D.new()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.62, 0.6, 0.56)
		mat.roughness = 0.9
		var box := BoxMesh.new()
		box.material = mat
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = box
		_pile_mm.multimesh = mm
		_pile_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_pile_mm)
	var xf: Array[Transform3D] = []
	for c in caps:
		if c.n0 == 0:
			continue
		var p := pw.pieces[c.piece]
		var y0: float = p.pos.y - p.size.y / 2
		var length: float = c.toe - c.top
		for k in c.at.size():
			var drop := 0.3 if c.lost[k] else float(c.settle[k])
			if c.gone:
				drop = 0.4
			var q: Vector2 = c.at[k]
			var at := Vector3(p.pos.x + q.x, y0 - length / 2 - drop, p.pos.z + q.y)
			xf.append(Transform3D(Basis.from_scale(Vector3(c.d, length, c.d)), at))
	_pile_mm.multimesh.instance_count = xf.size()
	for k in xf.size():
		_pile_mm.multimesh.set_instance_transform(k, xf[k])
	_pile_mm.visible = cutaway


## The ground cutaway: the street's surface lifted off (main.gd hides it) and the site's layers drawn as see-through
## slabs under the block, the water table as a sheet, so the footings, pile caps, piles and basements show.
func set_cutaway(on: bool) -> void:
	cutaway = on
	if _pile_mm != null:
		_pile_mm.visible = on
	if on and _strata == null:
		_make_strata()
	if _strata != null:
		_strata.visible = on


const STRATA_SIZE := 110.0
const STRATA_DEPTH := 36.0

func _make_strata() -> void:
	_strata = Node3D.new()
	add_child(_strata)
	var top := 0.0
	for l in Ground.site(site).layers:
		var bottom := minf(float(l.to), STRATA_DEPTH)
		if bottom <= top:
			break
		var m := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(STRATA_SIZE, bottom - top - 0.04, STRATA_SIZE)
		m.mesh = box
		m.position = Vector3(0, -(top + bottom) / 2, 0)
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(_layer_color(str(l.kind)), 0.16)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_strata.add_child(m)
		top = bottom
	var water := float(Ground.site(site).water)
	if water < STRATA_DEPTH:
		var sheet := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(STRATA_SIZE, STRATA_SIZE)
		sheet.mesh = plane
		sheet.position = Vector3(0, -water, 0)
		var wm := StandardMaterial3D.new()
		wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wm.albedo_color = Color(0.2, 0.45, 0.85, 0.22)
		wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wm.cull_mode = BaseMaterial3D.CULL_DISABLED
		sheet.material_override = wm
		sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_strata.add_child(sheet)
	_strata.visible = cutaway


static func _layer_color(kind: String) -> Color:
	match kind:
		"fill":
			return Color(0.45, 0.36, 0.3)
		"sand":
			return Color(0.85, 0.72, 0.45)
		"clay":
			return Color(0.42, 0.5, 0.45)
		"weathered_rock":
			return Color(0.6, 0.58, 0.52)
	return Color(0.5, 0.5, 0.52)


## For the tests and the HUD: a short line on the ground and how its foundations stand.
func summary() -> String:
	var worst := 0.0
	for e in piles:
		if pw._still(e.piece) and e.piece < pw.solver.load_of.size():
			worst = maxf(worst, (pw.solver.load_of[e.piece] - e.lift) / e.ult)
	return "%s: %d raft piles (worst at %d%% of what the ground holds), %d pile caps, %d basement walls" % [
		Ground.label(site), piles.size(), roundi(worst * 100.0), caps.size(), walls.size()]
