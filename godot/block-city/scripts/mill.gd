class_name Mill
extends RefCounted
## A brick mill of five to seven storeys (variants.gd's "mill"): thick load-bearing brick walls all round, rows of tall
## windows under iron lintels, a stone band at every floor, a grid of iron columns inside under heavy timber beams both ways, a deck of thick planks
## on the beams (a cell over each column, so the column above stands straight over the one below), loading doors at
## street level, a stair tower against the back up to the eaves, and a slate roof pitched in courses
## over the top storey with the end walls stepping up as gables. The walls thin by a brick each step up, their outer face
## flush, so each storey's wall stands squarely on the one below.
##
## Built the way a real one is, so it stands and fails the way one does: the outer walls carry the beams' ends and their
## share of every floor; the columns carry the rest; take out a stretch of wall and the beams over it lose their bearing;
## take out the columns and the floors fold onto the ones below.

const H_MIN := 3.3
const H_MAX := 4.0
const J := 0.4               ## beam depth
const DK := 0.1              ## plank deck
const CW := 0.32             ## iron column
const TOWER_D := 3.2         ## stair tower's depth out from the back wall


static func build(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "mill", Members.pick_redundancy(rng, "mill"), "strips")
	var walls: String = Generator._pick(rng, ["brick", "brick", "brick_dark", "brick_buff"])
	var iron := Variants.mat("cast_iron", "steel")
	var timber := Variants.mat("oak", "wood")
	var lintel: String = Generator._pick(rng, [Variants.mat("marble", "sandstone"), "sandstone", "granite"])
	var slate := Variants.mat("slate", "roof_tile")
	var S := rng.randi_range(5, 7)
	var H := snappedf(rng.randf_range(H_MIN, H_MAX), 0.1)
	var P := H + J + DK
	var bx := Variants.bays(rng, lot.x, 3.2, 4.2, 3, 5, "even")
	var bz := Variants.bays(rng, lot.y - 0.4 - TOWER_D, 3.0, 4.0, 2, 3, "even")
	var xs := Variants.lines(bx)
	var zs := Variants.lines(bz)
	var W: float = xs[-1] - xs[0]
	var D: float = zs[-1] - zs[0]
	# The main block sits forward in the lot, the stair tower behind it.
	var oz := TOWER_D / 2
	var n := Buildings.chunks(detail)
	var thick := func(s: int) -> float: return snappedf(maxf(0.36, 0.6 - 0.06 * floorf(s * 4.0 / S)), 0.01)
	var inner_x: Array = xs.slice(1, xs.size() - 1)
	var inner_z: Array = zs.slice(1, zs.size() - 1)
	var tower_x0: float = xs[0] + 0.0 if rng.randf() < 0.5 else float(xs[-1]) - 4.0
	var tw := 4.0
	for s in S:
		var y0 := s * P
		var t: float = thick.call(s)
		var X := W / 2 - t
		var Z := D / 2 - t
		# Windows: one or two in each bay of each face, tall, under stone lintels.
		var per_bay := 2 if bx[0] >= 3.8 else 1
		var face_ops := func(ls: Array, a0: float, a1: float, front: bool) -> Array:
			var ops: Array = []
			for k in ls.size() - 1:
				var u0: float = maxf(float(ls[k]), a0)
				var u1: float = minf(float(ls[k + 1]), a1)
				var w := u1 - u0
				if s == 0 and front and k == (ls.size() - 1) / 2:
					ops.append([u0 + w / 2 - 1.2, u0 + w / 2 + 1.2, 0.0, minf(3.0, H - 0.4), "door"])
					continue
				var g := minf(1.1, (w - 0.6 * (per_bay + 1)) / per_bay)
				for q in per_bay:
					var c := u0 + (q + 0.5) * w / per_bay
					ops.append([c - g / 2, c + g / 2, 0.8 if s > 0 else 1.0, H - 0.45, "window"])
			return ops
		# Front and back walls the full width; side walls between them. Full storey height: the floor zone is inside.
		var front_ops: Array = face_ops.call(xs, -W / 2 + 0.3, W / 2 - 0.3, true)
		var back_ops: Array = face_ops.call(xs, -W / 2 + 0.3, W / 2 - 0.3, false)
		# Where the stair tower stands against the back wall, a doorway into it instead of windows.
		back_ops = back_ops.filter(func(o): return o[1] < tower_x0 + 0.2 or o[0] > tower_x0 + tw - 0.2)
		back_ops.append([tower_x0 + tw / 2 - 0.5, tower_x0 + tw / 2 + 0.5, 0.0, 2.2, "open"])
		# Iron lintels over the openings (a stone lintel alone cracks under five storeys of brick: real mills turned
		# relieving arches over theirs); the stone shows as a band at each floor.
		var lin: String = iron
		MoreBuildings.wall(b, walls, true, oz + D / 2 - t, -W / 2, W / 2, y0, P, t, front_ops, true, P / 4.0, 1.4, lin, 0x3b2f2a)
		MoreBuildings.wall(b, walls, true, oz - D / 2, -W / 2, W / 2, y0, P, t, back_ops, true, P / 4.0, 1.4, lin)
		for side in [-1.0, 1.0]:
			var plane := -W / 2 if side < 0 else W / 2 - t
			MoreBuildings.wall(b, walls, false, plane, oz - Z, oz + Z, y0, P, t, face_ops.call(zs.map(func(z): return z + oz), oz - Z + 0.3, oz + Z - 0.3, false), true, P / 4.0, 1.4, lin)
		if s > 0:
			# A length of band per bay (the back's left out where the stair tower stands against the wall).
			b.with_mat(lintel, func():
				for k in xs.size() - 1:
					var a0: float = xs[k]
					var a1: float = xs[k + 1]
					# Over the loading door the band is left out: the wall there is the short stretch over the iron beam.
					if not (s == 1 and k == (xs.size() - 1) / 2):
						Buildings.trim(b, "+z", oz + D / 2, a0, a1, y0 - 0.2, 0.2, 0.06)
					if a1 <= tower_x0 + 0.01 or a0 >= tower_x0 + tw - 0.01:
						Buildings.trim(b, "-z", oz - D / 2, a0, a1, y0 - 0.2, 0.2, 0.06)
					elif a0 < tower_x0 - 0.05:
						Buildings.trim(b, "-z", oz - D / 2, a0, tower_x0, y0 - 0.2, 0.2, 0.06)
					elif a1 > tower_x0 + tw + 0.05:
						Buildings.trim(b, "-z", oz - D / 2, tower_x0 + tw, a1, y0 - 0.2, 0.2, 0.06))
		# Iron columns inside, from the deck up to the deck over them, the beams framing into their sides.
		b.with_mat(iron, func():
			for x in inner_x:
				for z in inner_z:
					Buildings.column(b, x - CW / 2, y0, oz + z - CW / 2, CW, H + J, CW, 2 if s == 0 else 1), true)
		# Heavy timber beams both ways, wall face to column face to wall face, bearing on the walls and the column
		# heads; the plank deck over them.
		var top := y0 + H + J
		b.with_mat(timber, func():
			var stops := func(ls: Array, lo: float, hi: float) -> Array:
				var out: Array = [lo]
				for c in ls:
					out.append(float(c) - CW / 2)
					out.append(float(c) + CW / 2)
				out.append(hi)
				return out
			var sx: Array = stops.call(inner_x, -X, X)
			var sz: Array = stops.call(inner_z.map(func(z): return z + oz), oz - Z, oz + Z)
			for z in inner_z:
				for k in range(0, sx.size(), 2):
					Members.girder(b, true, sx[k], sx[k + 1], oz + z, top, J, 0.3, "bearing")
			for x in inner_x:
				for k in range(0, sz.size(), 2):
					Members.beam(b, false, sz[k], sz[k + 1], x, top, J * 0.85, 0.25, "bearing"), true)
		_deck(b, -X, X, oz - Z, oz + Z, inner_x, inner_z.map(func(z): return z + oz), top, n, timber)
		# The stair tower: three walls against the back wall, a little thinner, open inside (its stair is timber).
		var tt := maxf(0.3, t - 0.1)
		var z0 := oz - D / 2 - TOWER_D
		MoreBuildings.wall(b, walls, true, z0, tower_x0, tower_x0 + tw, y0, P, tt, [[tower_x0 + tw / 2 - 0.4, tower_x0 + tw / 2 + 0.4, 1.2, H - 0.3, "window"]], true, P / 4.0, 1.4, lintel)
		MoreBuildings.wall(b, walls, false, tower_x0, z0 + tt, oz - D / 2, y0, P, tt, [], true, P / 4.0, 1.4, lintel)
		MoreBuildings.wall(b, walls, false, tower_x0 + tw - tt, z0 + tt, oz - D / 2, y0, P, tt, [], true, P / 4.0, 1.4, lintel)
	var E := S * P
	# The stair tower stops at the eaves under a flat roof of boards on its three walls.
	var z0 := oz - D / 2 - TOWER_D
	var tz := oz - D / 2
	b.with_mat(timber, func(): Members.member(b, "deck", func():
		b.box("board", tower_x0, E, z0, tw / 2, 0.2, tz - z0)
		b.box("board", tower_x0 + tw / 2, E, z0, tw / 2, 0.2, tz - z0), "nailed"))
	# The slate roof over the main block, ridge along x, the end walls stepping up as gables.
	var half := D / 2
	var k := clampi(floori((half - 0.35) / 0.45), 6, 12)
	var rise := snappedf(rng.randf_range(2.0, 3.0), 0.1)
	var gt := 0.36
	var step := 0.0
	var old_origin := b.origin
	b.origin = old_origin + Vector3(0, 0, oz)
	step = MoreBuildings.roof_x(b, slate, -W / 2 + gt, W / 2 - gt, half, E, rise, k, 0.0, -1)
	MoreBuildings.gable_x(b, walls, -W / 2, gt, half, E, step, k)
	MoreBuildings.gable_x(b, walls, W / 2 - gt, gt, half, E, step, k)
	b.origin = old_origin
	var ridge := E + (k + 1) * step
	# Strip footings under the walls; pads under the columns.
	var t0: float = thick.call(0)
	Buildings.footing(b, -W / 2 - 0.2, oz - D / 2 - 0.2, W + 0.4, t0 + 0.4, 0.9)
	Buildings.footing(b, -W / 2 - 0.2, oz + D / 2 - t0 - 0.2, W + 0.4, t0 + 0.4, 0.9)
	for side in [-1.0, 1.0]:
		var x0 := -W / 2 - 0.2 if side < 0 else W / 2 - t0 - 0.2
		Buildings.footing(b, x0, oz - D / 2 + t0 + 0.2, t0 + 0.4, D - 2 * t0 - 0.4, 0.9)
	Buildings.footing(b, tower_x0 - 0.2, z0 - 0.2, tw + 0.4, 0.7, 0.8)
	for x in inner_x:
		for z in inner_z:
			Buildings.footing(b, x - CW / 2 - 0.45, oz + z - CW / 2 - 0.45, CW + 0.9, CW + 0.9)
	var floors: Array = []
	var shapes: Array = []
	for s in S:
		var t: float = thick.call(s)
		floors.append({"y0": s * P, "h": H, "ground": s == 0})
		shapes.append([Rect2(-W / 2 + t + 0.05, oz - D / 2 + t + 0.05, W - 2 * t - 0.1, D - 2 * t - 0.1)])
	var r0: Rect2 = shapes[-1][0]
	var stair := Rect2(r0.end.x - 3.4, r0.end.y - 2.6, 3.4, 2.6)
	Interiors.fit_out(b, {"kind": "shaped", "W": W, "D": D + TOWER_D, "wall": t0, "xs": inner_x, "zs": inner_z, "col": CW,
		"floors": floors, "beam": J, "core": Rect2(), "front": "+z", "shapes": shapes, "stair": stair})
	Buildings.fixtures(b, "pendant", 3.4, 0.6, 180)
	var NAMES := {"brick": "Red brick", "brick_buff": "Yellow brick", "brick_dark": "Dark brick"}
	return {"structure": b.finish(name, "%s mill" % NAMES[walls]), "size": Vector3(W, ridge + 0.5, D + TOWER_D),
		"drop_y": P + 1.6, "kind": "mill", "storeys": S, "basement": 0, "frame": "brick walls, iron columns, timber floors"}


## The plank deck between the walls' inner faces (x0..x1, z0..z1), its underside at y, cut so a cell lies over each
## column line and the beams under it (the column above stands on that cell), in n cells across each bay.
static func _deck(b: Structure.Builder, x0: float, x1: float, z0: float, z1: float, cx: Array, cz: Array, y: float, n: int, m: String) -> void:
	var cuts := func(ls: Array, lo: float, hi: float) -> Array:
		var out: Array = [lo, hi]
		var stops: Array = [lo]
		for c in ls:
			out.append(float(c) - CW / 2)
			out.append(float(c) + CW / 2)
			stops.append(float(c) - CW / 2)
			stops.append(float(c) + CW / 2)
		stops.append(hi)
		for k in range(0, stops.size(), 2):
			for q in range(1, n):
				out.append(float(stops[k]) + q * (float(stops[k + 1]) - float(stops[k])) / n)
		out.sort()
		var clean: Array = []
		for v in out:
			if clean.is_empty() or v - clean[-1] > 0.02:
				clean.append(v)
		return clean
	var ux: Array = cuts.call(cx, x0, x1)
	var uz: Array = cuts.call(cz, z0, z1)
	Members.member(b, "deck", func(): b.with_mat(m, func():
		for i in ux.size() - 1:
			for j in uz.size() - 1:
				b.box("board", ux[i], y, uz[j], ux[i + 1] - ux[i], DK, uz[j + 1] - uz[j]), true), "nailed")
