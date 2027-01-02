class_name Fire
extends Node3D
## Fire: what catches, how it spreads, how it burns down to embers and charcoal and goes out, and how it looks.
##
## Each piece of something that burns (timber, fabric, asphalt shingle) can be alight. A piece that catches grows from
## a lick of flame to a full fire over its material's growth time, chars inward from its faces at its char rate, and its
## flames (and the heat it gives the pieces round it) follow how much of it is still there. When it is charred nearly
## through it stops flaming: a member that was carrying something gives way and drops, furniture slumps, and what is
## left glows as embers for a while, then lies as black charcoal, out.
##
## This file owns the fire's heat too: how hot every piece near a fire gets. What still stands is heated from each
## burning piece by distance (OuterLoads' grid of pieces as built finds them; the hot layer under a ceiling makes what
## is above nearer); fallen rubble, which that grid can't see, from a coarse grid of the air in world space that the
## fires heat (hotter straight above a fire, where its plume rises). OuterLoads (scripts/loads.gd) reads the result
## (heat_map, char_map) and works out what heat does to strength: steel on the Eurocode curve, timber by the section
## its char leaves, glass cracking, concrete spalling.
##
## What starts a fire: a charge's fireball (fireball()), sparks from cut live wiring and a pole's transformer bursting
## (spark()), timber thrown by a charge (PieceWorld.ignited), and fire itself, spreading by heat.
##
## Per-material numbers come from the material's own fire rating in Structure.MATERIALS when it has one (see props()),
## else from PROPS here, grounded in published values (piloted ignition of wood about 300 C, Eurocode 5 char rate 0.8
## mm/min for softwood, upholstery peaking in seconds, not minutes).
##
## Cost: the burn and spread step runs four times a second, at most MAX_BURNING pieces; flames, smoke and sparks are GPU
## particles from fixed pools, and a handful of pooled lights follow the biggest fires.

signal ignited_piece(index: int)
signal burnt_out(index: int)

## Fire time against play time, as OuterLoads keeps it (a fire minute passes in a second of play).
const FIRE_TIME := OuterLoads.FIRE_TIME
const AMBIENT := 20.0
## Most pieces alight at once (the cost of the spread step), and how often (s) burning and spreading are worked out.
const MAX_BURNING := 240
const STEP_EVERY := 0.25
## Charred this far through (share of its thinnest half), a piece no longer flames: it is embers.
const BURNT := 0.12

## Fallback fire ratings, by material or material family. combustible: it burns at all. ignite_c: piloted ignition
## temperature (C). char_mm_min: how fast it chars (or burns away) from each exposed face, mm per fire minute.
## grow_s: fire seconds from catching to full flame. hrr: peak heat release (kW per m2 of surface), which sizes its
## flames, its smoke and the heat it gives off. smoke: how sooty its smoke is (0 pale, 1 black). ember_s: fire seconds
## it glows as embers after it stops flaming.
const PROPS := {
	"wood": {"combustible": true, "ignite_c": 300.0, "char_mm_min": 0.8, "grow_s": 240.0, "hrr": 250.0, "smoke": 0.35, "ember_s": 900.0},
	"fabric": {"combustible": true, "ignite_c": 250.0, "char_mm_min": 12.0, "grow_s": 25.0, "hrr": 450.0, "smoke": 0.85, "ember_s": 150.0},
	"shingle": {"combustible": true, "ignite_c": 330.0, "char_mm_min": 2.5, "grow_s": 120.0, "hrr": 350.0, "smoke": 1.0, "ember_s": 300.0},
}
const FIELDS := ["ignite_c", "char_mm_min", "grow_s", "hrr", "smoke", "ember_s"]

## Settings the menu can change (scripts/ui): fire at all, how far it spreads, how fast it burns.
static var enabled := true
static var spread := 1.0
static var speed := 1.0
## Fireballs at charges (the menu's switch); a fireball's size is also scaled by this.
static var fireballs := 1.0

var pw: PieceWorld
var loads: OuterLoads
var fx: Fx
var rng := RandomNumberGenerator.new()

## Piece -> its fire: {char: mm charred, half: mm from face to middle (thinnest way), inten: 0..1 flame now,
## p: its fire rating, flame / smoke / spark: particles owed (fractions carried between frames)}.
var burning := {}
## Piece -> [fire seconds of glow left, fire seconds it started with]: charred through, glowing, no flame.
var embers := {}
## Pieces burnt out (charcoal): they never catch again.
var out := {}
## Temperatures (C) of the pieces warmer than the air round them, standing or loose (burning ones are at flame
## temperature: heat_of).
var temp := {}
var flammable := PackedInt32Array()
var stats := {"ignited": 0, "burnt_out": 0, "out": 0, "fireballs": 0, "sparks_caught": 0, "ms": 0.0, "ms_peak": 0.0,
	"peak_burning": 0, "spread_loose": 0}

## The air over fires, a coarse grid in world space: cell -> heat (a fire's worth of heat, roughly 1 per full flame of
## a square metre). Rebuilt every step from what burns, so a fire that moves (a burning beam falling) takes its heat
## with it.
const CELL := 1.5
var air := {}
## Loose pieces that burn, by the cell they lay in at the last look (refreshed every LOOSE_EVERY s).
const LOOSE_EVERY := 1.0
var _loose := {}
## Every piece as built, by the cells of the air grid its box lies across: how the air's heat finds what still stands.
var _still_cells := {}
var _loose_clock := 0.0
var _where := {}         # piece -> its position this step (burning pieces)


func set_world(world: PieceWorld) -> void:
	pw = world
	burning.clear()
	embers.clear()
	out.clear()
	temp.clear()
	air.clear()
	_loose.clear()
	for k in stats:
		stats[k] = 0
	flammable = PackedInt32Array()
	_still_cells.clear()
	for i in pw.pieces.size():
		if not props(pw.pieces[i].mat).is_empty():
			flammable.append(i)
		var cells := {}
		for at in _along(i, Transform3D(Basis(), pw.pieces[i].pos)):
			cells[Vector3i((at / CELL).floor())] = true
		for c in cells:
			if not _still_cells.has(c):
				_still_cells[c] = PackedInt32Array()
			_still_cells[c].append(i)
	_clear_fx()


## The fire rating of material `mat`, or {} if it doesn't burn. The material's own fields (Structure.MATERIALS) win;
## any it lacks come from PROPS.
static func props(mat: String) -> Dictionary:
	return rating(Structure.MATERIALS.get(mat, {}), mat)


## The fire rating given a material's entry `m` (as in Structure.MATERIALS) for material `mat`. The material
## registry's own `fire` entry (MaterialLib: combustible, ignition_c, char_mm_min, burn_g_m2_s, heat_mj_kg, smoke)
## wins; flat fields of the same meaning are taken too; what neither gives comes from PROPS.
static func rating(m: Dictionary, mat: String) -> Dictionary:
	var fam := Structure.family(mat)
	var base: Dictionary = PROPS.get(mat, PROPS.get(fam, {}))
	var f: Dictionary = m.get("fire", m)
	if not f.has("combustible"):
		return base
	if not f.combustible:
		return {}
	var r: Dictionary = base.duplicate() if not base.is_empty() else PROPS.wood.duplicate()
	var ign: float = float(f.get("ignition_c", f.get("ignite_c", r.ignite_c)))
	if ign > 0.0:
		r.ignite_c = ign
	if f.has("char_mm_min") and float(f.char_mm_min) > 0.0:
		r.char_mm_min = float(f.char_mm_min)
		if not base.has("grow_s") or base.is_empty():
			# What chars fast flares up fast: upholstery in seconds, timber over minutes.
			r.grow_s = clampf(200.0 / r.char_mm_min, 15.0, 300.0)
			r.ember_s = clampf(700.0 / sqrt(r.char_mm_min), 60.0, 900.0)
	if float(f.get("hrr_kw_m2", 0.0)) > 0.0:
		r.hrr = float(f.hrr_kw_m2)
	elif f.has("burn_g_m2_s") and f.has("heat_mj_kg") and float(f.burn_g_m2_s) > 0.0:
		# Heat release per square metre: how fast it burns times the heat in each gram (g/s x MJ/kg = kW).
		r.hrr = clampf(float(f.burn_g_m2_s) * float(f.heat_mj_kg), 60.0, 900.0)
	elif f.has("hrr"):
		r.hrr = float(f.hrr)
	if f.has("smoke_k"):
		r.smoke = float(f.smoke_k)
	elif f.has("smoke"):
		var sm = f.smoke
		r.smoke = float({"none": 0.1, "light": 0.3, "heavy": 0.75, "toxic": 1.0}.get(sm, 0.5)) if sm is String else float(sm)
	for k in ["grow_s", "ember_s"]:
		if float(f.get(k, 0.0)) > 0.0:
			r[k] = float(f[k])
	return r


func is_burning(i: int) -> bool:
	return burning.has(i)


## How much of piece i is left after the fire (1 untouched, 0 burnt through): for the strength it keeps.
func burn_left(i: int) -> float:
	if burning.has(i):
		var b: Dictionary = burning[i]
		return 1.0 - minf(b.char / maxf(b.half, 1.0), 1.0)
	if embers.has(i) or out.has(i):
		return 0.0
	return 1.0


## mm charred from each face of piece i so far.
func char_mm(i: int) -> float:
	if burning.has(i):
		return burning[i].char
	if embers.has(i) or out.has(i):
		return minf(minf(pw.pieces[i].size.x, pw.pieces[i].size.y), pw.pieces[i].size.z) * 500.0
	return 0.0


## How hot piece i is (C): near a flame's temperature for what burns, else what the fires round it have warmed it to.
func heat_of(i: int) -> float:
	if burning.has(i):
		return AMBIENT + (OuterLoads.FLAME_T - AMBIENT) * (0.5 + 0.5 * burning[i].inten)
	return temp.get(i, AMBIENT)


## Below this (C) heat does nothing OuterLoads works out (glass cracks from 150 C, steel weakens from 400 C).
const HOT := 100.0

## Every piece hot enough to matter and its temperature (C): what OuterLoads works heat damage out from (its heat_from).
func heat_map() -> Dictionary:
	var d := {}
	for i in temp:
		if temp[i] > HOT:
			d[i] = temp[i]
	for i in burning:
		d[i] = heat_of(i)
	return d


## How deep each burning piece has charred (mm): for the strength its section keeps (OuterLoads' char_from).
func char_map() -> Dictionary:
	var d := {}
	for i in burning:
		d[i] = burning[i].char
	for i in embers:
		d[i] = char_mm(i)
	return d


## A flame's strength 0..1 (for OuterLoads' heat from it).
func intensity(i: int) -> float:
	return burning[i].inten if burning.has(i) else 0.0


## Sets piece i alight if it burns and isn't burnt out already. `start` is how big a flame it catches with (0..1):
## a lick from a neighbour starts small, a fireball's blast sets it going at once.
func ignite(i: int, start := 0.08) -> void:
	if not enabled or pw == null or i < 0 or i >= pw.pieces.size() or not pw.alive[i]:
		return
	if burning.has(i) or embers.has(i) or out.has(i):
		return
	var p := props(pw.pieces[i].mat)
	if p.is_empty():
		return
	if burning.size() >= MAX_BURNING:
		return
	var s: Vector3 = pw.pieces[i].size
	burning[i] = {"char": 0.0, "half": minf(minf(s.x, s.y), s.z) * 500.0, "inten": clampf(start, 0.02, 1.0), "p": p,
		"flame": 0.0, "smoke": 0.0, "spark": 0.0}
	temp[i] = maxf(temp.get(i, AMBIENT), p.ignite_c)
	stats.ignited += 1
	stats.peak_burning = maxi(stats.peak_burning, burning.size())
	ignited_piece.emit(i)


## Sets alight whatever burns within r metres of `at`. Returns how many caught.
func ignite_at(at: Vector3, r := 1.5, start := 0.3) -> int:
	var n := 0
	for i in _burnable_near(at, r):
		var before := burning.size()
		ignite(i, start)
		n += burning.size() - before
	return n


## Sets alight everything that burns on the lowest storey of building `name` with its floor above min_y: the desks,
## chairs and partitions of an office floor (the --fire capture). Returns how many caught.
func ignite_storey(name: String, min_y: float) -> int:
	var base := 0
	for st in pw.structures:
		if st.name == name:
			break
		base += st.pieces.size()
	if base >= pw.pieces.size():
		return 0
	var floor_y := INF
	var burnable := PackedInt32Array()
	for i in range(base, base + pw.structures[pw.owner_of[base]].pieces.size()):
		var p := pw.pieces[i]
		if pw.interior[i] and not props(p.mat).is_empty() and p.pos.y > min_y:
			burnable.append(i)
			floor_y = minf(floor_y, p.pos.y - p.size.y / 2)
	var n := 0
	for i in burnable:
		if pw.pieces[i].pos.y - pw.pieces[i].size.y / 2 < floor_y + 1.5:
			var before := burning.size()
			ignite(i, 0.3)
			n += burning.size() - before
	return n


## What burns within r metres of `at`, standing or loose.
func _burnable_near(at: Vector3, r: float) -> PackedInt32Array:
	var found := PackedInt32Array()
	var seen := {}
	var a := Vector3i(((at - Vector3.ONE * r) / CELL).floor())
	var b := Vector3i(((at + Vector3.ONE * r) / CELL).floor())
	for x in range(a.x, b.x + 1):
		for y in range(a.y, b.y + 1):
			for z in range(a.z, b.z + 1):
				var c := Vector3i(x, y, z)
				if _still_cells.has(c):
					for i in _still_cells[c]:
						if seen.has(i) or not pw._still(i) or props(pw.pieces[i].mat).is_empty():
							continue
						seen[i] = true
						if _dist_to(i, pw.pieces[i].pos, at) < r:
							found.append(i)
				if _loose.has(c):
					for e in _loose[c]:
						if not seen.has(e[0]) and pw.alive[e[0]] and (e[1] as Vector3).distance_to(at) < r + pw.pieces[e[0]].size.length() * 0.5:
							seen[e[0]] = true
							found.append(e[0])
	return found


func _dist_to(i: int, centre: Vector3, at: Vector3) -> float:
	var q := (at - centre).abs() - pw.pieces[i].size * 0.5
	return Vector3(maxf(q.x, 0), maxf(q.y, 0), maxf(q.z, 0)).length()


## A charge's fireball at `at` (power 1 for an ordinary charge): a ball of flame that boils up and turns to dark smoke
## in about a second, flinging burning sparks, with a flash of orange light. Whatever burns close to it is set alight
## by the heat (fabric and thin timber most readily); further out it is only warmed.
func fireball(at: Vector3, power := 1.0) -> void:
	if not enabled or fireballs <= 0.0:
		return
	power *= fireballs
	stats.fireballs += 1
	_draw_fireball(at, power)
	if pw != null:
		_refresh_loose()
		_heat_round(at, power)


## Charges going off together ([[position, power], ...]): each one's heat sets alight what burns close to it, and those
## close together (GROUP_RADIUS) share one fireball the size of their sum, so a ring of charges round a column reads
## as one ball of flame and a hundred charges don't empty the particle pools.
const GROUP_RADIUS := 4.0

func charges(list: Array) -> void:
	if not enabled or fireballs <= 0.0 or list.is_empty():
		return
	if pw != null:
		_refresh_loose()
	var groups: Array = []    # [sum of positions weighted, total power, count]
	for c in list:
		var at: Vector3 = c[0]
		var power: float = c[1] * fireballs
		if pw != null:
			_heat_round(at, power)
		var joined := false
		for g in groups:
			if (g[0] / g[1]).distance_to(at) < GROUP_RADIUS:
				g[0] += at * power
				g[1] += power
				joined = true
				break
		if not joined:
			groups.append([at * power, power])
	for g in groups:
		stats.fireballs += 1
		_draw_fireball(g[0] / g[1], minf(sqrt(g[1]) * 1.15, 3.0))


## A fireball's heat at `at`: what burns close catches (fabric and thin timber most readily), what is further out is
## only warmed.
func _heat_round(at: Vector3, power: float) -> void:
	var r := 3.2 * sqrt(power)
	for i in _burnable_near(at, r):
		var d := _dist_to(i, pw.transform_of(i).origin, at)
		var p := props(pw.pieces[i].mat)
		var thin := minf(minf(pw.pieces[i].size.x, pw.pieces[i].size.y), pw.pieces[i].size.z)
		# Radiant heat falls off with distance; thin things and low ignition temperatures catch first.
		var chance := (1.0 - d / r) * clampf(300.0 / p.ignite_c, 0.6, 1.4) * (1.3 if thin < 0.06 else (0.95 if thin < 0.2 else 0.7))
		if rng.randf() < chance:
			ignite(i, 0.25 + 0.5 * (1.0 - d / r))
		else:
			temp[i] = maxf(temp.get(i, AMBIENT), lerpf(AMBIENT, p.ignite_c * 0.9, 1.0 - d / r))


## Sparks from an electric arc at `at` (n of them): a small chance to set fabric or thin timber touching it alight.
func spark(at: Vector3, n: int) -> void:
	if not enabled or pw == null:
		return
	for i in _burnable_near(at, 0.9):
		var thin := minf(minf(pw.pieces[i].size.x, pw.pieces[i].size.y), pw.pieces[i].size.z)
		var chance := n / 400.0 * (2.5 if pw.pieces[i].mat == "fabric" else (1.0 if thin < 0.1 else 0.25))
		if rng.randf() < chance:
			ignite(i, 0.05)
			stats.sparks_caught += 1


# --- Burning and spreading ------------------------------------------------------------------------------------------

var _clock := 0.0

func _physics_process(dt: float) -> void:
	if pw == null or not is_instance_valid(pw):
		return
	_clock += dt
	if _clock < STEP_EVERY:
		return
	var step := _clock
	_clock = 0.0
	if busy():
		step_fire(step)


## Anything still burning, glowing or cooling (OuterLoads steps the heat while this is true).
func busy() -> bool:
	return not burning.is_empty() or not embers.is_empty() or not temp.is_empty()


## One step of the fire, `step` seconds of play (the tests call it directly).
func step_fire(step: float) -> void:
	if pw == null or not is_instance_valid(pw):
		return
	var t0 := Time.get_ticks_usec()
	var fs := step * FIRE_TIME * speed * (loads.fire_speed if loads else 1.0)
	_loose_clock += step
	if _loose_clock >= LOOSE_EVERY:
		_refresh_loose()
	_heat_air()
	var target := {}
	_gas_standing(target)
	_gas_loose(target)
	_warm(target, fs)
	for i in burning.keys():
		_burn(i, fs)
	for i in embers.keys():
		_glow(i, fs)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	stats.ms += ms
	stats.ms_peak = maxf(stats.ms_peak, ms)


## The heat over every fire, into the air grid: most into its own cell and the cells straight above (its plume), some
## to the sides, a little below.
func _heat_air() -> void:
	air.clear()
	_where.clear()
	for i in burning.keys():
		if not pw.alive[i]:
			continue
		var xf := pw.transform_of(i)
		_where[i] = xf.origin
		var b: Dictionary = burning[i]
		# A long piece burns along its length: its heat goes into every cell it lies across.
		var cells := {}
		for at in _along(i, xf):
			cells[Vector3i((at / CELL).floor())] = true
		var q := _heat_power(i, b) / sqrt(float(cells.size()))
		for c in cells:
			_add_air(c, q)
			# Calibrated to the radiant fall-off the heat used to be worked out by (gas at a box's distance d, flame
			# temperature times exp(-d / 1.1 m)): a cell over, about 0.75 m between the faces, is near 470 C under a
			# full flame of a square metre; straight above, in the plume and the hot layer under a ceiling, hotter.
			_add_air(c + Vector3i(0, 1, 0), q * 0.8)
			_add_air(c + Vector3i(0, 2, 0), q * 0.45)
			_add_air(c + Vector3i(0, 3, 0), q * 0.2)
			for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
				_add_air(c + d, q * 0.25 * spread)
				_add_air(c + d + Vector3i(0, 1, 0), q * 0.3 * spread)
			_add_air(c + Vector3i(0, -1, 0), q * 0.1)


## A flame's heat: its strength, its material's heat release, and the burning surface (square metres, capped so one
## long beam doesn't heat the whole street).
func _heat_power(i: int, b: Dictionary) -> float:
	var s: Vector3 = pw.pieces[i].size
	var area := clampf(2.0 * (s.x * s.y + s.y * s.z + s.x * s.z), 0.1, 6.0)
	return b.inten * (b.p.hrr / 250.0) * sqrt(area)


## Points spread through piece i (placed as xf), about a cell apart along each of its sides, at most three a side:
## where it lies, for the air grid.
func _along(i: int, xf: Transform3D) -> Array:
	var s: Vector3 = pw.pieces[i].size
	var n := Vector3i(clampi(ceili(s.x / CELL), 1, 3), clampi(ceili(s.y / CELL), 1, 3), clampi(ceili(s.z / CELL), 1, 3))
	if n == Vector3i.ONE:
		return [xf.origin]
	var pts: Array = []
	for x in n.x:
		for y in n.y:
			for z in n.z:
				var f := Vector3((x + 0.5) / n.x, (y + 0.5) / n.y, (z + 0.5) / n.z) - Vector3(0.5, 0.5, 0.5)
				pts.append(xf * (f * s))
	return pts


func _add_air(c: Vector3i, q: float) -> void:
	air[c] = air.get(c, 0.0) + q


## The gas temperature (C) in a cell of the air grid holding `q` of heat: hotter with more fire, levelling off at a
## flame's temperature.
static func gas_temp(q: float) -> float:
	return AMBIENT + (OuterLoads.FLAME_T - AMBIENT) * (1.0 - exp(-q * 0.8))


## Where every loose piece that burns lies now (fallen, flung, settled in the rubble), by cell. Loose pieces aren't in
## OuterLoads' grid of pieces as built, so this is how a fire finds them.
func _refresh_loose() -> void:
	_loose_clock = 0.0
	_loose.clear()
	for i in flammable:
		if not pw.alive[i] or burning.has(i) or out.has(i) or embers.has(i):
			continue
		if not (pw.moving[i] or pw.hardened[i] or pw.cluster_of[i] >= 0):
			continue
		var xf := pw.transform_of(i)
		var cells := {}
		for at in _along(i, xf):
			cells[Vector3i((at / CELL).floor())] = at
		for c in cells:
			if not _loose.has(c):
				_loose[c] = []
			_loose[c].append([i, cells[c]])


## The gas round each standing piece near a fire (into `target`, the hottest cell of the air grid its box lies
## across). One look per hot cell at what was built there, so the cost goes with the size of the fire, not with how
## many pieces stand near it.
const WARM_FROM := 50.0     # C: cooler air than this warms nothing worth following

func _gas_standing(target: Dictionary) -> void:
	for c in air:
		if not _still_cells.has(c):
			continue
		var g := gas_temp(air[c])
		if g < WARM_FROM:
			continue
		for j in _still_cells[c]:
			if g > target.get(j, AMBIENT) and not burning.has(j) and pw._still(j):
				target[j] = g


## The hot air round each loose piece that burns (into `target`): the hottest cell of the air grid it lies across.
func _gas_loose(target: Dictionary) -> void:
	for c in air:
		if not _loose.has(c):
			continue
		var g := gas_temp(air[c])
		for e in _loose[c]:
			var i: int = e[0]
			if burning.has(i) or not pw.alive[i]:
				continue
			if g > target.get(i, AMBIENT) and g >= WARM_FROM:
				target[i] = g


## Every piece near a fire warms toward the gas round it at its material's pace (thin steel in minutes, glass in a
## minute, a concrete member barely in the length of a fire), cools again once the fire has moved on, and what burns
## catches at its ignition temperature.
func _warm(target: Dictionary, fs: float) -> void:
	for j in target:
		if not temp.has(j):
			temp[j] = AMBIENT
	for j in temp.keys():
		if burning.has(j):
			continue
		if not pw.alive[j]:
			temp.erase(j)
			continue
		var mat := pw.pieces[j].mat
		var tau: float = OuterLoads.HEAT_TAU.get(mat, OuterLoads.HEAT_TAU.get(Structure.family(mat), 3000.0))
		var g: float = target.get(j, AMBIENT)
		var t: float = temp[j]
		t += (g - t) * (1.0 - exp(-fs / tau))
		if t < AMBIENT + 5.0 and not target.has(j):
			temp.erase(j)
			continue
		temp[j] = t
		if embers.has(j) or out.has(j):
			continue
		var p := props(mat)
		if not p.is_empty() and t >= p.ignite_c:
			if not pw._still(j):
				stats.spread_loose += 1
			ignite(j)


## Piece i burns on for `fs` fire seconds: its flame grows toward full, held back as its fuel runs low; it chars from
## its faces (losing section, so strength) until it is charred nearly through, and then it is embers.
func _burn(i: int, fs: float) -> void:
	var b: Dictionary = burning[i]
	if not pw.alive[i]:
		burning.erase(i)
		return
	var left := 1.0 - minf(b.char / maxf(b.half, 1.0), 1.0)
	# The flame grows over the growth time (faster when the air round it is already hot), and dies down as the last
	# of the fuel goes.
	var room := clampf((left - BURNT) / 0.3, 0.0, 1.0)
	var boost := 1.0
	if _where.has(i):
		boost += clampf(air.get(Vector3i((_where[i] / CELL).floor()), 0.0) * 0.3, 0.0, 2.0)
	b.inten = minf(b.inten + fs / b.p.grow_s * boost, room) if b.inten < room else lerpf(b.inten, room, 0.5)
	b.char += b.p.char_mm_min * fs / 60.0 * (0.35 + 0.65 * b.inten)
	left = 1.0 - minf(b.char / maxf(b.half, 1.0), 1.0)
	# (The strength its char costs it, by the section left, is OuterLoads' to work out: it reads char_map.)
	pw.set_burn_look(i, clampf(0.3 + (1.0 - left) * 1.4, 0.0, 0.999), clampf(0.15 + 0.7 * (1.0 - left), 0.0, 1.0) * maxf(b.inten, 0.25))
	if left <= BURNT:
		_burn_through(i)


## Charred through: no more flame. What still stood gives way (it carries nothing now) and drops; what was loose
## keeps lying where it is, lighter by the timber that burned. Either way it glows as embers for a while.
func _burn_through(i: int) -> void:
	var p: Dictionary = burning[i].p
	burning.erase(i)
	temp.erase(i)
	stats.burnt_out += 1
	pw.damage[i] = maxf(pw.damage[i], 0.9)
	if pw._still(i):
		pw.free_piece(i, Vector3(rng.randf_range(-0.3, 0.3), -0.4, rng.randf_range(-0.3, 0.3)),
			Vector3(rng.randf_range(-0.5, 0.5), 0.0, rng.randf_range(-0.5, 0.5)))
	if pw.moving[i] and pw.alive[i]:
		# What burned away weighs nothing: charcoal is about a third of the timber it came from.
		var m: float = PhysicsServer3D.body_get_param(pw.bodies[i], PhysicsServer3D.BODY_PARAM_MASS)
		PhysicsServer3D.body_set_param(pw.bodies[i], PhysicsServer3D.BODY_PARAM_MASS, maxf(m * 0.35, 0.25))
	embers[i] = [p.ember_s, p.ember_s]
	burnt_out.emit(i)


## Embers glowing down: brighter at first, a deep red, then dull, then black charcoal, out.
func _glow(i: int, fs: float) -> void:
	var e: Array = embers[i]
	e[0] -= fs
	if not pw.alive[i] or e[0] <= 0.0:
		embers.erase(i)
		out[i] = true
		stats.out += 1
		if pw.alive[i]:
			pw.set_burn_look(i, 0.999, 0.0)
		return
	var k: float = e[0] / e[1]
	pw.set_burn_look(i, 0.999, 0.12 + 0.75 * k * k)


# --- How it looks ---------------------------------------------------------------------------------------------------

## Flames licking up off what burns; smoke rising in a column off each fire, sooty for fabric and shingle, grey-brown
## for timber; sparks lifting off on the hot air; embers that glow; a few lights that follow the biggest fires.
var flames: GPUParticles3D
var smoke: GPUParticles3D
var sparks: GPUParticles3D
var balls: GPUParticles3D
var lights: Array[OmniLight3D] = []
const LIGHTS := 6
var _light_at: Array = []       # [position, strength] per light, from the last step
var _flash: Array = []          # [OmniLight3D, age, energy]
const FLAMES_PER_FRAME := 160
const POOL := {"flames": 3200, "smoke": 900, "sparks": 1600, "balls": 480}
var emitted := {}


func setup(billow: Texture2D) -> void:
	rng.seed = 23
	flames = _system(POOL.flames, 0.95, _flame_process(), _billboard("res://shaders/flame.gdshader", Vector2(0.9, 1.5), billow))
	smoke = _system(POOL.smoke, 11.0, _smoke_process(), _smoke_mesh(billow))
	sparks = _system(POOL.sparks, 2.6, _spark_process(), _spark_mesh())
	balls = _system(POOL.balls, 1.5, _ball_process(), _billboard("res://shaders/fireball.gdshader", Vector2(2.4, 2.4), billow))
	for k in LIGHTS:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.52, 0.2)
		l.omni_range = 9.0
		l.omni_attenuation = 1.6
		l.light_energy = 0.0
		l.shadow_enabled = false
		l.light_volumetric_fog_energy = 0.0
		l.visible = false
		add_child(l)
		lights.append(l)
		_light_at.append([Vector3.ZERO, 0.0])


## Particle budget from the quality preset (as Fx.set_budget): the pools scale with it, never below a working floor.
func set_budget(n: int) -> void:
	var k := clampf(n / 8000.0, 0.35, 1.0)
	for name in POOL:
		var p: GPUParticles3D = get(name)
		if p:
			p.amount = maxi(int(POOL[name] * k), 96)


func _system(amount: int, life: float, pm: ParticleProcessMaterial, mesh: Mesh) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.emitting = false
	p.amount_ratio = 1.0
	p.process_material = pm
	p.draw_pass_1 = mesh
	p.visibility_aabb = AABB(Vector3(-200, -10, -200), Vector3(400, 140, 400))
	p.interpolate = true
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	add_child(p)
	return p


func _curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for pt in points:
		c.add_point(pt)
	var t := CurveTexture.new()
	t.curve = c
	return t


func _ramp(stops: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.set_color(0, stops[0][1])
	g.set_offset(0, stops[0][0])
	g.set_color(1, stops[-1][1])
	g.set_offset(1, stops[-1][0])
	for k in range(1, stops.size() - 1):
		g.add_point(stops[k][0], stops[k][1])
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


## A tongue of flame: rises fast on its own heat, wavers (turbulence), grows then shrinks away.
func _flame_process() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_preserve_color = true   # the colour each is emitted with carries its heat and seed
	pm.gravity = Vector3(0, 3.2, 0)
	pm.damping_min = 1.5
	pm.damping_max = 2.5
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	pm.scale_curve = _curve([Vector2(0, 0.35), Vector2(0.25, 1.0), Vector2(0.7, 0.8), Vector2(1, 0.15)])
	pm.color_ramp = _ramp([[0.0, Color(1, 1, 1, 1)], [1.0, Color(1, 1, 1, 1)]])
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.4
	pm.turbulence_noise_scale = 2.2
	pm.turbulence_noise_speed_random = 0.6
	pm.turbulence_influence_min = 0.08
	pm.turbulence_influence_max = 0.2
	return pm


## Smoke off a fire: rises (hot), slows as it cools, spreads wide, drifts on the breeze, thins away.
func _smoke_process() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_preserve_color = true   # the colour each is emitted with carries its heat and seed
	pm.gravity = Vector3(0.18, 1.1, 0.08)
	pm.damping_min = 0.5
	pm.damping_max = 0.9
	pm.scale_min = 0.8
	pm.scale_max = 1.3
	pm.scale_curve = _curve([Vector2(0, 0.35), Vector2(0.3, 1.0), Vector2(1, 2.6)])
	pm.color_ramp = _ramp([[0.0, Color(1, 1, 1, 0.0)], [0.06, Color(1, 1, 1, 0.75)], [0.5, Color(1, 1, 1, 0.45)], [1.0, Color(1, 1, 1, 0.0)]])
	pm.angle_min = 0
	pm.angle_max = 360
	pm.angular_velocity_min = -8
	pm.angular_velocity_max = 8
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.8
	pm.turbulence_noise_scale = 5.0
	pm.turbulence_influence_min = 0.03
	pm.turbulence_influence_max = 0.1
	return pm


func _smoke_mesh(billow: Texture2D) -> Mesh:
	var q := QuadMesh.new()
	q.size = Vector2(2.8, 2.8)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/dust.gdshader")
	m.set_shader_parameter("billow_tex", billow)
	m.set_shader_parameter("squash", 1.0)
	m.set_shader_parameter("core_shade", 0.45)
	q.material = m
	return q


## Sparks: small, hot, carried up on the fire's air, cooling from yellow to red to nothing; a fireball's fly out fast
## and fall in arcs. They land and wink out (collisions with the street and the rubble).
func _spark_process() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, -2.0, 0)
	pm.damping_min = 0.6
	pm.damping_max = 1.4
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	pm.scale_curve = _curve([Vector2(0, 1.0), Vector2(0.7, 0.8), Vector2(1, 0.0)])
	pm.color_ramp = _ramp([[0.0, Color(1.0, 0.85, 0.5)], [0.4, Color(1.0, 0.45, 0.12)], [1.0, Color(0.6, 0.1, 0.02)]])
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 2.0
	pm.turbulence_noise_scale = 1.5
	pm.turbulence_influence_min = 0.1
	pm.turbulence_influence_max = 0.3
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	return pm


func _spark_mesh() -> Mesh:
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(4.0, 3.0, 2.0)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	m.albedo_texture = t
	q.material = m
	return q


## A fireball's billows: thrown out by the blast, slowed fast by the air, then rising on their own heat.
func _ball_process() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_preserve_color = true   # the colour each is emitted with carries its heat and seed
	pm.gravity = Vector3(0, 4.5, 0)
	pm.damping_min = 7.0
	pm.damping_max = 11.0
	pm.scale_min = 0.8
	pm.scale_max = 1.3
	pm.scale_curve = _curve([Vector2(0, 0.25), Vector2(0.15, 0.9), Vector2(0.5, 1.4), Vector2(1, 2.1)])
	pm.color_ramp = _ramp([[0.0, Color(1, 1, 1, 1)], [1.0, Color(1, 1, 1, 1)]])
	pm.angle_min = 0
	pm.angle_max = 360
	pm.angular_velocity_min = -40
	pm.angular_velocity_max = 40
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.0
	pm.turbulence_noise_scale = 3.0
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.15
	return pm


func _billboard(shader: String, size: Vector2, billow: Texture2D) -> Mesh:
	var q := QuadMesh.new()
	q.size = size
	q.center_offset = Vector3(0, size.y * 0.3, 0) if size.y > size.x else Vector3.ZERO
	var m := ShaderMaterial.new()
	m.shader = load(shader)
	m.set_shader_parameter("billow_tex", billow)
	q.material = m
	return q


const FLAGS := GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_ROTATION_SCALE | GPUParticles3D.EMIT_FLAG_VELOCITY | GPUParticles3D.EMIT_FLAG_COLOR

func _emit(p: GPUParticles3D, at: Vector3, vel: Vector3, color: Color, scale := 1.0) -> void:
	emitted[p] = emitted.get(p, 0) + 1
	var b := Basis(Vector3.BACK, rng.randf() * TAU).scaled(Vector3.ONE * scale)
	p.emit_particle(Transform3D(b, at), vel, color, Color(), FLAGS)


func _draw_fireball(at: Vector3, power: float) -> void:
	if balls == null:
		return
	var r := 0.7 * sqrt(power)
	var throttle: float = fx.throttle if fx else 1.0
	for k in int((10 + 8 * power) * maxf(throttle, 0.5)):
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 1.0), rng.randf_range(-1, 1)).normalized()
		var sp := rng.randf_range(4.0, 9.0) * sqrt(power)
		# Each billow carries its own heat in its colour's red (1 hottest): the shader burns it from white-yellow
		# through orange to soot as it ages, the hottest last.
		var heat := rng.randf_range(0.7, 1.0)
		_emit(balls, at + dir * rng.randf() * r, dir * sp + Vector3(0, 1.5, 0), Color(heat, rng.randf(), 1.0), rng.randf_range(0.8, 1.5) * sqrt(power))
	for k in int(24 * power * throttle):
		var a := rng.randf() * TAU
		var up := rng.randf_range(0.2, 1.0)
		var sp := rng.randf_range(6.0, 16.0)
		_emit(sparks, at, Vector3(cos(a) * sp * (1.0 - up * 0.5), up * sp, sin(a) * sp * (1.0 - up * 0.5)), Color.WHITE, rng.randf_range(1.0, 2.2))
	# The smoke the fireball leaves: dark, rolling up after it.
	for k in int(5 * power):
		var g := rng.randf_range(0.08, 0.16)
		_emit(smoke, at + Vector3(rng.randf_range(-r, r), rng.randf_range(0.5, 1.5), rng.randf_range(-r, r)),
			Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(1.5, 3.0), rng.randf_range(-0.8, 0.8)), Color(g, g * 0.95, g * 0.9), 1.4 * sqrt(power))
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.55, 0.2)
	l.light_energy = 14.0 * sqrt(power)
	l.omni_range = 16.0 * sqrt(power)
	l.omni_attenuation = 1.3
	l.shadow_enabled = false
	l.light_volumetric_fog_energy = 1.5
	l.position = at + Vector3(0, 1.5, 0)
	add_child(l)
	_flash.append([l, 0.0, l.light_energy])


func _process(dt: float) -> void:
	for f in _flash.duplicate():
		f[1] += dt
		var l: OmniLight3D = f[0]
		# Hot for a moment, then dying with the fireball over about a second.
		l.light_energy = f[2] * exp(-f[1] * 3.2) * (0.85 + 0.15 * rng.randf())
		if f[1] > 1.4:
			l.queue_free()
			_flash.erase(f)
	if flames == null or pw == null or not is_instance_valid(pw) or (burning.is_empty() and embers.is_empty()):
		for l in lights:
			l.visible = false
		return
	_draw_fires(dt)
	_draw_lights(dt)


func _draw_fires(dt: float) -> void:
	var throttle: float = fx.throttle if fx else 1.0
	var budget := int(FLAMES_PER_FRAME * throttle)
	for i in burning.keys():
		if not pw.alive[i]:
			continue
		var b: Dictionary = burning[i]
		var xf := pw.transform_of(i)
		var s: Vector3 = pw.pieces[i].size
		var area := clampf(2.0 * (s.x * s.y + s.y * s.z + s.x * s.z), 0.05, 8.0)
		var hk: float = b.p.hrr / 250.0
		var big: float = clampf(sqrt(area) * 0.55, 0.45, 1.7) * (0.6 + 0.4 * b.inten)
		b.flame += dt * 14.0 * b.inten * hk * sqrt(area) * throttle
		while b.flame >= 1.0 and budget > 0:
			b.flame -= 1.0
			budget -= 1
			# Flames come off the top and the upper sides most (heat rises along the faces).
			var local := Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.1, 0.5), rng.randf_range(-0.5, 0.5)) * s
			var at := xf * local
			_emit(flames, at, Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.5, 1.5), rng.randf_range(-0.3, 0.3)),
				Color(b.inten, rng.randf(), 1.0), big * rng.randf_range(0.7, 1.3))
		b.flame = minf(b.flame, 3.0)
		b.smoke += dt * 1.1 * b.inten * sqrt(area) * hk * throttle
		if b.smoke >= 1.0:
			b.smoke -= 1.0
			var soot: float = b.p.smoke
			var g := lerpf(0.42, 0.07, soot) * rng.randf_range(0.85, 1.1)
			_emit(smoke, xf.origin + Vector3(0, s.y * 0.5 + 0.8, 0), Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(1.2, 2.4), rng.randf_range(-0.4, 0.4)),
				Color(g, g * 0.96, g * 0.9), clampf(0.7 + sqrt(area) * 0.35, 0.7, 2.0))
		b.spark += dt * 2.5 * b.inten * throttle
		if b.spark >= 1.0:
			b.spark -= 1.0
			_emit(sparks, xf.origin + Vector3(0, s.y * 0.5, 0), Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(1.0, 3.5), rng.randf_range(-0.6, 0.6)), Color.WHITE)
	# Embers give off a spark now and then, and a thin wisp of smoke.
	for i in embers.keys():
		if rng.randf() < dt * 0.6 * throttle and pw.alive[i]:
			var at := pw.transform_of(i).origin
			_emit(sparks, at, Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.8, 2.0), rng.randf_range(-0.3, 0.3)), Color.WHITE, 0.8)
			if rng.randf() < 0.3:
				var g := rng.randf_range(0.25, 0.35)
				_emit(smoke, at + Vector3(0, 0.3, 0), Vector3(0, 0.6, 0), Color(g, g, g * 0.95), 0.6)


## The lights follow the biggest fires (the hottest cells of the air grid, worked out each step), flickering.
func _draw_lights(_dt: float) -> void:
	if Engine.get_physics_frames() % 15 == 0:
		var cells: Array = []
		for c in air:
			cells.append([c, air[c]])
		cells.sort_custom(func(a, b): return a[1] > b[1])
		var taken: Array = []
		for k in LIGHTS:
			_light_at[k] = [Vector3.ZERO, 0.0]
		var n := 0
		for e in cells:
			if n >= LIGHTS:
				break
			var at := (Vector3(e[0]) + Vector3(0.5, 0.5, 0.5)) * CELL
			var near := false
			for t in taken:
				if (t as Vector3).distance_to(at) < 5.0:
					near = true
					break
			if near:
				continue
			taken.append(at)
			_light_at[n] = [at, e[1]]
			n += 1
	for k in LIGHTS:
		var l := lights[k]
		var q: float = _light_at[k][1]
		l.visible = q > 0.05
		if l.visible:
			l.position = _light_at[k][0]
			l.omni_range = clampf(5.0 + q * 2.5, 5.0, 14.0)
			l.light_energy = clampf(q, 0.0, 4.0) * (1.1 + 0.35 * sin(Time.get_ticks_msec() * 0.013 + k * 1.7) + 0.25 * rng.randf())


func _clear_fx() -> void:
	for f in _flash:
		f[0].queue_free()
	_flash.clear()
	for l in lights:
		l.visible = false
	for p in [flames, smoke, sparks, balls]:
		if p != null:
			p.restart()
			p.emitting = false
