class_name Ground
extends RefCounted
## The ground a map is built on: the layers of soil and rock under the street, where the water stands in them, and what
## that means for the buildings' foundations. Every map stands on one of a handful of sites, each a column of layers
## typical of somewhere real: rock just under the street; dense sand and gravel over rock; loose river sand; soft
## estuarine clay; old made ground (rubble fill) over stiff clay. From the layers come, by the usual textbook methods,
## how much a footing takes before the soil shears out from under it (Terzaghi, Meyerhof and Skempton's bearing
## capacity), how much a pile carries by friction down its shaft and by bearing at its toe (alpha method in clay, beta
## method in sand, end bearing and side friction in a rock socket), and how hard the earth and the water push on a
## basement wall (at-rest earth pressure). Then which foundation a building on that site gets: spread footings where the
## ground is strong near the surface, a raft, piles down to firm strata, large drilled caissons under a tower's columns,
## and under a basement a raft on rock or a raft on piles.
##
## The figures are typical values from public engineering references (presumptive bearing values in building codes,
## textbook soil parameters), not a design for any real site. Pressures are in kilopascals (kN/m2) and forces in kN in
## the working here; the game's loads are in tonnes, so the results are given in tonnes too (1 t = 9.81 kN).

const G := 9.81
const WATER := 9.81          # unit weight of water, kN/m3
const SURCHARGE := 10.0      # kPa on the street behind a basement wall (traffic, paving)

## The sites. Each: label, layers from the street down ({kind, to: depth of its bottom (m), gamma: unit weight kN/m3,
## phi: friction angle (degrees, sand, gravel and fill), cu: undrained strength at its top and cu1 at its bottom (kPa,
## clay), qb and fs: end bearing and side friction (kPa) a pile socketed into it takes (rock), e: stiffness (MPa)}),
## water: the depth (m) to the water table, weight: how often a seeded map gets it. Fill is old rubble and ash tipped
## to raise the ground: loose, uneven and with voids, so nothing is founded in it.
const SITES := {
	"bedrock": {"label": "Shallow bedrock", "water": 8.0, "weight": 1.0, "color": Color(0.55, 0.53, 0.5),
		"layers": [
			{"kind": "fill", "to": 0.8, "gamma": 18.0, "phi": 30.0, "e": 10.0, "name": "made ground"},
			{"kind": "weathered_rock", "to": 2.0, "gamma": 22.0, "qb": 3000.0, "fs": 150.0, "e": 300.0, "name": "weathered limestone"},
			{"kind": "rock", "to": 80.0, "gamma": 25.0, "qb": 10000.0, "fs": 600.0, "e": 5000.0, "name": "limestone"}]},
	"dense_sand": {"label": "Dense sand and gravel over rock", "water": 4.5, "weight": 1.3, "color": Color(0.72, 0.62, 0.45),
		"layers": [
			{"kind": "fill", "to": 0.6, "gamma": 18.0, "phi": 30.0, "e": 10.0, "name": "made ground"},
			{"kind": "sand", "to": 13.0, "gamma": 20.5, "phi": 38.0, "e": 80.0, "name": "dense sand and gravel"},
			{"kind": "rock", "to": 80.0, "gamma": 25.0, "qb": 8000.0, "fs": 450.0, "e": 3000.0, "name": "sandstone"}]},
	"loose_sand": {"label": "Loose river sand", "water": 1.8, "weight": 1.0, "color": Color(0.8, 0.7, 0.5),
		"layers": [
			{"kind": "fill", "to": 0.8, "gamma": 18.0, "phi": 30.0, "e": 8.0, "name": "made ground"},
			{"kind": "sand", "to": 9.0, "gamma": 18.0, "phi": 29.0, "e": 12.0, "name": "loose sand"},
			{"kind": "sand", "to": 24.0, "gamma": 20.0, "phi": 36.0, "e": 60.0, "name": "dense sand"},
			{"kind": "rock", "to": 80.0, "gamma": 25.0, "qb": 8000.0, "fs": 450.0, "e": 3000.0, "name": "sandstone"}]},
	"soft_clay": {"label": "Soft estuarine clay", "water": 1.0, "weight": 1.0, "color": Color(0.45, 0.47, 0.42),
		"layers": [
			{"kind": "fill", "to": 1.5, "gamma": 17.5, "phi": 28.0, "e": 8.0, "name": "made ground"},
			{"kind": "clay", "to": 16.0, "gamma": 16.5, "cu": 15.0, "cu1": 40.0, "e": 4.0, "name": "soft clay"},
			{"kind": "clay", "to": 32.0, "gamma": 19.5, "cu": 90.0, "cu1": 160.0, "e": 40.0, "name": "stiff clay"},
			{"kind": "rock", "to": 80.0, "gamma": 24.0, "qb": 6000.0, "fs": 350.0, "e": 2000.0, "name": "mudstone"}]},
	"fill": {"label": "Made ground over stiff clay", "water": 3.0, "weight": 1.0, "color": Color(0.5, 0.42, 0.36),
		"layers": [
			{"kind": "fill", "to": 4.0, "gamma": 17.0, "phi": 27.0, "e": 5.0, "name": "rubble fill"},
			{"kind": "clay", "to": 21.0, "gamma": 19.5, "cu": 75.0, "cu1": 150.0, "e": 35.0, "name": "stiff clay"},
			{"kind": "rock", "to": 80.0, "gamma": 24.0, "qb": 7000.0, "fs": 400.0, "e": 2500.0, "name": "mudstone"}]},
}
## The classic block's site: dense sand and gravel over rock, on which its buildings were always founded on spread
## footings (so the classic block stands and falls as it always has).
const CLASSIC := "dense_sand"


## The site a seeded map stands on, from a generator of its own (so the rest of the map is as it was).
static func pick(seed: int) -> String:
	if seed == 0:
		return CLASSIC
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, "ground"])
	var total := 0.0
	for k in SITES:
		total += float(SITES[k].weight)
	var r := rng.randf() * total
	for k in SITES:
		r -= float(SITES[k].weight)
		if r <= 0.0:
			return k
	return CLASSIC


static func site(name: String) -> Dictionary:
	return SITES.get(name, SITES[CLASSIC])


static func label(name: String) -> String:
	return str(site(name).label)


# --- The layers -------------------------------------------------------------------------------------------------------

## The layer at depth z (m below the street).
static func layer_at(name: String, z: float) -> Dictionary:
	var layers: Array = site(name).layers
	for l in layers:
		if z < float(l.to):
			return l
	return layers[-1]


## The depth (m) of the top of a layer.
static func top_of(name: String, layer: Dictionary) -> float:
	var top := 0.0
	for l in site(name).layers:
		if l == layer:
			return top
		top = float(l.to)
	return top


## The depth (m) to the first rock (weathered or sound), or INF.
static func rock_depth(name: String) -> float:
	var top := 0.0
	for l in site(name).layers:
		if str(l.kind).ends_with("rock"):
			return top
		top = float(l.to)
	return INF


## The depth (m) to sound rock (not weathered), or INF.
static func sound_rock_depth(name: String) -> float:
	var top := 0.0
	for l in site(name).layers:
		if l.kind == "rock":
			return top
		top = float(l.to)
	return INF


static func is_rock(l: Dictionary) -> bool:
	return str(l.kind).ends_with("rock")


## Total vertical stress (kPa) at depth z: the weight of the ground above.
static func sigma_v(name: String, z: float) -> float:
	var s := 0.0
	var top := 0.0
	for l in site(name).layers:
		var bottom: float = minf(float(l.to), z)
		if bottom > top:
			s += float(l.gamma) * (bottom - top)
		top = float(l.to)
		if top >= z:
			break
	return s


## Pore water pressure (kPa) at depth z.
static func u(name: String, z: float) -> float:
	return maxf(z - float(site(name).water), 0.0) * WATER


## Effective vertical stress (kPa) at depth z: what the grains carry, the ground's weight less the water's push.
static func sigma_eff(name: String, z: float) -> float:
	return maxf(sigma_v(name, z) - u(name, z), 0.0)


## Undrained strength (kPa) of a clay layer at depth z, growing from its top to its bottom.
static func cu_at(name: String, l: Dictionary, z: float) -> float:
	var top := top_of(name, l)
	var t := clampf((z - top) / maxf(float(l.to) - top, 0.01), 0.0, 1.0)
	return lerpf(float(l.cu), float(l.get("cu1", l.cu)), t)


# --- Spread footings --------------------------------------------------------------------------------------------------

## The ultimate bearing capacity (kPa) of a footing B by L (m, B the smaller) whose base is at depth d: the pressure
## under it at which the soil shears out from under its edges. Clay (undrained): Skempton, q = Nc sc dc cu + sigma_v.
## Sand, gravel, fill: Terzaghi and Meyerhof, q = sigma' Nq sq + 0.5 gamma' B N_gamma s_gamma, with the water's
## buoyancy where it stands near the base. Fill is unreliable (voids, rubble), so it keeps half. Rock: its strength
## as a bearing value, weathered rock far less.
static func bearing(name: String, d: float, b: float, l_: float) -> float:
	var bb := minf(b, l_)
	var ll := maxf(b, l_)
	var z := d + 0.05
	var l := layer_at(name, z)
	if is_rock(l):
		return float(l.qb) * (0.9 if l.kind == "rock" else 1.0)
	if l.kind == "clay":
		var cu := cu_at(name, l, z)
		var nc := 5.14 * (1.0 + 0.2 * bb / ll) * (1.0 + minf(0.2 * d / maxf(bb, 0.1), 0.5))
		return nc * cu + sigma_v(name, d)
	var phi := deg_to_rad(float(l.phi))
	var nq := exp(PI * tan(phi)) * pow(tan(PI / 4.0 + phi / 2.0), 2.0)
	var ng := 2.0 * (nq + 1.0) * tan(phi)
	var sq := 1.0 + bb / ll * tan(phi)
	var sg := 1.0 - 0.4 * bb / ll
	# Water within a footing width under the base takes part of the soil's weight off its grains.
	var w := float(site(name).water)
	var gam := float(l.gamma)
	if w < d + bb:
		var f := clampf((w - d) / maxf(bb, 0.1), 0.0, 1.0)
		gam = (gam - WATER) + f * WATER
	var q := sigma_eff(name, d) * nq * sq + 0.5 * gam * bb * ng * sg
	return q * (0.5 if l.kind == "fill" else 1.0)


## The same in tonnes per square metre.
static func bearing_t(name: String, d: float, b: float, l_: float) -> float:
	return bearing(name, d, b, l_) / G


## How far (m) a footing B wide settles under a pressure q (kPa) on the layer under it: elastic, q B (1 - nu2) / E,
## with the layer's stiffness. A few millimetres on rock, a few centimetres on loose sand, far more on soft clay.
static func settlement(name: String, d: float, b: float, q: float) -> float:
	var l := layer_at(name, d + 0.05)
	var e := float(l.e) * 1000.0
	return q * b * 0.85 / maxf(e, 1.0)


# --- Piles ----------------------------------------------------------------------------------------------------------

## The pile sizes: a bored concrete pile (round, drawn square of the same area), a caisson (a large drilled shaft), and
## the piles under a basement raft.
const PILE_D := 0.6
const CAISSON_D := 1.8
const RAFT_PILE := 0.5
## Concrete's working strength in a pile (kPa): a pile is never let crush (C30 concrete, about a quarter of its
## strength as the working load, the usual limit), though the structural check's own crushing applies as well.
const PILE_CONCRETE := 30000.0

## What a pile of side (or diameter) d carries, with its head at depth top and its toe at depth toe (m below the
## street): {shaft, base, ult, tension} in kN. Shaft friction is summed down its length a half metre at a time: in
## clay alpha cu (alpha 1 in soft clay, falling to 0.5 in stiff), in sand and fill beta sigma' (beta from the friction
## angle, capped at 120 kPa; fill counts for little and may even drag down on the pile, so it gives nothing), in rock
## the socket's own side friction. End bearing at the toe: 9 cu in clay, Nq sigma' in sand (capped as the textbooks
## cap it), the rock's own value in rock. In tension only the shaft holds, and less of it (0.7).
static func pile(name: String, d: float, top: float, toe: float, round := true) -> Dictionary:
	var per := PI * d if round else 4.0 * d
	var area := PI * d * d / 4.0 if round else d * d
	var shaft := 0.0
	var z := top
	const DZ := 0.5
	while z < toe - 0.001:
		var dz := minf(DZ, toe - z)
		var zm := z + dz / 2.0
		var l := layer_at(name, zm)
		var fs := 0.0
		match str(l.kind):
			"clay":
				var cu := cu_at(name, l, zm)
				var alpha := clampf(1.0 - 0.5 * (cu - 25.0) / 50.0, 0.5, 1.0)
				fs = alpha * cu
			"sand":
				var phi := deg_to_rad(float(l.phi))
				var beta := clampf((1.0 - sin(phi)) * tan(0.8 * phi) * 1.4, 0.2, 0.55)
				fs = minf(beta * sigma_eff(name, zm), 120.0)
			"fill":
				fs = 0.0
			_:
				fs = float(l.fs)
		shaft += fs * per * dz
		z += dz
	var lt := layer_at(name, toe)
	var qb := 0.0
	match str(lt.kind):
		"clay":
			qb = 9.0 * cu_at(name, lt, toe)
		"sand":
			var phi := float(lt.phi)
			var nq := lerpf(20.0, 60.0, clampf((phi - 28.0) / 12.0, 0.0, 1.0))
			qb = minf(nq * sigma_eff(name, toe), 4000.0 if phi < 33.0 else 11000.0)
		"fill":
			qb = 200.0
		_:
			qb = float(lt.qb)
	var base := qb * area
	return {"shaft": shaft, "base": base, "ult": shaft + base, "tension": 0.7 * shaft, "structural": PILE_CONCRETE * area}


## The same in tonnes.
static func pile_t(name: String, d: float, top: float, toe: float, round := true) -> Dictionary:
	var p := pile(name, d, top, toe, round)
	var out := {}
	for k in p:
		out[k] = float(p[k]) / G
	return out


## How deep (m below the street) a site's piles go: socketed a metre and a half into rock where it is in reach, else
## down into the firm layer far enough to carry by friction (loose sand: into the dense sand; soft clay: into the stiff
## clay under it; made ground: into the clay). heavy: a tower's piles, which go to rock where they can.
static func pile_toe(name: String, heavy := false) -> float:
	var rock := rock_depth(name)
	var sound := sound_rock_depth(name)
	match name:
		"bedrock":
			return sound + 1.5
		"dense_sand":
			return rock + 1.5
		"loose_sand":
			return rock + 1.5 if heavy else 17.0
		"soft_clay":
			return rock + 1.0 if heavy else 25.0
		"fill":
			return rock + 1.5 if heavy else 15.0
	return minf(rock + 1.5, 25.0)


# --- Basement walls ---------------------------------------------------------------------------------------------------

## The earth's at-rest pressure coefficient (K0) of a layer: 1 - sin(phi) in sand and fill (Jaky), about 0.65 in soft
## clay and 0.55 in stiff, and next to nothing in rock, which stands in its own cut.
static func k0(name: String, l: Dictionary, z: float) -> float:
	match str(l.kind):
		"clay":
			return 0.65 if cu_at(name, l, z) < 50.0 else 0.55
		"sand", "fill":
			return 1.0 - sin(deg_to_rad(float(l.phi)))
		"weathered_rock":
			return 0.12
	return 0.03


## The pressure (kPa) on a basement wall at depth z: the earth's at-rest pressure on its grains, the street's
## surcharge spread the same way, and the water's full pressure below the water table.
static func wall_pressure(name: String, z: float) -> float:
	var l := layer_at(name, z)
	var k := k0(name, l, z)
	return k * (sigma_eff(name, z) + SURCHARGE) + u(name, z)


# --- Which foundation ---------------------------------------------------------------------------------------------------

## The foundation a building of this many storeys gets on the site, as a structural engineer would choose it:
## "pads" (spread footings, strips under walls), "piles" (pile groups under pile caps), "caissons" (one large drilled
## shaft to rock under each column), "raft" (a basement's raft bearing on the ground itself) or "piled_raft" (a
## basement's raft carried on piles). tower: one of the tall towers.
static func choose(name: String, storeys: int, basement: int, tower := false) -> String:
	match name:
		"bedrock":
			return "raft" if basement > 0 else "pads"
		"dense_sand":
			if basement > 0:
				return "piled_raft" if (basement >= 2 or storeys >= 14) else "raft"
			if tower:
				return "caissons"
			return "piles" if storeys >= 12 else "pads"
		"loose_sand":
			if basement > 0:
				return "piled_raft"
			if tower:
				return "caissons"
			return "piles" if storeys >= 4 else "pads"
		"soft_clay":
			if basement > 0:
				return "piled_raft"
			return "piles" if storeys >= 3 or tower else "pads"
		"fill":
			if basement > 0:
				return "piled_raft"
			return "piles" if storeys >= 3 or tower else "pads"
	return "pads"


## Whether a foundation kind stands on piles (or caissons).
static func piled(kind: String) -> bool:
	return kind in ["piles", "caissons", "piled_raft"]
