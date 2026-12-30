class_name OuterLoads
extends Node
## What acts on a building from outside its own frame: the blow of a falling mass on what it lands on, the shock that
## a heavy landing or a charge sends through the ground to everything near it, the soil under each footing, and the
## heat of a fire. Each feeds the structural systems the way the rest of the game does, through a piece's damage, its
## impact load or its loss of a seat, so the classic check and the frame analysis both see it and decide what falls.
## (See /docs and physics-research-loads.md for where the figures come from: progressive-collapse studies, ground
## vibration criteria, geotechnical bearing capacity and the Eurocode fire curves.)

## The ground shook at `at` with this peak particle velocity (mm/s) where the camera is: for the camera's rumble.
signal rumble(at: Vector3, ppv: float)
## A footing pushed past what its soil takes punched into the ground.
signal footing_gave(at: Vector3)

var pw: PieceWorld
var fx: Fx
var cam: Node3D
var stats := {"shocks": 0, "shaken": 0, "glass": 0, "loosened": 0, "settled": 0, "punched": 0, "burning": 0,
	"ignited": 0, "burnt_out": 0, "heated": 0, "ms": 0.0, "ms_peak": 0.0}


# --- Finding what is near -------------------------------------------------------------------------------------------

## Pieces as built, for finding what still stands near a point: a fine grid (HEAT_CELL) for a fire's reach and a coarse
## one of columns (SHOCK_CELL, every height) for a shock's. A piece is put in every cell its box touches, so a long
## slab is found from anywhere along it without every query searching as far as the largest piece reaches (as
## PieceWorld._near must, for the loose pieces too).
const HEAT_CELL := 2.0
const SHOCK_CELL := 8.0
var _fine := {}
var _cols := {}
var _seen := PackedInt32Array()
var _seen_mark := 0


func _build_grids() -> void:
	_fine.clear()
	_cols.clear()
	var n := pw.pieces.size()
	_seen.resize(n)
	_seen.fill(0)
	_seen_mark = 0
	for i in n:
		var p := pw.pieces[i]
		var lo := p.pos - p.size / 2
		var hi := p.pos + p.size / 2
		var a := Vector3i((lo / HEAT_CELL).floor())
		var b := Vector3i((hi / HEAT_CELL).floor())
		for x in range(a.x, b.x + 1):
			for y in range(a.y, b.y + 1):
				for z in range(a.z, b.z + 1):
					var k := _key3(x, y, z)
					if not _fine.has(k):
						_fine[k] = PackedInt32Array()
					_fine[k].append(i)
		for x in range(int(floor(lo.x / SHOCK_CELL)), int(floor(hi.x / SHOCK_CELL)) + 1):
			for z in range(int(floor(lo.z / SHOCK_CELL)), int(floor(hi.z / SHOCK_CELL)) + 1):
				var k := _key2(x, z)
				if not _cols.has(k):
					_cols[k] = PackedInt32Array()
				_cols[k].append(i)


static func _key3(x: int, y: int, z: int) -> int:
	return ((x + 4096) << 26) | ((y + 512) << 13) | (z + 4096)


static func _key2(x: int, z: int) -> int:
	return ((x + 65536) << 20) | (z + 65536)


## What still stands (as built) whose box comes within about r of `at`, each once.
func near_still(at: Vector3, r: float, fine := true) -> PackedInt32Array:
	var out := PackedInt32Array()
	_seen_mark += 1
	var cell := HEAT_CELL if fine else SHOCK_CELL
	var a := Vector3i(((at - Vector3.ONE * r) / cell).floor())
	var b := Vector3i(((at + Vector3.ONE * r) / cell).floor())
	if fine:
		for x in range(a.x, b.x + 1):
			for y in range(a.y, b.y + 1):
				for z in range(a.z, b.z + 1):
					var k := _key3(x, y, z)
					if _fine.has(k):
						_collect(_fine[k], out)
	else:
		for x in range(a.x, b.x + 1):
			for z in range(a.z, b.z + 1):
				var k := _key2(x, z)
				if _cols.has(k):
					_collect(_cols[k], out)
	return out


func _collect(list: PackedInt32Array, out: PackedInt32Array) -> void:
	for i in list:
		if _seen[i] != _seen_mark:
			_seen[i] = _seen_mark
			if pw._still(i):
				out.append(i)


# --- The blow of a landing mass --------------------------------------------------------------------------------------

## How far (m) what is struck and what lies between give under a landing, by the struck piece's material family: the
## crushing of the debris layer and the member, which spends the falling mass's energy. A storey slamming onto a
## timber floor has its blow spread over far more give than one landing on a concrete slab. With the mass's own
## weight W and its speed v, the floor feels W (1 + sqrt(1 + v^2 / (g d))) at the peak (the textbook dynamic
## amplification of a load dropped onto a spring, the spring's give being d); what is added over its weight at rest
## is the impact load. Studies of falling debris (arching and catenary action in the bays it falls through) find it
## lands at half to three quarters of free-fall speed: the speed here is the speed the physics engine measured.
const GIVE := {"concrete": 0.45, "steel": 0.55, "wood": 0.9, "brick": 0.4, "stone": 0.35, "glass": 0.3,
	"plaster": 1.2, "ceiling_tile": 1.5, "fabric": 1.5, "fixture": 1.2}
## Above this speed (m/s) the blow is worked out at it: faster than this a storey has already broken up on whatever it
## first struck, and what reaches the next floor is rubble, spread out.
const BLOW_SPEED_MAX := 9.0
const G := 9.81

## The extra load (tonnes) a mass of `mass` tonnes landing at `speed` m/s puts on a piece of material `mat`, over its
## weight at rest: mass * sqrt(1 + v^2 / (g d)).
static func blow(mass: float, speed: float, mat: String) -> float:
	var v := minf(speed, BLOW_SPEED_MAX)
	var d: float = GIVE.get(Structure.family(mat), GIVE.get(mat, 0.5))
	return mass * sqrt(1.0 + v * v / (G * d))


# --- Ground shock ----------------------------------------------------------------------------------------------------

## The ground's shaking falls off with scaled distance (distance over the square root of the energy put into the
## ground), as blasting and demolition vibration is measured: PPV = SHOCK_K * (R / sqrt(E)) ^ -SHOCK_N, PPV in mm/s,
## R in metres, E in kilojoules (tonnes times (m/s)^2 / 2). With these, a 500 t storey landing at 10 m/s shakes the
## ground at about 50 mm/s 20 m away and 400 mm/s 5 m away; the hotel landing whole is felt across the square.
const SHOCK_K := 2.2
const SHOCK_N := 1.5
## Only this share of a landing's energy goes into the ground (the rest into crushing, heat and noise).
const SHOCK_SHARE := 1.0
## How fast the shaking spreads (m/s): a surface wave in made ground, slow enough to see it run across the street.
const SHOCK_SPEED := 160.0
## Below this the ground's shaking does nothing anyone would notice (mm/s).
const SHOCK_FLOOR := 40.0
## A charge's own kick into the ground, as kilojoules per unit of its power (a game figure).
const CHARGE_SHOCK := 2500.0
## Landings smaller than this (kJ) shake nothing worth working out.
const SHOCK_MIN := 300.0
## Shocks within this distance (m) and time (s) of one still spreading join it.
const SHOCK_JOIN := 6.0
const SHOCK_JOIN_TIME := 0.25
## What each kind of thing takes before shaking hurts it (mm/s), and the damage per mm/s over that. From vibration
## damage criteria: plaster and ceilings crack first, then glass, then weak and already-cracked masonry; sound frames
## of concrete, steel and timber only very close.
const SHAKE := {
	"plaster": [50.0, 0.0025], "ceiling_tile": [40.0, 0.004], "fixture": [60.0, 0.003],
	"glass": [90.0, 0.004], "brick": [110.0, 0.0012], "stone": [120.0, 0.0011],
	"concrete": [280.0, 0.0006], "wood": [250.0, 0.0006], "steel": [450.0, 0.0003],
}
## Glass breaks out at this (mm/s), or at SHAKE_GLASS_CRACKED once it is already cracked.
const SHAKE_GLASS := 260.0
const SHAKE_GLASS_CRACKED := 150.0
## Light fittings and ceiling tiles shake down at this (mm/s).
const SHAKE_LOOSE := 140.0
## An already-damaged piece is shaken this much harder for each unit of damage it carries (cracks open up).
const SHAKE_CRACKED := 1.5
## Most damage shaking does to a piece (it shakes, it doesn't smash). Shaking damage goes by the hardest shaking a
## piece has felt, not by how many times it shook: a second shock no harder than the first opens no new cracks, as
## vibration damage criteria take it, so a building beside a long collapse is cracked, not shaken down.
const SHAKE_MOST := 0.35
## Puffs of dust shaken from what the shock hurts, at most this many per step.
const SHAKE_PUFFS := 6

var shocks: Array = []   # {at, energy, age, r, list: PackedInt64Array of (mm << 20 | piece), next, cam_done}
var shaken_to := {}
var energies: Array = []  # the energy (kJ) of each shock since the block was built (for the tests)      # piece -> the most damage shaking has done it so far


## The ground takes a blow of `energy` kilojoules at `at`.
func shock(at: Vector3, energy: float) -> void:
	if pw == null or energy < SHOCK_MIN:
		return
	for s in shocks:
		if s.age < SHOCK_JOIN_TIME and (s.at as Vector3).distance_to(at) < SHOCK_JOIN and s.r < SHOCK_JOIN:
			s.energy += energy
			s.list = _ring(s.at, s.energy)
			s.next = 0
			s.r = 0.0
			return
	stats.shocks += 1
	energies.append(int(energy))
	shocks.append({"at": at, "energy": energy, "age": 0.0, "r": 0.0, "list": _ring(at, energy), "next": 0, "cam_done": false})


## How hard the ground shakes (mm/s) at r metres from a blow of e kilojoules.
static func ppv(r: float, e: float) -> float:
	return SHOCK_K * pow(maxf(r, 0.5) / sqrt(maxf(e, 1.0)), -SHOCK_N)


## How far a blow of e kilojoules shakes anything (where it falls to SHOCK_FLOOR).
static func reach(e: float) -> float:
	return sqrt(e) * pow(SHOCK_K / SHOCK_FLOOR, 1.0 / SHOCK_N)


## Everything still standing within reach of a shock, nearest first (millimetres above the piece's index).
func _ring(at: Vector3, e: float) -> PackedInt64Array:
	var keys := PackedInt64Array()
	var r := reach(e)
	for i in near_still(at, r, false):
		var p := pw.pieces[i]
		var q := (at - p.pos).abs() - p.size / 2
		var d := Vector3(maxf(q.x, 0), maxf(q.y, 0), maxf(q.z, 0)).length()
		if d < r:
			keys.append((int(d * 1000.0) << 20) | i)
	keys.sort()
	return keys


func _step_shocks(dt: float) -> void:
	var puffs := SHAKE_PUFFS
	for s in shocks.duplicate():
		s.age += dt
		s.r = s.age * SHOCK_SPEED
		var list: PackedInt64Array = s.list
		var e: float = s.energy
		if not s.cam_done and cam != null and is_instance_valid(cam):
			var dc := cam.global_position.distance_to(s.at)
			if dc <= s.r:
				s.cam_done = true
				rumble.emit(s.at, ppv(dc, e))
		while s.next < list.size():
			var key: int = list[s.next]
			var d := float(key >> 20) / 1000.0
			if d > s.r:
				break
			s.next += 1
			var i := key & 0xFFFFF
			if not pw._still(i):
				continue
			if _shake(i, ppv(d, e)) and puffs > 0:
				puffs -= 1
				if fx != null:
					fx.crack(pw.pieces[i].pos, pw.pieces[i].mat)
		var done: bool = s.next >= list.size() and (s.cam_done or cam == null or s.r > reach(e) * 1.5)
		if done:
			shocks.erase(s)


## Shakes piece i at v mm/s. True when it was hurt.
func _shake(i: int, v: float) -> bool:
	var p := pw.pieces[i]
	var m := p.mat if SHAKE.has(p.mat) else Structure.family(p.mat)
	if not SHAKE.has(m):
		return false
	v *= 1.0 + SHAKE_CRACKED * pw.damage[i]
	if p.mat == "glass":
		if v > (SHAKE_GLASS_CRACKED if pw.damage[i] > 0.4 else SHAKE_GLASS):
			stats.glass += 1
			pw.destroy(i, Vector3(randf_range(-1, 1), -0.5, randf_range(-1, 1)))
			return true
	if (m == "fixture" or m == "ceiling_tile") and v > SHAKE_LOOSE and pw.interior[i]:
		stats.loosened += 1
		pw.free_piece(i, Vector3(0, -0.5, 0))
		return true
	var limit: float = SHAKE[m][0]
	if v <= limit:
		return false
	var want := minf((v - limit) * SHAKE[m][1], SHAKE_MOST)
	var hurt := want - float(shaken_to.get(i, 0.0))
	if hurt < 0.01:
		return false
	shaken_to[i] = want
	stats.shaken += 1
	pw._hurt(i, hurt)
	return hurt > 0.05


# --- Soil and footings -----------------------------------------------------------------------------------------------

## Each footing was designed for the weight the building puts on it, with this safety factor on the soil's bearing
## capacity (the ultimate pressure it takes before it shears out from under the footing), as foundations are sized.
## Nothing that stands as built pushes a footing past a third of its capacity; a load moved onto it from a lost
## column beside it, rubble heaped on the floors above or a blow from a falling neighbour can.
const SOIL_FS := 3.0
## The least the soil takes under any footing (tonnes per square metre, about 250 kPa: a firm made ground), whatever
## light load it was designed for. Pile caps carry their piles down to firm strata and take PILE_K times more.
const SOIL_MIN := 25.0
const PILE_K := 3.0
## Past this share of its capacity a footing starts to settle (the soil yields under its edges), slowly at first, then
## faster as the share grows; at the full capacity the soil shears and it punches straight in.
const SOIL_YIELD := 0.55
## Settlement rate (m/s) at the full capacity, and the settlement at which it has punched in all the same.
const SINK_RATE := 0.06
const PUNCH_AT := 0.12
## Shaking densifies loose ground: a shock passing a footing at more than SHAKE_SINK_FROM mm/s settles it a little.
const SHAKE_SINK_FROM := 120.0
const SHAKE_SINK := 0.00004   # m per mm/s over that
## How often (s) the footings are looked at.
const SOIL_EVERY := 0.2

## Where each footing's ultimate bearing capacity (tonnes per square metre) comes from, for ground types and
## foundation kinds worked out elsewhere: a Callable taking the footing's entry (below) and the pressure under it as
## built, and returning its capacity, or a negative number to keep the design rule here (SOIL_FS, SOIL_MIN, PILE_K).
## Set before the first structural check has been read (the design is made on the first soil step).
var capacity_from: Callable
## One entry per footing or pile cap with something bearing on it: piece (its index), area (m2, plan), on (the
## grounded pieces standing on it), capacity (t/m2, ultimate), settle (m so far), at (its centre at ground level),
## punched, pile (a pile cap), over (s spent past capacity), share (pressure over capacity at the last look).
var footings: Array = []
var _soil_clock := 0.0
var _designed := false


func _find_footings() -> void:
	footings.clear()
	_designed = false
	for i in pw.pieces.size():
		var p := pw.pieces[i]
		if not p.bolted or p.pos.y > 0.0 or (p.role != "footing" and p.role != "pile_cap"):
			continue
		var top := p.pos.y + p.size.y / 2
		var on := PackedInt32Array()
		for j in p.neighbours:
			var q := pw.pieces[j]
			if q.anchored and not q.bolted and absf(q.pos.y - q.size.y / 2 - top) < 0.05 and pw.solver.holds[j]:
				on.append(j)
		if on.is_empty():
			continue
		footings.append({"piece": i, "area": p.size.x * p.size.z, "on": on, "capacity": 0.0, "settle": 0.0,
			"at": Vector3(p.pos.x, 0.0, p.pos.z), "punched": false, "pile": p.role == "pile_cap", "over": 0.0, "share": 0.0})


## The pressure (tonnes per square metre) under footing f now: what the pieces on it carry to the ground, by the
## last structural check, and the footing's own weight.
func pressure(f: Dictionary) -> float:
	var total: float = pw.pieces[f.piece].mass
	var lo: PackedFloat32Array = pw.solver.load_of
	for j in f.on:
		if pw._still(j) and j < lo.size():
			total += lo[j]
	return total / maxf(f.area, 0.05)


## The design: each footing's capacity from the pressure under it as built.
func _design() -> void:
	if pw.solver.load_of.is_empty():
		return
	_designed = true
	for f in footings:
		var built := pressure(f)
		var floor_q := SOIL_MIN * (PILE_K if f.pile else 1.0)
		f.capacity = maxf(built * SOIL_FS, floor_q)
		if capacity_from.is_valid():
			var own: float = capacity_from.call(f, built)
			if own > 0.0:
				f.capacity = own


func _step_soil(dt: float) -> void:
	_soil_clock += dt
	if _soil_clock < SOIL_EVERY:
		return
	var step := _soil_clock
	_soil_clock = 0.0
	if not _designed:
		_design()
		return
	for f in footings:
		if f.punched:
			continue
		var share: float = pressure(f) / f.capacity
		f.share = share
		if share >= 1.0:
			# The soil shears out from under it: it goes at once (a few tenths of a second of overload).
			f.over += step
			if f.over > 0.3:
				_punch(f)
			continue
		f.over = 0.0
		if share > SOIL_YIELD:
			var t: float = (share - SOIL_YIELD) / (1.0 - SOIL_YIELD)
			f.settle += SINK_RATE * t * t * step
			stats.settled += 1
			if f.settle >= PUNCH_AT:
				_punch(f)


## A shock passing the footings settles the ground under them a little.
func _shake_soil(at: Vector3, e: float) -> void:
	for f in footings:
		if f.punched:
			continue
		var v := ppv((f.at as Vector3).distance_to(Vector3(at.x, 0.0, at.z)), e)
		if v > SHAKE_SINK_FROM:
			f.settle += (v - SHAKE_SINK_FROM) * SHAKE_SINK
			if f.settle >= PUNCH_AT:
				_punch(f)


## Footing f punches into the soil: what stood on it loses its seat, drops and is crushed at its foot, and the
## structural check finds what that brings down.
func _punch(f: Dictionary) -> void:
	f.punched = true
	stats.punched += 1
	for j in f.on:
		if pw._still(j):
			pw._hurt(j, 0.6)
			pw.free_piece(j, Vector3(0, -1.5, 0))
	pw.support_dirty = true
	if fx != null:
		fx.impact(f.at + Vector3(0, 0.3, 0), "concrete", 4.0)
	footing_gave.emit(f.at)


# --- Fire heat -------------------------------------------------------------------------------------------------------

## A fire's minutes pass this many times faster than the game's seconds, so a fire that would take a quarter of an
## hour to weaken a steel beam does it in about fifteen seconds of play.
const FIRE_TIME := 60.0
## Flame and hot gas next to a burning piece (C), and how it falls off with distance (m) from it; what is above a fire
## sits in the hot layer under the ceiling and is heated as if this much nearer.
const FLAME_T := 900.0
const HEAT_REACH := 1.1
const HEAT_UP := 0.55
const HEAT_RADIUS := 3.5
const AMBIENT := 20.0
## How fast each material follows the gas round it (time constant, in fire seconds): thin unprotected steel in
## minutes, glass in a minute, timber's surface quickly; concrete and masonry members (thick, and poor conductors)
## warm through only a little in the length of a fire: after 40 minutes their average is a few hundred degrees at most.
const HEAT_TAU := {"steel": 420.0, "glass": 60.0, "wood": 240.0, "fabric": 30.0, "plaster": 900.0,
	"concrete": 15000.0, "brick": 15000.0, "stone": 18000.0, "fixture": 120.0, "ceiling_tile": 300.0}
## Timber, fabric and asphalt shingle catch fire at this (C), the piloted ignition of wood.
const IGNITE_T := 300.0
## How fast timber chars from each exposed face (mm per fire minute): softwood 0.8 (Eurocode 5); fabric burns away
## far faster.
const CHAR_RATE := {"wood": 0.8, "fabric": 12.0}
## Steel's strength left at temperature (Eurocode 3, reduction factor for effective yield strength).
const STEEL_KY := [[20.0, 1.0], [400.0, 1.0], [500.0, 0.78], [600.0, 0.47], [700.0, 0.23], [800.0, 0.11], [900.0, 0.06], [1200.0, 0.0]]
## Aluminium loses its strength far sooner (half by about 250 C).
const ALU_KY := [[20.0, 1.0], [150.0, 0.9], [250.0, 0.5], [350.0, 0.2], [500.0, 0.05]]
## Glass cracks from the heat at GLASS_CRACK_T and falls out at GLASS_FALL_T.
const GLASS_CRACK_T := 150.0
const GLASS_FALL_T := 280.0
## Concrete above this spalls and weakens a little at its surface (C); the core stays cool.
const CONCRETE_HOT := 300.0
## The most pieces burning at once (the game's cost), and how often (s) the heat is worked out.
const MAX_FIRES := 120
const HEAT_EVERY := 0.25
## A burning piece shows flames (through Fx, which draws at most a handful) this often (s) while it burns.
const FLAME_EVERY := 4.0

## When another system owns the fire (its spread, burning and flames), it hands its per-piece heat here: a Callable
## taking nothing and returning {piece: temperature C} for every piece warmer than ambient. Then this file keeps only
## what heat does to strength (steel by the Eurocode curve, timber by the section its char leaves, glass and concrete)
## and spreads, burns and draws nothing itself. Unset, it runs its own fire as below.
var heat_from: Callable
## Same, for how deep each burning piece has charred (mm): {piece: mm}. Optional with heat_from.
var char_from: Callable
## Where a material's own fire behaviour comes from, when the materials have it (real fire ratings): a Callable taking
## a piece index and returning its heating time constant in fire seconds (how fast it follows the gas round it), or a
## negative number to keep HEAT_TAU's figure.
var tau_from: Callable

## Runs fires this much faster again (the --fire capture, which a software renderer can only draw a few seconds of).
var fire_speed := 1.0
var temp := {}          # piece -> temperature (C), for pieces warmer than ambient
var burning := {}       # piece -> {char: mm charred, flame: s to next flame}
var _heat_clock := 0.0


## Sets piece i alight (if it burns). Does nothing when another system owns the fire (heat_from).
func ignite(i: int) -> void:
	if heat_from.is_valid():
		return
	if pw == null or i < 0 or i >= pw.pieces.size() or not pw.alive[i] or burning.has(i):
		return
	var fam := Structure.family(pw.pieces[i].mat)
	if not CHAR_RATE.has(fam) and pw.pieces[i].mat != "fabric":
		return
	if burning.size() >= MAX_FIRES:
		return
	burning[i] = {"char": 0.0, "flame": 0.0}
	temp[i] = maxf(temp.get(i, AMBIENT), IGNITE_T)
	stats.ignited += 1


## Sets alight whatever burns within r metres of `at` (for the --fire capture and the tests).
func ignite_at(at: Vector3, r := 1.5) -> int:
	var n := 0
	for i in near_still(at, r):
		if pw.pieces[i].pos.distance_to(at) < r + pw.pieces[i].size.length() / 2:
			var before := burning.size()
			ignite(i)
			n += burning.size() - before
	return n


## Sets alight everything that burns on the first storey of building `name` whose floor is above min_y: the desks,
## chairs and partitions of an office floor. Returns how many caught.
func ignite_storey(name: String, min_y: float) -> int:
	var base := 0
	for s in pw.structures:
		if s.name == name:
			break
		base += s.pieces.size()
	var floor_y := INF
	var burnable := PackedInt32Array()
	for i in range(base, base + pw.structures[pw.owner_of[base]].pieces.size()):
		var p := pw.pieces[i]
		if pw.interior[i] and (Structure.family(p.mat) == "wood" or p.mat == "fabric") and p.pos.y > min_y:
			burnable.append(i)
			floor_y = minf(floor_y, p.pos.y - p.size.y / 2)
	var n := 0
	for i in burnable:
		if pw.pieces[i].pos.y - pw.pieces[i].size.y / 2 < floor_y + 1.5:
			var before := burning.size()
			ignite(i)
			n += burning.size() - before
	return n


## Strength left in steel (or aluminium, by alu) at t C.
static func steel_strength(t: float, alu := false) -> float:
	var table: Array = ALU_KY if alu else STEEL_KY
	if t <= table[0][0]:
		return 1.0
	for k in range(1, table.size()):
		if t <= table[k][0]:
			var a: Array = table[k - 1]
			var b: Array = table[k]
			return lerpf(a[1], b[1], (t - a[0]) / (b[0] - a[0]))
	return 0.0


func _step_heat(dt: float) -> void:
	_heat_clock += dt
	if _heat_clock < HEAT_EVERY:
		return
	var step := _heat_clock
	_heat_clock = 0.0
	if heat_from.is_valid():
		_external_heat()
		return
	if burning.is_empty() and temp.is_empty():
		return
	var fire_s := step * FIRE_TIME * fire_speed
	# The gas round each piece near a fire: the hottest any burning piece makes it.
	var gas := {}
	for i in burning.keys():
		if not pw.alive[i]:
			burning.erase(i)
			continue
		var src := pw.transform_of(i).origin
		var ssize: Vector3 = pw.pieces[i].size
		for j in near_still(src, HEAT_RADIUS + ssize.length() / 2):
			if j == i:
				continue
			var q := (src - pw.pieces[j].pos).abs() - (pw.pieces[j].size + ssize) / 2
			var d := Vector3(maxf(q.x, 0), maxf(q.y, 0), maxf(q.z, 0)).length()
			if pw.pieces[j].pos.y > src.y:
				d *= HEAT_UP
			if d > HEAT_RADIUS:
				continue
			var g := AMBIENT + (FLAME_T - AMBIENT) * exp(-d / HEAT_REACH)
			if g > gas.get(j, AMBIENT):
				gas[j] = g
	for j in gas:
		if not temp.has(j):
			temp[j] = AMBIENT
	stats.heated = temp.size()
	for j in temp.keys():
		if not pw.alive[j]:
			temp.erase(j)
			continue
		var p := pw.pieces[j]
		var fam := Structure.family(p.mat)
		var tau: float = HEAT_TAU.get(p.mat, HEAT_TAU.get(fam, 3000.0))
		if tau_from.is_valid():
			var own: float = tau_from.call(j)
			if own > 0.0:
				tau = own
		var g: float = FLAME_T if burning.has(j) else gas.get(j, AMBIENT)
		var t: float = temp[j]
		t += (g - t) * (1.0 - exp(-fire_s / tau))
		temp[j] = t
		if t < AMBIENT + 5.0 and not gas.has(j):
			temp.erase(j)
			continue
		_heat_effect(j, t, fam)
	for i in burning.keys():
		if pw.alive[i]:
			_burn(i, fire_s, step)
	stats.burning = burning.size()


## Heat from the system that owns the fire: only its effect on strength is worked out here.
func _external_heat() -> void:
	var heat: Dictionary = heat_from.call()
	var chars: Dictionary = char_from.call() if char_from.is_valid() else {}
	temp = heat
	stats.heated = heat.size()
	for j in heat:
		if j < 0 or j >= pw.pieces.size() or not pw.alive[j]:
			continue
		var p := pw.pieces[j]
		var fam := Structure.family(p.mat)
		if fam == "wood" or p.mat == "fabric":
			if chars.has(j) and pw._still(j):
				var half := minf(minf(p.size.x, p.size.y), p.size.z) * 500.0
				var left := 1.0 - minf(float(chars[j]) / maxf(half, 1.0), 1.0)
				var want := clampf((1.0 - left * left) / StructureSolver.DAMAGE_WEAKENS, 0.0, 1.0)
				if want > pw.damage[j] + 0.02:
					pw._hurt(j, want - pw.damage[j])
			continue
		_heat_effect(j, float(heat[j]), fam)


## What heat at t C does to piece j.
func _heat_effect(j: int, t: float, fam: String) -> void:
	var p := pw.pieces[j]
	if fam == "steel" and pw._still(j):
		var ky := steel_strength(t, p.mat == "aluminium")
		var want := clampf((1.0 - ky) / StructureSolver.DAMAGE_WEAKENS, 0.0, 1.0)
		if want > pw.damage[j] + 0.02:
			pw._hurt(j, want - pw.damage[j])
	elif p.mat == "glass" and pw._still(j):
		if t > GLASS_FALL_T:
			stats.glass += 1
			pw.destroy(j, Vector3(0, -0.5, 0))
		elif t > GLASS_CRACK_T and pw.damage[j] < 0.5:
			pw._hurt(j, 0.5 - pw.damage[j])
	elif fam == "concrete" and t > CONCRETE_HOT and pw._still(j):
		var want := minf((t - CONCRETE_HOT) / 600.0 * 0.3, 0.3)
		if want > pw.damage[j] + 0.02:
			pw._hurt(j, want - pw.damage[j])
	elif (fam == "wood" or p.mat == "fabric") and t >= IGNITE_T and not burning.has(j):
		ignite(j)


## Piece i burns on: it chars from its faces, losing section (damage), until it is burnt through.
func _burn(i: int, fire_s: float, step: float) -> void:
	var b: Dictionary = burning[i]
	var p := pw.pieces[i]
	var fam := "fabric" if p.mat == "fabric" else Structure.family(p.mat)
	b.char += CHAR_RATE.get(fam, 0.8) * fire_s / 60.0
	var half := minf(minf(p.size.x, p.size.y), p.size.z) * 500.0   # mm from a face to the middle of its thinnest way
	var left := 1.0 - minf(b.char / maxf(half, 1.0), 1.0)
	# Strength goes with the section left: a beam charred halfway through is a beam of half the depth.
	var want := clampf((1.0 - left * left) / StructureSolver.DAMAGE_WEAKENS, 0.0, 1.0)
	if pw._still(i) and want > pw.damage[i] + 0.02:
		pw._hurt(i, want - pw.damage[i])
	b.flame -= step
	if b.flame <= 0.0 and fx != null:
		b.flame = FLAME_EVERY
		fx.ignite(i)
	if left <= 0.08:
		burning.erase(i)
		temp.erase(i)
		stats.burnt_out += 1
		pw.scorch(i)
		pw.destroy(i, Vector3(0, -0.3, 0), 0.3)


# --- Running --------------------------------------------------------------------------------------------------------

## The block was (re)built: start from cold ground and no fires.
func set_world(world: PieceWorld) -> void:
	pw = world
	shocks.clear()
	_blows.clear()
	energies.clear()
	shaken_to.clear()
	temp.clear()
	burning.clear()
	for k in stats:
		stats[k] = 0
	_soil_clock = 0.0
	_heat_clock = 0.0
	_find_footings()
	_build_grids()
	pw.thudded.connect(func(at: Vector3, momentum: float): thud(at, momentum))
	pw.landed.connect(func(at: Vector3, mass: float, speed: float): landed(at, mass, speed))
	pw.ignited.connect(ignite)


## A mass came down hard at `at`: its blow goes into the ground (worked out on the next physics step).
func landed(at: Vector3, mass: float, speed: float) -> void:
	var e := 0.5 * mass * speed * speed * SHOCK_SHARE
	if e >= SHOCK_MIN:
		_blows.append([Vector3(at.x, 0.0, at.z), e])


## A heavy piece struck the ground hard (PieceWorld.thudded, faster than 4 m/s): its energy, taken at a typical
## 6 m/s for the momentum it reports, goes into the ground with the rest landing in the same step nearby.
func thud(at: Vector3, momentum: float) -> void:
	_blows.append([Vector3(at.x, 0.0, at.z), 0.5 * momentum * THUD_SPEED * SHOCK_SHARE])


const THUD_SPEED := 6.0


## A charge went off at `at` with this power.
func charge(at: Vector3, power := 1.0) -> void:
	_blows.append([at, CHARGE_SHOCK * power])


var _blows: Array = []    # [at, kJ] landed or set off since the last step


func _take_blows() -> void:
	# Blows close together in one step join before their rings are found (a storey breaking up lands in many places).
	var merged: Array = []
	for b in _blows:
		var joined := false
		for m in merged:
			if (m[0] as Vector3).distance_to(b[0]) < SHOCK_JOIN:
				m[0] = (m[0] * m[1] + b[0] * b[1]) / (m[1] + b[1])
				m[1] += b[1]
				joined = true
				break
		if not joined:
			merged.append([b[0], b[1]])
	_blows.clear()
	for m in merged:
		if m[1] >= SHOCK_MIN:
			shock(m[0], m[1])
			_shake_soil(m[0], m[1])


func _physics_process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_phys(dt)
	Perf.add("loads.phys", Time.get_ticks_usec() - t0)


func _frame_phys(dt: float) -> void:
	if pw == null or not is_instance_valid(pw):
		return
	var t0 := Time.get_ticks_usec()
	_step(dt)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	stats.ms += ms
	stats.ms_peak = maxf(stats.ms_peak, ms)


func _step(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	if not _blows.is_empty():
		_take_blows()
	var t1 := Time.get_ticks_usec()
	if not shocks.is_empty():
		_step_shocks(dt)
	var t2 := Time.get_ticks_usec()
	if not footings.is_empty():
		_step_soil(dt)
	var t3 := Time.get_ticks_usec()
	if not burning.is_empty() or not temp.is_empty() or heat_from.is_valid():
		_step_heat(dt)
	var t4 := Time.get_ticks_usec()
	if profile:
		_prof[0] += t1 - t0; _prof[1] += t2 - t1; _prof[2] += t3 - t2; _prof[3] += t4 - t3


var profile := false
var _prof := [0, 0, 0, 0]
