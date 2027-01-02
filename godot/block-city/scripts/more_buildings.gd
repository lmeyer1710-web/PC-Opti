class_name MoreBuildings
extends RefCounted
## The further kinds of building a seeded map can have (generator.gd picks among them and the older two): a terrace of
## brick row houses, a detached timber-frame house, a steel portal-frame factory clad in corrugated sheet with a brick
## chimney or a water tower beside it, an open-deck car park with ramps, and frame buildings on footprints that are
## not plain boxes (L, U and T shapes, and towers that step back as they rise).
##
## Each is built the way a real one is, so the structural check (solver.gd) treats it as it would the real thing:
## footings under every wall and column, walls and columns down to them, beams or joists under every floor, floors on
## those, and roofs on the walls. Every builder returns what generator.gd's own builders return: {"structure", "size"
## (the footprint and height, centred on the lot), "drop_y" (where the power line comes in), "kind", "storeys",
## "basement"}. The front faces +z.
##
## Roofs are pitched in steps (as the church's is): pieces are boxes, square to the world, so a slope is a run of
## courses each lapping the one below by LAP, the way slates and tiles lap. Each course is drawn solid from its bottom
## to its top, but stands for tiles or shingles on battens and rafters with the roof space under them, so it is given
## ROOF_DENSITY instead of the solid material's weight.

const LAP := 0.15             ## how far each roof course laps over the one below it (m)
## Tonnes per cubic metre of a stepped roof course, by covering: the covering, battens and rafters over the roof space
## (clay tiles about 0.12 t a square metre of roof, shingles about 0.07, over courses about 0.3 m deep).
const ROOF_DENSITY := {"roof_tile": 0.4, "shingle": 0.25, "slate": 0.38}
const LINTEL := 0.15          ## depth of a lintel over an opening
const HOUSE_PAINT := [0xe9e4d6, 0xb9c7c4, 0x8fa3b0, 0xd8c79a, 0x9aa88a, 0xc7a38a, 0x6f7f8c]
const DOOR_PAINT := [0x2f4f3e, 0x7a2b2b, 0x1f3a5f, 0x2b2b2b, 0x6b4a33, 0x3f6f6a]
const TRIM_WHITE := 0xf0ede4
const HOUSE_STAIR_DENSITY := 0.1   ## a timber stair drawn as solid steps: treads and strings round air
const TERRACE_EXTRA := 3.0    ## how far past its lot's width a terrace may run (m)


# ------------------------------------------------------------------ walls with openings

## A wall along x (along_x) or z: its thickness t from `plane` up, its length from u0 to u1, from y0 to y0 + h, of
## material m, built in courses about `course` high of pieces at most `run` long. Each opening is [a0, a1, sill, head,
## kind]: from a0 to a1 along the wall, from sill to head above y0. Over each opening a lintel (of lintel_mat, LINTEL
## deep) bears on the wall either side and carries the wall above; under a window a sill wall. A "window" gets glass,
## a "door" a timber leaf (painted door_paint), a "shutter" a closed roller shutter of corrugated sheet, and an "open"
## nothing. Pieces are load-bearing when bearing is true: the masonry is then one bearing-wall member (Members), and
## otherwise infill, which holds up none of the frame round it; each lintel is a beam of its own (in infill, infill too).
## Returns the pieces made.
static func wall(b: Structure.Builder, m: String, along_x: bool, plane: float, u0: float, u1: float, y0: float, h: float, t: float,
		openings := [], bearing := true, course := 0.9, run := 1.4, lintel_mat := "steel", door_paint := 0x6b4a33) -> Array:
	var first := b.pieces.size()
	var put := func(a: float, y: float, len: float, hh: float, kind := "block") -> Structure.Piece:
		if along_x:
			return b.box(kind, a, y, plane, len, hh, t)
		return b.box(kind, plane, y, a, t, hh, len)
	var ops := openings.duplicate()
	ops.sort_custom(func(p, q): return p[0] < q[0])
	# Piers between the openings, in courses.
	var piers: Array = []
	var at := u0
	for o in ops:
		piers.append([at, o[0]])
		at = o[1]
	piers.append([at, u1])
	var rows := maxi(1, roundi(h / course))
	Members.member(b, "bearing_wall" if bearing else "infill", func(): b.with_mat(m, func():
		for pr in piers:
			var len: float = pr[1] - pr[0]
			if len < 0.05:
				continue
			var cols := maxi(1, ceili(len / run - 0.01))
			for r in rows:
				for c in cols:
					put.call(pr[0] + c * len / cols, y0 + r * h / rows, len / cols, h / rows)
		for o in ops:
			var len: float = o[1] - o[0]
			var cols := maxi(1, ceili(len / run - 0.01))
			var sill: float = o[2]
			var top: float = o[3] + LINTEL
			if sill > 0.05:
				for c in cols:
					put.call(o[0] + c * len / cols, y0, len / cols, sill)
			if h - top > 0.05:
				var above_rows := maxi(1, roundi((h - top) / course))
				for r in above_rows:
					for c in cols:
						put.call(o[0] + c * len / cols, y0 + top + r * (h - top) / above_rows, len / cols, (h - top) / above_rows), bearing), "mortar")
	b.with_mat(lintel_mat, func():
		for o in ops:
			# In an infill panel the lintel is part of the infill: the frame holds it, it holds up none of the frame.
			Members.member(b, "beam" if bearing else "infill", func(): put.call(o[0], y0 + o[3], o[1] - o[0], LINTEL, "beam"), "" if bearing else "mortar"), bearing)
	for o in ops:
		var a0: float = o[0]
		var a1: float = o[1]
		var sill: float = o[2]
		var head: float = o[3]
		match o[4]:
			"window":
				b.with_mat("glass", func():
					if along_x:
						b.box("board", a0, y0 + sill, plane + (t - 0.08) / 2, a1 - a0, head - sill, 0.08)
					else:
						b.box("board", plane + (t - 0.08) / 2, y0 + sill, a0, 0.08, head - sill, a1 - a0))
			"door":
				b.with_mat("wood", func():
					var d: Structure.Piece
					if along_x:
						d = b.box("board", a0, y0 + sill, plane + (t - 0.05) / 2, a1 - a0, head - sill, 0.05)
					else:
						d = b.box("board", plane + (t - 0.05) / 2, y0 + sill, a0, 0.05, head - sill, a1 - a0)
					d.trim = true
					d.paint = door_paint)
			"shutter":
				b.with_mat("corrugated", func():
					var d: Structure.Piece
					if along_x:
						d = b.box("board", a0, y0 + sill, plane + (t - 0.08) / 2, a1 - a0, head - sill, 0.08)
					else:
						d = b.box("board", plane + (t - 0.08) / 2, y0 + sill, a0, 0.08, head - sill, a1 - a0)
					d.trim = true
					d.paint = 0x8c9196)
	return b.pieces.slice(first)


# ------------------------------------------------------------------ timber stud walls with openings

## A timber-framed wall one storey high, platform framed: a bottom plate, studs about STUD_GAP apart standing on it, a
## rim band on top as deep as the floor zone (the joists of the floor above butt into its inside face and bear on it),
## and painted weatherboard on the outside face, nailed to the studs. Along x (along_x) or z, its thickness t from
## `plane` up, from u0 to u1, from y0 to y0 + h, the floor zone the top `rim` of it; `out` says which face is outside
## (true: the face at plane + t). Openings as wall()'s: each gets a header over it (a beam of its own), short cripple
## studs above that, and under a window a sill plate on short studs; the cladding covers what is left. Studs, plates
## and rim are "stud" members (Members), the boarding "sheathing", all nailed. Returns the pieces made.
const STUD_GAP := 0.6
const STUD_W := 0.09          ## a stud's width along the wall (a doubled stud: every other real one)
const CLAD_T := 0.07          ## weatherboard on its sheathing
static func stud_wall(b: Structure.Builder, along_x: bool, plane: float, u0: float, u1: float, y0: float, h: float, t: float,
		rim: float, out: bool, openings := [], paint := -1, door_paint := 0x6b4a33) -> Array:
	var first := b.pieces.size()
	var frame_t := t - CLAD_T
	var fp := plane if out else plane + CLAD_T      # where the framing starts across the wall
	var cp := plane + frame_t if out else plane     # where the cladding starts
	var put := func(kind: String, a: float, y: float, len: float, hh: float, at: float, thick: float) -> Structure.Piece:
		if along_x:
			return b.box(kind, a, y, at, len, hh, thick)
		return b.box(kind, at, y, a, thick, hh, len)
	const PLATE := 0.05
	var ops := openings.duplicate()
	ops.sort_custom(func(p, q): return p[0] < q[0])
	var piers: Array = []
	var at := u0
	for o in ops:
		piers.append([at, o[0]])
		at = o[1]
	piers.append([at, u1])
	var stud_top := y0 + h - rim
	b.with_mat("wood", func():
		# Bottom plate under each pier (not across a door).
		for pr in piers:
			if pr[1] - pr[0] > 0.05:
				Members.member(b, "stud", func(): put.call("beam", pr[0], y0, pr[1] - pr[0], PLATE, fp, frame_t), "nailed")
		for o in ops:
			if o[2] > 0.05:
				Members.member(b, "stud", func(): put.call("beam", o[0], y0, o[1] - o[0], PLATE, fp, frame_t), "nailed")
		# Studs along each pier. Beside an opening the end stud is a jack stud, as high as the opening's head: the
		# header bears on it, and a short stud over the header's end carries on up to the rim. The next stud in is a
		# full-height king stud.
		for q in piers.size():
			var pr: Array = piers[q]
			var len: float = pr[1] - pr[0]
			if len < STUD_W:
				continue
			var n := maxi(2, ceili((len - STUD_W) / STUD_GAP) + 1) if len >= 2 * STUD_W else 1
			for k in n:
				var a: float = pr[0] + (0.0 if n == 1 else k * (len - STUD_W) / (n - 1))
				var head := INF
				if k == 0 and q > 0:
					head = ops[q - 1][3]
				if k == n - 1 and q < ops.size():
					head = minf(head, ops[q][3])
				if head == INF:
					Members.member(b, "stud", func(): put.call("post", a, y0 + PLATE, STUD_W, stud_top - y0 - PLATE, fp, frame_t), "nailed")
				else:
					Members.member(b, "stud", func(): put.call("post", a, y0 + PLATE, STUD_W, head - PLATE, fp, frame_t), "nailed")
					if stud_top - (y0 + head + LINTEL) > 0.05:
						Members.member(b, "stud", func(): put.call("post", a, y0 + head + LINTEL, STUD_W, stud_top - y0 - head - LINTEL, fp, frame_t), "nailed")
		for o in ops:
			var a0: float = o[0]
			var a1: float = o[1]
			var sill: float = o[2]
			var head: float = o[3]
			var len := a1 - a0
			# Header over the opening, bearing on the jack studs either side; cripples from it to the rim.
			var h0 := a0 - STUD_W if a0 - u0 >= STUD_W else a0
			var h1 := a1 + STUD_W if u1 - a1 >= STUD_W else a1
			Members.member(b, "beam", func(): put.call("beam", h0, y0 + head, h1 - h0, LINTEL, fp, frame_t), "bearing")
			var cr0 := y0 + head + LINTEL
			var cripples := maxi(1, ceili(len / STUD_GAP))
			if stud_top - cr0 > 0.05:
				for k in cripples + 1:
					var a := a0 + k * (len - STUD_W) / cripples
					Members.member(b, "stud", func(): put.call("post", a, cr0, STUD_W, stud_top - cr0, fp, frame_t), "nailed")
			# Under a window: short studs on the bottom plate and a sill plate on them.
			if sill > 0.05:
				if sill - 2 * PLATE > 0.05:
					for k in cripples + 1:
						var a := a0 + k * (len - STUD_W) / cripples
						Members.member(b, "stud", func(): put.call("post", a, y0 + PLATE, STUD_W, sill - 2 * PLATE, fp, frame_t), "nailed")
				Members.member(b, "stud", func(): put.call("beam", a0, y0 + sill - PLATE, len, PLATE, fp, frame_t), "nailed")
		# The rim band along the whole wall, as deep as the floor zone, in lengths of at most 1.2 m (two stud gaps), so
		# each stands on a stud or two of its own and the weight above spreads along the wall instead of all coming
		# down one stud.
		var rn := maxi(1, ceili((u1 - u0) / (2.0 * STUD_GAP)))
		for k in rn:
			var a := u0 + k * (u1 - u0) / rn
			Members.member(b, "stud", func(): put.call("beam", a, stud_top, (u1 - u0) / rn, rim, fp, frame_t), "nailed")
		# Weatherboard outside: over each pier the full height, over an opening above and below it.
		var boards: Array = []
		for pr in piers:
			var len: float = pr[1] - pr[0]
			if len < 0.05:
				continue
			var cols := maxi(1, ceili(len / 1.2 - 0.01))
			for c in cols:
				boards.append([pr[0] + c * len / cols, y0, len / cols, h])
		for o in ops:
			var len: float = o[1] - o[0]
			var top: float = o[3] + LINTEL
			if h - top > 0.05:
				boards.append([o[0], y0 + top, len, h - top])
			if o[2] > 0.05:
				boards.append([o[0], y0, len, o[2]])
		Members.member(b, "sheathing", func():
			for bd in boards:
				var p: Structure.Piece = put.call("block", bd[0], bd[1], bd[2], bd[3], cp, CLAD_T)
				if paint >= 0:
					p.paint = paint, "nailed"), true)
	# Glass and doors in the openings, in the middle of the framing (the glass stands on the sill plate).
	for o in ops:
		var a0: float = o[0]
		var a1: float = o[1]
		var sill: float = o[2]
		var head: float = o[3]
		match o[4]:
			"window":
				b.with_mat("glass", func(): put.call("board", a0, y0 + sill, a1 - a0, head - sill, fp + (frame_t - 0.06) / 2, 0.06))
			"door":
				b.with_mat("wood", func():
					var d: Structure.Piece = put.call("board", a0, y0 + sill, a1 - a0, head - sill, fp + (frame_t - 0.05) / 2, 0.05)
					d.trim = true
					d.paint = door_paint)
	return b.pieces.slice(first)


# ------------------------------------------------------------------ stepped roofs

## A pitched roof in courses with its ridge along x, over x0..x1, eaves at z = +-half (its front course starting
## `over` past the wall's face), from y = e up `rise` m in `k` courses each side and a ridge course. Each course laps
## the one below by LAP; the lowest rests on the wall heads and the top floor. Returns the course height.
static func roof_x(b: Structure.Builder, m: String, x0: float, x1: float, half: float, e: float, rise: float, k: int, over := 0.0, paint := -1) -> float:
	var run := (half - 0.35) / k
	var step := rise / (k + 1)
	b.with_mat(m, func():
		for j in k:
			var zf := half - (j + 1) * run - LAP
			var zb := half - j * run + (over if j == 0 else 0.0)
			for side in [1.0, -1.0]:
				var lo := minf(zf * side, zb * side)
				var p := b.box("block", x0, e + j * step, lo, x1 - x0, step, absf(zb - zf), ROOF_DENSITY.get(m, 0.35))
				if paint >= 0:
					p.paint = paint
		var c := half - k * run
		var r := b.box("block", x0, e + k * step, -c, x1 - x0, step, 2 * c, ROOF_DENSITY.get(m, 0.35))
		if paint >= 0:
			r.paint = paint)
	return step


## A gable (or party) wall that rises in steps under a roof_x roof: courses as high as the roof's, each as long as
## the roof is wide at that height, so the wall's top follows the slope and is flush with the courses beside it.
static func gable_x(b: Structure.Builder, m: String, x0: float, t: float, half: float, e: float, step: float, k: int, bearing := true) -> void:
	var run := (half - 0.35) / k
	Members.member(b, "bearing_wall" if bearing else "infill", func(): b.with_mat(m, func():
		for j in k + 1:
			var c := half - j * run
			var pieces := maxi(1, ceili(2 * c / 1.6))
			for q in pieces:
				b.box("block", x0, e + j * step, -c + q * 2 * c / pieces, t, step, 2 * c / pieces), bearing), "mortar")


# ------------------------------------------------------------------ terraced houses

## A terrace of two to four (mostly three) brick row houses, two or three storeys, each with its own front door. Brick party walls
## between the houses (and the end walls) run front to back and carry everything: timber joists span from party wall to
## party wall under every floor, boards on the joists, and the roof's courses rest on the walls. The party walls rise
## through the roof flush with its courses, with a chimney stack on each. The front and back walls are brick too, with
## windows and doors under steel lintels.
static func terrace(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "bearing_masonry", "normal", "strips")
	# A terrace may run a little past its lot's usual width (TERRACE_EXTRA): row houses are narrow, and three of them
	# side by side need more frontage than any one lot gives a single building.
	var hw := snappedf(rng.randf_range(5.6, 6.4), 0.1)
	var nh := clampi(floori((lot.x + TERRACE_EXTRA) / hw), 2, 4)
	var D := snappedf(rng.randf_range(8.8, minf(10.0, lot.y - 0.4)), 0.1)
	var W := nh * hw
	var N := rng.randi_range(2, 3)
	const H := 2.6            # clear height
	const J := 0.25           # joist depth (each joist stands for three real ones, 1.2 m apart instead of 0.4)
	const DK := 0.05          # floorboards
	const PW := 0.3           # party wall
	const FW := 0.3           # front and back walls
	var P := H + J + DK
	var E := N * P
	var walls: String = Generator._pick(rng, ["brick", "brick", "brick_buff", "brick_dark"])
	var roof_paint: int = Generator._pick(rng, [-1, -1, 0x7a4a3a, 0x5a5550])
	var dress: String = Generator._pick(rng, ["stone", "sandstone"])
	# Slate roofs on some rows in place of clay tiles, and sand-lime brick in place of some red (from a generator of
	# their own, so the seed's other choices stay as they were).
	var trng := Members.own_rng(rng, "terrace materials")
	var roof_m := "slate" if trng.randf() < 0.35 else "roof_tile"
	if walls == "brick" and trng.randf() < 0.25:
		walls = "calcium_silicate"
	if roof_m == "slate":
		roof_paint = -1
	var wx: Array = []
	for i in nh + 1:
		wx.append(-W / 2 + PW / 2 if i == 0 else (W / 2 - PW / 2 if i == nh else -W / 2 + i * hw))
	var houses: Array = []
	for h in nh:
		houses.append({"x0": float(wx[h]) + PW / 2, "x1": float(wx[h + 1]) - PW / 2})
	# Party and end walls, storey by storey, the full depth.
	for i in nh + 1:
		for s in N:
			wall(b, walls, false, float(wx[i]) - PW / 2, -D / 2, D / 2, s * P, P, PW, [], true, P / 3.0, 1.6)
	# Front and back walls of each house.
	for h in nh:
		var x0: float = houses[h].x0
		var x1: float = houses[h].x1
		var door: int = Generator._pick(rng, DOOR_PAINT)
		for s in N:
			var front: Array = []
			var back: Array = []
			if s == 0:
				front = [[x0 + 0.3, x0 + 1.2, 0.0, 2.2, "door"], [x0 + 2.2, x1 - 0.6, 0.85, 2.2, "window"]]
				back = [[x0 + 2.8, x1 - 0.8, 0.95, 2.2, "window"]]
			else:
				front = [[x0 + 0.7, x0 + 2.0, 0.9, 2.2, "window"], [x1 - 2.0, x1 - 0.7, 0.9, 2.2, "window"]]
				# Upstairs the back is the stair and the bathroom: a tall window lighting the stair, a small high one
				# over the bath.
				back = [[x0 + 0.6, x0 + 1.5, 1.0, 2.2, "window"], [x0 + 2.9, x0 + 3.7, 1.4, 2.1, "window"]]
			wall(b, walls, true, D / 2 - FW, x0, x1, s * P, P, FW, front, true, P / 3.0, 1.4, "steel", door)
			wall(b, walls, true, -D / 2, x0, x1, s * P, P, FW, back, true, P / 3.0, 1.4, "steel", door)
	# Joists from party wall to party wall under every floor (and the top ceiling), boards on them.
	for h in nh:
		var x0: float = houses[h].x0
		var x1: float = houses[h].x1
		for s in N:
			var y := s * P + H
			b.with_mat("wood", func():
				# Each joist bears on the party walls at its ends (built into them, as in a real terrace).
				var z := -D / 2 + FW + 0.35
				while z < D / 2 - FW - 0.4:
					var zz := z
					Members.member(b, "joist", func(): b.box("beam", x0, y, zz, x1 - x0, J, 0.15), "bearing")
					z += 1.2
				# The floorboards: one deck, nailed to the joists.
				var nx := maxi(1, ceili((x1 - x0) / 2.2))
				var nz := 3
				Members.member(b, "deck", func():
					for i in nx:
						for j in nz:
							b.box("board", x0 + i * (x1 - x0) / nx, y + J, -D / 2 + FW + j * (D - 2 * FW) / nz, (x1 - x0) / nx, DK, (D - 2 * FW) / nz), "nailed"), true)
	# The roof: a course over each house between its party walls, the walls stepping up beside them; a gutter.
	var k := clampi(floori((D / 2 - 0.35) / 0.45), 6, 11)
	var rise := snappedf(rng.randf_range(2.4, 3.1), 0.1)
	var step := 0.0
	for h in nh:
		step = roof_x(b, roof_m, houses[h].x0, houses[h].x1, D / 2, E, rise, k, 0.0, roof_paint)
	for i in nh + 1:
		gable_x(b, walls, float(wx[i]) - PW / 2, PW, D / 2, E, step, k)
	var ridge := E + (k + 1) * step
	var ridge_c := D / 2 - k * ((D / 2 - 0.35) / k)
	# A chimney stack on each party wall (and on the end walls of some), on the ridge, with two clay pots.
	for i in nh + 1:
		if (i == 0 or i == nh) and rng.randf() < 0.5:
			continue
		var cx: float = wx[i]
		var sx := 0.9 if (i > 0 and i < nh) else 0.6
		var x0 := cx - sx / 2
		if i == 0:
			x0 = -W / 2
		elif i == nh:
			x0 = W / 2 - sx
		var cz := minf(0.45, ridge_c)
		Members.member(b, "bearing_wall", func(): b.with_mat(walls, func():
			b.box("block", x0, ridge, -cz, sx, 0.5, 2 * cz)
			b.box("block", x0, ridge + 0.5, -cz, sx, 0.5, 2 * cz), true), "mortar")
		b.with_mat(dress, func(): b.box("board", x0 - 0.05, ridge + 1.0, -cz - 0.05, sx + 0.1, 0.1, 2 * cz + 0.1))
		b.with_mat("roof_tile", func():
			for q in [0.27, 0.62]:
				var pot := b.box("post", x0 + sx * q - 0.09, ridge + 1.1, -0.09, 0.18, 0.4, 0.18)
				pot.paint = 0xa0563a)
	# Gutters along the eaves (painted cast iron, held by the wall heads), stone sills, footings.
	b.with_mat("steel", func():
		for h in nh:
			for z in [D / 2, -D / 2 - 0.12]:
				var g := b.box("board", houses[h].x0, E - 0.14, z, houses[h].x1 - houses[h].x0, 0.12, 0.12)
				g.trim = true
				g.paint = 0x262626)
	b.with_mat(dress, func():
		for h in nh:
			var x0: float = houses[h].x0
			var x1: float = houses[h].x1
			Buildings.trim(b, "+z", D / 2, x0 + 2.2 - 0.05, x1 - 0.6 + 0.05, 0.85 - 0.08, 0.08, 0.06)
			for s in range(1, N):
				for g in [[x0 + 0.7, x0 + 2.0], [x1 - 2.0, x1 - 0.7]]:
					Buildings.trim(b, "+z", D / 2, g[0] - 0.05, g[1] + 0.05, s * P + 0.9 - 0.08, 0.08, 0.06))
	for i in nh + 1:
		Buildings.footing(b, float(wx[i]) - 0.4, -D / 2 - 0.1, 0.8, D + 0.2, 0.7)
	for h in nh:
		for z in [D / 2 - FW - 0.15, -D / 2 - 0.15]:
			Buildings.footing(b, houses[h].x0 + 0.4, z, houses[h].x1 - houses[h].x0 - 0.8, 0.6, 0.6)
	var floors: Array = []
	for s in N:
		floors.append({"y0": s * P, "h": H, "ground": s == 0})
	Interiors.fit_out(b, {"kind": "houses", "W": W, "D": D, "wall": FW, "xs": wx, "zs": [], "col": 0.0, "floors": floors,
		"beam": 0.0, "core": Rect2(), "front": "+z", "houses": houses, "stair_mat": "wood", "stair_density": HOUSE_STAIR_DENSITY})
	Buildings.fixtures(b, "pendant", 2.8, 0.45, 40 * nh)
	var NAMES := {"brick": "Red brick", "brick_buff": "Yellow brick", "brick_dark": "Dark brick", "calcium_silicate": "Sand-lime brick"}
	return {"structure": b.finish(name, "%s terrace of %d houses" % [NAMES[walls], nh]), "size": Vector3(W, ridge + 1.5, D),
		"drop_y": P + 1.6, "kind": "terrace", "storeys": N, "basement": 0, "frame": "brick party walls, timber floors"}


# ------------------------------------------------------------------ timber-frame house

## A detached house of two storeys on a timber frame: platform-framed stud walls (plates, studs, a rim band, headers
## over the openings) clad in painted weatherboard, load-bearing as a real one's are; a glulam girder across the middle
## of each floor on posts, joists from the rim of the front and back walls to that girder with a deck of boards on them
## (stud_wall, Members), all nailed, an asphalt-shingle roof with its ridge along the front, the gable
## ends framed and boarded up to it, a porch canopy over the door, and a brick chimney up the outside of one gable on
## its own footing (fixed to the wall: it stands on its own but leans on the house).
static func house(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "timber_frame", "normal", "strips")
	var W := snappedf(rng.randf_range(8.6, minf(11.0, lot.x - 2.2)), 0.1)
	var D := snappedf(rng.randf_range(8.0, minf(9.4, lot.y - 1.0)), 0.1)
	const N := 2
	const H := 2.5
	const J := 0.25
	const DK := 0.05
	const T := 0.16           # stud wall with its boarding
	var P := H + J + DK
	var E := N * P
	var paint: int = Generator._pick(rng, HOUSE_PAINT)
	var door: int = Generator._pick(rng, DOOR_PAINT)
	var Z := D / 2 - T
	var zb := -Z + 3.4        # the beam line: over the partition between the stair and the rooms at the front
	var X := W / 2 - T
	# Posts under the beam about every 2.6 m, and the beam in lengths from support to support.
	var np := maxi(2, ceili(2 * X / 2.6) - 1)
	var posts: Array = []
	for q in np:
		posts.append(-X + (q + 1) * 2 * X / (np + 1))
	for s in N:
		var y0 := s * P
		var front: Array
		var back: Array
		var side: Array
		if s == 0:
			front = [[-X + 0.25, -X + 1.15, 0.0, 2.15, "door"], [-X + 2.0, -X + 3.6, 0.85, 2.15, "window"], [X - 2.4, X - 0.8, 0.85, 2.15, "window"]]
			back = [[-X + 3.0, -X + 4.4, 0.95, 2.15, "window"], [X - 2.0, X - 0.9, 0.0, 2.15, "door"]]
			side = [[-0.6, 0.6, 0.9, 2.15, "window"]]
		else:
			front = [[-X + 0.8, -X + 2.0, 0.9, 2.15, "window"], [-X + 4.0, -X + 5.2, 0.9, 2.15, "window"], [X - 2.0, X - 0.8, 0.9, 2.15, "window"]]
			back = [[-X + 3.0, -X + 3.8, 1.3, 2.05, "window"], [X - 1.8, X - 0.8, 0.9, 2.15, "window"]]
			side = [[-0.5, 0.5, 0.9, 2.15, "window"]]
		stud_wall(b, true, D / 2 - T, -W / 2, W / 2, y0, P, T, J + DK, true, front, paint, door)
		stud_wall(b, true, -D / 2, -W / 2, W / 2, y0, P, T, J + DK, false, back, paint, door)
		for x in [-W / 2, W / 2 - T]:
			stud_wall(b, false, x, -Z, Z, y0, P, T, J + DK, x > 0.0, side, paint, door)
		# The beam across the middle, on posts, and the joists either side of it, boards on top.
		b.with_mat("wood", func():
			for px in posts:
				Members.column(b, px - 0.08, y0, zb - 0.08, 0.16, H, 0.16, 1)
			# The glulam beam, in lengths from support to support, each a girder on its posts (nailed and bolted
			# plates: a timber connection).
			var stops: Array = [-X] + posts + [X]
			for q in stops.size() - 1:
				Members.girder(b, true, stops[q], stops[q + 1], zb, y0 + H + J, J, 0.24, "nailed")
			# Joists hung from the rim of the front and back walls and from the beam, bearing on both.
			var x := -X + 0.4
			while x < X - 0.5:
				Members.joists(b, false, -Z, zb - 0.12, x, x + 0.15, 1, y0 + H + J, J, 0.15)
				Members.joists(b, false, zb + 0.12, Z, x, x + 0.15, 1, y0 + H + J, J, 0.15)
				x += 1.2
			var nx := maxi(2, ceili(2 * X / 2.4))
			Members.member(b, "deck", func():
				for i in nx:
					for zz in [[-Z, zb], [zb, 0.5 * (zb + Z)], [0.5 * (zb + Z), Z]]:
						b.box("board", -X + i * 2 * X / nx, y0 + H + J, zz[0], 2 * X / nx, DK, zz[1] - zz[0]), "nailed"), true)
	# Roof: shingle courses from the front and back walls up to the ridge, gables framed and boarded to it.
	var k := clampi(floori((D / 2 - 0.35) / 0.42), 7, 11)
	var rise := snappedf(rng.randf_range(2.6, 3.4), 0.1)
	# Wall plates on the front and back walls: the roof stands on them, clear of the attic floor (which carries only
	# itself), as rafters bear on the wall plates of a real house.
	const PLATE := 0.1
	b.with_mat("wood", func():
		for z in [D / 2 - T, -D / 2]:
			Members.member(b, "stud", func(): b.box("beam", -W / 2, E, z, W, PLATE, T), "nailed"), true)
	var step := roof_x(b, "shingle", -W / 2, W / 2, D / 2, E + PLATE, rise, k, 0.25, Generator._pick(rng, [-1, 0x4a3b33, 0x3b4148, 0x5a4636]))
	_house_gables(b, W, D, T, E, E + PLATE, step, k, paint)
	var ridge := E + PLATE + (k + 1) * step
	# A porch canopy over the front door on two brackets (trim on the front wall), painted white.
	b.with_mat("wood", func():
		var c := Buildings.trim(b, "+z", D / 2, -X + 0.05, -X + 1.6, 2.35, 0.12, 1.1)
		c.paint = TRIM_WHITE
		for x in [-W / 2, W / 2 - 0.1]:
			Buildings.trim(b, "+z", D / 2, x, x + 0.1, 0.0, E, 0.03).paint = TRIM_WHITE)
	# The chimney: brick, up the outside of the right gable on its own footing, through the eaves to above the ridge.
	var cw := 1.2
	var top := ridge + 0.9
	var chim_x := W / 2 + 0.02
	b.with_mat(Generator._pick(rng, ["brick", "brick_dark"]), func():
		var y := 0.0
		var r := 0
		while y < top - 0.01:
			var hh := minf(0.9, top - y)
			var wide := 1.4 if y < 1.8 else cw
			var deep := 0.7 if y < 1.8 else 0.55
			b.box("block", chim_x, y, -wide / 2, deep, hh, wide)
			y += hh
			r += 1, true)
	b.with_mat("roof_tile", func():
		var pot := b.box("post", chim_x + 0.15, top, -0.1, 0.2, 0.45, 0.2)
		pot.paint = 0xa0563a)
	Buildings.footing(b, chim_x + 0.13, -0.85, 0.8, 1.7, 0.8)
	for z in [-D / 2 - 0.1, D / 2 - T - 0.2]:
		Buildings.footing(b, -W / 2 - 0.1, z, W + 0.2, 0.55, 0.6)
	for x in [-W / 2 - 0.1, W / 2 - T - 0.1]:
		Buildings.footing(b, x, -Z + 0.45, 0.4, 2 * Z - 0.9, 0.6)
	for px in posts:
		Buildings.footing(b, px - 0.35, zb - 0.35, 0.7, 0.7, 0.6)
	var floors: Array = []
	for s in N:
		floors.append({"y0": s * P, "h": H, "ground": s == 0})
	Interiors.fit_out(b, {"kind": "houses", "W": W, "D": D, "wall": T, "xs": [-X] + posts + [X], "zs": [], "col": 0.16, "floors": floors,
		"beam": 0.0, "core": Rect2(), "front": "+z", "houses": [{"x0": -X, "x1": X}], "stair_mat": "wood", "stair_density": HOUSE_STAIR_DENSITY})
	Buildings.fixtures(b, "pendant", 2.8, 0.45, 40)
	return {"structure": b.finish(name, "Timber-frame house"), "size": Vector3(W + 1.0, top + 0.5, D + 0.6),
		"drop_y": P + 1.4, "kind": "house", "storeys": N, "basement": 0, "frame": "timber frame"}


## The house's gable ends: boarded framing that steps up inside the roof's end courses, each step as high as a course
## and as wide as the roof is under it, standing on the side wall's head at E0 (the roof's courses start at E).
static func _house_gables(b: Structure.Builder, W: float, D: float, T: float, E0: float, E: float, step: float, k: int, paint: int) -> void:
	var run := (D / 2 - 0.35) / k
	var g0 := b.pieces.size()
	# Framed and boarded: studs under the roof's end courses (Members "stud", nailed).
	Members.member(b, "stud", func(): b.with_mat("wood", func():
		for x in [-W / 2, W / 2 - T]:
			for j in k:
				# In course j's height band the roof covers |z| from half - (j + 1) * run - LAP outwards: the gable
				# fills the roof space inside that, and carries the next course up on its top.
				var c := minf(D / 2 - T, D / 2 - (j + 1) * run - LAP) - 0.01
				if c < 0.3:
					continue
				var pieces := maxi(1, ceili(2 * c / 1.6))
				# The lowest course stands on the side wall's head, under the wall plates' height.
				var y := E + j * step if j > 0 else E0
				var hh := step if j > 0 else E + step - E0
				for q in pieces:
					b.box("block", x, y, -c + q * 2 * c / pieces, T, hh, 2 * c / pieces), true), "nailed")
	for p in b.pieces.slice(g0):
		p.paint = paint


# ------------------------------------------------------------------ steel portal-frame factory

## A factory shed on steel portal frames: a frame every bay, each two columns and a rafter stepping up to the ridge in
## lapping sections (stepped, like the roofs: the steps are a monitor roof's, glazed in their risers), with the gable
## ends framed by posts instead of a portal (as many real sheds are). Steel purlins sit on the rafters, one along each
## flat of the roof, each a bay long and centred on its frame, so it stands squarely on the rafter; the corrugated
## sheets lie the same way on the purlins. The walls: a precast dwarf wall with corrugated cladding above it and a band
## of glazing, fixed to the columns and the corner and gable posts; a roller shutter in one front bay. Inside: the
## office and toilet in a back corner and pallet racking (the warehouse's layout). Beside it, on its own footing, a
## brick chimney or a steel water tower.
static func factory(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var extra: String = "chimney" if rng.randf() < 0.55 else "water_tower"
	var side := 3.2 if extra == "water_tower" else 2.6     # room left on the lot for it
	# The shed is centred on the builder's origin, set left on the lot by half the room the chimney or tower takes, so
	# the whole stands centred on the lot.
	var b := Structure.Builder.new(at + Vector2(-side / 2, 0), id_base, detail)
	Members.design(b, "steel_portal", "normal", "pads")
	var nb := 3
	var bay := snappedf(rng.randf_range(4.0, 4.8), 0.1)
	while nb * bay > lot.x - side:
		bay -= 0.1
	var W := nb * bay
	var D := snappedf(rng.randf_range(10.0, minf(11.6, lot.y - 0.4)), 0.1)
	var Eh := snappedf(rng.randf_range(5.8, 7.2), 0.1)
	const C := 0.35           # frame column
	const CP := 0.25          # corner and gable posts
	const CL := 0.08          # cladding
	const RD := 0.4           # rafter step depth
	const DW := 1.2           # dwarf wall
	const PD := 0.18          # purlin depth
	var ns := 3               # rafter steps each side, counting the ridge
	var s_w := (D - 2 * CL) / (2 * ns)
	var fx: Array = []        # the portal frames' centre lines
	for i in nb:
		fx.append(-W / 2 + bay / 2 + i * bay)
	var zc := D / 2 - CL - C / 2   # the frame columns' centre lines front and back
	var clad: int = Generator._pick(rng, [-1, -1, 0x4f6b7a, 0x7a3b30, 0x5d6b4f, 0xb8b8b0])
	# Clad in single-skin corrugated sheet, or (from a generator of its own, so the seed's other choices stay as they
	# were) in insulated sandwich panels: lighter for their size, a factory-painted skin over a foam core that burns.
	var sheet := "sandwich_panel" if Members.own_rng(rng, "factory materials").randf() < 0.4 else "corrugated"
	var paint := func(p: Structure.Piece) -> void:
		if clad >= 0:
			p.paint = clad
	# The flats of the roof: [z0, z1, the rafter's top under it] from the front eaves to the back.
	var tops: Array = []
	for j in ns - 1:
		var z0 := D / 2 - CL - (j + 1) * s_w
		var z1 := D / 2 - CL - j * s_w
		tops.append([z0, z1, Eh + (j + 1) * RD])
		tops.append([-z1, -z0, Eh + (j + 1) * RD])
	var cr := D / 2 - CL - (ns - 1) * s_w
	tops.append([-cr, cr, Eh + ns * RD])
	# Frames: columns, and the rafter in lapping steps on top of them.
	b.with_mat("steel", func():
		for x in fx:
			for z in [zc, -zc]:
				Buildings.column(b, x - C / 2, 0, z - C / 2, C, Eh, C, 2)
			# The rafter: one girder from eaves to eaves, welded to the column heads (the haunched knee that makes a
			# portal a rigid frame).
			Members.member(b, "girder", func():
				for j in ns - 1:
					var zf := D / 2 - CL - (j + 1) * s_w - LAP
					var zbk := D / 2 - CL - j * s_w
					b.box("beam", x - 0.15, Eh + j * RD, zf, 0.3, RD, zbk - zf)
					b.box("beam", x - 0.15, Eh + j * RD, -zbk, 0.3, RD, zbk - zf)
				b.box("beam", x - 0.15, Eh + (ns - 1) * RD, -cr, 0.3, RD, 2 * cr), "welded")
		# The gable ends: a post at each corner and one under the ridge, inside the end cladding.
		for xe in [-W / 2 + CL, W / 2 - CL - CP]:
			for z in [D / 2 - CL - CP, -D / 2 + CL]:
				Buildings.column(b, xe, 0, z, CP, Eh, CP, 2)
			Buildings.column(b, xe, 0, -CP / 2, CP, Eh + ns * RD, CP, 2), true)
	# Purlins and sheets, one along each flat, a bay long and centred on each frame; glass in the risers between the
	# flats and a fascia across the eaves.
	for i in nb:
		var x0: float = float(fx[i]) - bay / 2
		for tp in tops:
			var z0: float = tp[0]
			var z1: float = tp[1]
			var y: float = tp[2]
			var zm := (z0 + z1) / 2
			# The end bays' purlins stop at the gable cladding, which the sheets lie over.
			var p0: float = x0 + (CL if i == 0 else 0.0)
			var p1: float = x0 + bay - (CL if i == nb - 1 else 0.0)
			b.with_mat("steel", func(): Members.member(b, "beam", func(): b.box("beam", p0, y, zm - 0.06, p1 - p0, PD, 0.12), "bolted"), true)
			b.with_mat(sheet, func():
				var e0 := -D / 2 - 0.2 if z0 < -(D / 2 - CL) + 0.01 else z0
				var e1 := D / 2 + 0.2 if z1 > D / 2 - CL - 0.01 else z1
				# Roof sheeting: screwed down to the purlins, it holds up nothing of the frame.
				Members.member(b, "sheathing", func(): paint.call(b.box("board", x0, y + PD, e0, bay, 0.06, e1 - e0))))
		b.with_mat("glass", func():
			for j in ns - 1:
				var y_lo := Eh + (j + 1) * RD + PD + 0.06
				var y_hi := Eh + (j + 2) * RD + PD
				var zr := D / 2 - CL - (j + 1) * s_w
				b.box("board", x0, y_lo, zr, bay, y_hi - y_lo, 0.06)
				b.box("board", x0, y_lo, -zr - 0.06, bay, y_hi - y_lo, 0.06))
		b.with_mat(sheet, func():
			for zo in [D / 2 - CL, -D / 2]:
				Members.member(b, "sheathing", func(): paint.call(b.box("board", x0, Eh, zo, bay, RD + PD, CL))))
	# The long walls: between each pair of supports (corner post, frame columns, corner post) a dwarf wall and
	# cladding with a band of glass; in front of each support a dwarf block and cladding to the eaves. One front bay is
	# a roller shutter under a steel lintel.
	var sup: Array = [[-W / 2 + CL, -W / 2 + CL + CP]]
	for x in fx:
		sup.append([float(x) - C / 2, float(x) + C / 2])
	sup.append([W / 2 - CL - CP, W / 2 - CL])
	var shut := 1 + rng.randi_range(0, nb - 2)
	var shut_h := minf(4.6, Eh - 1.0)
	for front in [true, false]:
		var zo := D / 2 - CL if front else -D / 2
		for q in sup.size() - 1:
			var a: float = sup[q][1]
			var e: float = sup[q + 1][0]
			if front and q == shut:
				b.with_mat("steel", func(): b.box("beam", a, shut_h, zo - 0.22, e - a, 0.3, 0.3), true)
				b.with_mat("corrugated", func():
					var sh := b.box("board", a, 0, zo, e - a, shut_h, CL)
					sh.trim = true
					sh.paint = 0x9aa0a4)
				_clad(b, true, zo, a, e, shut_h + 0.3, Eh, clad, false, sheet)
				continue
			Members.member(b, "infill", func(): b.with_mat("precast", func(): b.box("block", a, 0, (D / 2 - 0.3) if front else -D / 2, e - a, DW, 0.3), true), "mortar")
			_clad(b, true, zo, a, e, DW, Eh, clad, not front, sheet)
		for sp in sup:
			Members.member(b, "infill", func(): b.with_mat("precast", func(): b.box("block", sp[0], 0, zo, float(sp[1]) - float(sp[0]), DW, CL), true), "mortar")
			b.with_mat(sheet, func(): Members.member(b, "sheathing", func(): paint.call(b.box("board", sp[0], DW, zo, float(sp[1]) - float(sp[0]), Eh - DW, CL))), true)
	# The gable ends: a dwarf wall and cladding the full depth, outside the posts, and above the eaves sheet stepping
	# up with the roof's flats.
	for xe in [-W / 2, W / 2 - CL]:
		Members.member(b, "infill", func(): b.with_mat("precast", func(): b.box("block", xe, 0, -D / 2, CL, DW, D), true), "mortar")
		_clad(b, false, xe, -D / 2, D / 2, DW, Eh, clad, true, sheet)
		b.with_mat(sheet, func():
			Members.member(b, "sheathing", func():
				for tp in tops:
					paint.call(b.box("board", xe, Eh, tp[0], CL, float(tp[2]) + PD - Eh, float(tp[1]) - float(tp[0])))), true)
	# Bracing, which keeps the shed square along its length (the portals only stiffen it across): a diagonal in the
	# end bay of each long wall, from the dwarf wall's top by the corner post up to the first frame's column head, and
	# in each gable from the foot of each corner post up to the ridge post. Bolted to gussets at both ends.
	var b_steps := maxi(4, roundi((Eh - 0.3 - DW) / 0.45))
	for z in [zc, -zc]:
		# (Members.brace's steps run sec / 4 past both ends, so the ends are given that much inside the faces.)
		Members.brace(b, true, z, -W / 2 + CL + CP + 0.04, DW, float(fx[0]) - C / 2 - 0.04, Eh - 0.3, b_steps)
	var g_steps := maxi(4, roundi((Eh - 0.7) / 0.45))
	for xe in [-W / 2 + CL + CP / 2, W / 2 - CL - CP / 2]:
		Members.brace(b, false, xe, D / 2 - CL - CP - 0.04, 0.4, CP / 2 + 0.04, Eh - 0.3, g_steps)
		Members.brace(b, false, xe, -D / 2 + CL + CP + 0.04, 0.4, -CP / 2 - 0.04, Eh - 0.3, g_steps)
	# Footings: a pad under each column and post, a strip under the dwarf walls between.
	for x in fx:
		for z in [zc, -zc]:
			Buildings.footing(b, float(x) - 0.6, z - 0.6, 1.2, 1.2, 0.9)
	for xe in [-W / 2 + CL, W / 2 - CL - CP]:
		for z in [D / 2 - CL - CP, -D / 2 + CL, -CP / 2]:
			Buildings.footing(b, xe - 0.25, z - 0.25, CP + 0.5, CP + 0.5, 0.8)
	var top := Eh + ns * RD + PD + 0.1
	match extra:
		"chimney":
			top = maxf(top, chimney(b, Vector2(W / 2 + side / 2, -D / 2 + 1.9), rng))
		"water_tower":
			top = maxf(top, water_tower(b, Vector2(W / 2 + side / 2, 0.0), rng))
	Interiors.fit_out(b, {"kind": "warehouse", "W": W, "D": D, "wall": CL + C, "xs": [-W / 2] + fx + [W / 2], "zs": [-zc, zc],
		"col": C, "floors": [{"y0": 0.0, "h": Eh, "ground": true}], "beam": RD, "core": Rect2(), "front": "+z"})
	Buildings.fixtures(b, "pendant", 4.5, 1.2, 24)
	var label := "Steel-frame factory with a %s" % ("brick chimney" if extra == "chimney" else "water tower")
	return {"structure": b.finish(name, label), "size": Vector3(W + side, top, D), "drop_y": 4.2, "kind": "factory",
		"storeys": 1, "basement": 0, "frame": "steel portal frames"}


## Corrugated cladding on one face from y0 to y1 between u0 and u1 (along x when along_x, else along z), at `plane`,
## fixed to the columns either side; with a band of glass a metre high above the first sheet when `glazed`.
## sheet: the cladding's material ("corrugated", or "sandwich_panel": insulated panels).
static func _clad(b: Structure.Builder, along_x: bool, plane: float, u0: float, u1: float, y0: float, y1: float, paint: int, glazed: bool, sheet := "corrugated") -> void:
	const CL := 0.08
	var rows: Array = []
	var y := y0
	if glazed and y1 - y0 > 3.2:
		rows.append([y, y + 1.4, sheet])
		rows.append([y + 1.4, y + 2.4, "glass"])
		y += 2.4
	var nr := maxi(1, ceili((y1 - y) / 2.4 - 0.01))
	for r in nr:
		rows.append([y + r * (y1 - y) / nr, y + (r + 1) * (y1 - y) / nr, sheet])
	var len := u1 - u0
	var cols := maxi(1, ceili(len / 2.6))
	for r in rows:
		b.with_mat(r[2], func(): Members.member(b, "sheathing" if r[2] == sheet else "", func():
			for c in cols:
				var a := u0 + c * len / cols
				var p: Structure.Piece
				if along_x:
					p = b.box("board", a, r[0], plane, len / cols, float(r[1]) - float(r[0]), CL)
				else:
					p = b.box("board", plane, r[0], a, CL, float(r[1]) - float(r[0]), len / cols)
				if r[2] == sheet and paint >= 0:
					p.paint = paint), true)


# ------------------------------------------------------------------ chimney and water tower

## A brick factory chimney at (x, z) in the builder's coordinates: a square hollow shaft, its walls a brick and a half
## thick, tapering in steps as it rises, on a concrete footing, with a stone band and cap at the top. 18 to 26 m.
## Returns its height. Its own part ("chimney"), so it comes down as its own mass.
static func chimney(b: Structure.Builder, c: Vector2, rng: RandomNumberGenerator) -> float:
	var h := snappedf(rng.randf_range(18.0, 26.0), 0.5)
	var mat: String = Generator._pick(rng, ["brick", "brick", "brick_dark", "brick_buff"])
	var old := b.part
	b.part = "chimney"
	b.with_mat("concrete", func(): b.box("block", c.x - 1.2, -1.2, c.y - 1.2, 2.4, 1.2, 2.4, -1.0, true))
	b.with_mat("concrete", func(): b.box("block", c.x - 1.1, 0, c.y - 1.1, 2.2, 0.6, 2.2), true)
	var y := 0.6
	var course := 1.0
	b.with_mat(mat, func():
		while y < h - 0.01:
			var f := (y - 0.6) / (h - 0.6)
			var w := 2.0 - 0.7 * floorf(f * 4.0) / 4.0       # 2.0 m at the foot to 1.47 m near the top
			var t := 0.45 - 0.1 * floorf(f * 4.0) / 4.0
			var hh := minf(course, h - y)
			b.box("block", c.x - w / 2, y, c.y + w / 2 - t, w, hh, t)
			b.box("block", c.x - w / 2, y, c.y - w / 2, w, hh, t)
			b.box("block", c.x - w / 2, y, c.y - w / 2 + t, t, hh, w - 2 * t)
			b.box("block", c.x + w / 2 - t, y, c.y - w / 2 + t, t, hh, w - 2 * t)
			y += hh, true)
	b.with_mat("stone", func():
		var w := 2.0 - 0.7 * 0.75
		for q in [[c.x - w / 2 - 0.08, c.y - w / 2 - 0.08, w + 0.16, 0.16], [c.x - w / 2 - 0.08, c.y + w / 2 - 0.08, w + 0.16, 0.16]]:
			b.box("board", q[0], h, q[1], q[2], 0.25, q[3]).trim = true)
	b.part = old
	return h + 0.25


## A steel water tower at (x, z): four legs in three lifts with girts between them at each joint, a steel tank on a deck
## of beams, its sides plate and its water a heavy floor (a full tank weighs some 40 tonnes, which is what brings it
## down when a leg goes), a stepped cap and a ladder. 11 to 14 m to the tank's floor. Returns its height.
static func water_tower(b: Structure.Builder, c: Vector2, rng: RandomNumberGenerator) -> float:
	var legs_h := snappedf(rng.randf_range(10.5, 13.5), 0.5)
	var paint: int = Generator._pick(rng, [0x8a9aa3, 0x6f7f6a, 0xb7b0a0, 0x2f3c48])
	var old := b.part
	b.part = "water_tower"
	const L := 0.3
	const S := 2.4            # leg spacing, centre to centre
	var lifts := 3
	var pts: Array = [Vector2(-S / 2, -S / 2), Vector2(S / 2, -S / 2), Vector2(-S / 2, S / 2), Vector2(S / 2, S / 2)]
	var first := b.pieces.size()
	b.with_mat("steel", func():
		for p in pts:
			for k in lifts:
				b.box("post", c.x + p.x - L / 2, k * legs_h / lifts, c.y + p.y - L / 2, L, legs_h / lifts, L)
		# Girts between the legs at each joint, face to face.
		for k in range(1, lifts):
			var y := k * legs_h / lifts - 0.1
			for z in [-S / 2, S / 2]:
				b.box("beam", c.x - S / 2 + L / 2, y, c.y + z - 0.08, S - L, 0.2, 0.16)
			for x in [-S / 2, S / 2]:
				b.box("beam", c.x + x - 0.08, y, c.y - S / 2 + L / 2, 0.16, 0.2, S - L)
		# The deck under the tank: two beams across the legs' tops, the tank floor on them.
		for x in [-S / 2, S / 2]:
			b.box("beam", c.x + x - 0.2, legs_h, c.y - S / 2 - 0.3, 0.4, 0.35, S + 0.6), true)
	var TW := 3.4
	var TH := 2.8
	var y0 := legs_h + 0.35
	var water := 0.92 * (TW - 0.2) * (TW - 0.2) * (TH - 0.25)
	b.with_mat("steel", func():
		var fl := b.box("board", c.x - TW / 2, y0, c.y - TW / 2, TW, 0.25, TW)
		# The floor carries the water: its mass is the floor's plate and the water over it.
		fl.mass = TW * TW * 0.25 * 4.5 * 0.3 + water
		var t := 0.1
		var yb := y0 + 0.25
		var hh := TH - 0.25
		for r in 2:
			var yy := yb + r * hh / 2
			b.box("board", c.x - TW / 2, yy, c.y + TW / 2 - t, TW, hh / 2, t, 1.2)
			b.box("board", c.x - TW / 2, yy, c.y - TW / 2, TW, hh / 2, t, 1.2)
			b.box("board", c.x - TW / 2, yy, c.y - TW / 2 + t, t, hh / 2, TW - 2 * t, 1.2)
			b.box("board", c.x + TW / 2 - t, yy, c.y - TW / 2 + t, t, hh / 2, TW - 2 * t, 1.2)
		var cap := y0 + TH
		for j in 3:
			var w := TW + 0.1 - j * 1.0
			b.box("board", c.x - w / 2, cap + j * 0.3, c.y - w / 2, w, 0.3, w, 0.8), true)
	for p in b.pieces.slice(first):
		p.paint = paint
	b.with_mat("steel", func():
		var lad := b.box("board", c.x + S / 2 + L / 2, 1.0, c.y + S / 2 - 0.25, 0.06, legs_h - 1.0, 0.5)
		lad.trim = true
		lad.paint = 0x333333)
	for p in pts:
		Buildings.footing(b, c.x + p.x - 0.5, c.y + p.y - 0.5, 1.0, 1.0, 1.0)
	b.part = old
	return y0 + TH + 0.9


# ------------------------------------------------------------------ car park

## An open-deck car park of three to five storeys and a roof deck: concrete columns on a grid, down-stand beams along
## every grid line under each deck, flat slab decks cut so a cell sits over each column (as generator.gd's floors are),
## low precast upstands round the deck edges between the columns, and a steel crash rail. Each storey has a ramp up to
## the deck above, in the front row of bays on even storeys (climbing to the right) and the back row on odd ones
## (climbing to the left), so the ramps zigzag up; the deck over a ramp is left open except for the strips over the
## column lines and the landing bay at its top. A ramp is a run of slab strips, each lapping the one below (as the
## roofs' courses do), on concrete posts. Footings under every column.
static func car_park(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "rc_flat_slab", Members.pick_redundancy(rng, "car_park"), "piles")
	var nx := 3 if lot.x < 15.5 else rng.randi_range(3, 4)
	var bx := snappedf(clampf(lot.x / nx, 3.8, 5.4), 0.1)
	var nz := 2
	var bz := snappedf(clampf(rng.randf_range(5.2, 6.2), 4.5, (lot.y - 0.2) / nz), 0.1)
	var W := nx * bx
	var D := nz * bz
	var N := rng.randi_range(3, 5)
	const H := 2.8
	const T := 0.3
	const C := 0.6
	const BD := 0.55
	var P := H + T
	var n := Buildings.chunks(detail)
	var xl: Array = []
	for i in nx + 1:
		xl.append(minf(W / 2 - C, maxf(-W / 2, -W / 2 + i * bx - C / 2)) + C / 2)
	var zl: Array = []
	for j in nz + 1:
		zl.append(minf(D / 2 - C, maxf(-D / 2, -D / 2 + j * bz - C / 2)) + C / 2)
	var upstand: String = Generator._pick(rng, ["precast", "concrete", "precast"])
	var rail: int = Generator._pick(rng, [0xd9b52b, 0x2a2a2a, 0x7a8288])
	# The ramp in each storey: its row of bays, its x extent and which way it climbs.
	var ramps: Array = []
	for s in N:
		var even := s % 2 == 0
		var jr := nz - 1 if even else 0
		var xa: float = (xl[0] if even else xl[1]) + C / 2
		var xb: float = (xl[nx - 1] if even else xl[nx]) - C / 2
		ramps.append({"za": float(zl[jr]) + C / 2, "zb": float(zl[jr + 1]) - C / 2, "xa": xa, "xb": xb, "up": 1.0 if even else -1.0})
	for s in N:
		var y0 := s * P
		var top := y0 + H
		var rp: Dictionary = ramps[s]
		b.with_mat("concrete", func():
			for x in xl:
				for z in zl:
					Buildings.column(b, x - C / 2, y0, z - C / 2, C, H, C, 2)
			# Beams under the deck along every grid line, column face to column face, except across the ramp's open
			# bays (the deck there is open, and the strips pass under where they would be).
			for z in zl:
				for i in nx:
					Buildings.beam_x(b, xl[i] + C / 2, xl[i + 1] - C / 2, z, top, BD, 0.4)
			for i in xl.size():
				var x: float = xl[i]
				for j in nz:
					var mz := (float(zl[j]) + float(zl[j + 1])) / 2
					if mz > rp.za and mz < rp.zb and x > rp.xa and x < rp.xb:
						continue
					Buildings.beam_z(b, zl[j] + C / 2, zl[j + 1] - C / 2, x, top, BD, 0.4), true)
		_deck(b, W, D, top, T, xl, zl, C, n, Rect2(rp.xa, rp.za, rp.xb - rp.xa, rp.zb - rp.za))
		# The ramp: strips from this storey's floor up to the deck, each lapping the one below, on posts.
		var L: float = rp.xb - rp.xa
		var K := ceili(L / 0.9)
		var run := L / K
		var rise := P / K
		b.with_mat("concrete", func():
			for i in K:
				var a: float
				var e: float
				if rp.up > 0:
					a = rp.xa + i * run - (LAP if i > 0 else 0.0)
					e = rp.xa + (i + 1) * run
				else:
					a = rp.xb - (i + 1) * run
					e = rp.xb - i * run + (LAP if i > 0 else 0.0)
				# The ramp is a deck of its own, its strips cast together.
				Members.member(b, "deck", func(): b.box("board", a, y0 + i * rise, rp.za, e - a, rise, rp.zb - rp.za))
				# A column under the middle of every other strip, down the ramp's centre line: each strip either stands
				# squarely on one or on the strip below one.
				var bottom := y0 + i * rise
				if i % 2 == 1:
					var mx := (a + e) / 2 - 0.2
					Members.column(b, mx, y0, (rp.za + rp.zb) / 2 - 0.2, 0.4, bottom - y0, 0.4, 1), true)
		# Upstands round the deck edges between the columns, and the crash rail on them.
		var deck := top + T
		b.with_mat(upstand, func():
			for i in nx:
				var a: float = xl[i] + C / 2
				var e: float = xl[i + 1] - C / 2
				b.box("block", a, deck, -D / 2, e - a, 1.0, 0.25)
				b.box("block", a, deck, D / 2 - 0.25, e - a, 1.0, 0.25)
			for j in nz:
				var a: float = zl[j] + C / 2
				var e: float = zl[j + 1] - C / 2
				b.box("block", -W / 2, deck, a, 0.25, 1.0, e - a)
				b.box("block", W / 2 - 0.25, deck, a, 0.25, 1.0, e - a))
		b.with_mat("steel", func():
			for i in nx:
				var a: float = xl[i] + C / 2
				var e: float = xl[i + 1] - C / 2
				for z in [-D / 2 + 0.25, D / 2 - 0.37]:
					var r := b.box("beam", a, deck + 0.45, z, e - a, 0.3, 0.12)
					r.paint = rail
					r.trim = true)
	# The roof deck's columns stop at the deck; lamp posts on it instead.
	var roof := N * P
	b.with_mat("steel", func():
		for i in range(1, nx):
			var lp := b.box("post", xl[i] - 0.08, roof, zl[1] - 0.08, 0.16, 3.0, 0.16)
			lp.paint = 0x50565e
			var hd := b.box("board", xl[i] - 0.3, roof + 3.0, zl[1] - 0.15, 0.6, 0.12, 0.3)
			hd.paint = 0x50565e)
	# Parked cars and five decks of concrete are heavy: a pile cap on piles under each column.
	for x in xl:
		for z in zl:
			Members.pile_cap(b, x - C / 2 - 0.5, z - C / 2 - 0.5, C + 1.0, C + 1.0)
	# Grade beams tie the pile caps together.
	Members.grade_beams(b, xl, zl, C + 1.0)
	var deck_floors: Array = []
	for s in N:
		deck_floors.append({"y0": s * P, "h": H, "ground": s == 0})
	Interiors.fit_out(b, {"kind": "car_park", "W": W, "D": D, "wall": C, "xs": xl, "zs": zl, "col": C, "floors": deck_floors,
		"beam": BD, "core": Rect2(), "front": "+z"})
	Buildings.fixtures(b, "panel", 4.0, 0.55, 30 * N)
	return {"structure": b.finish(name, "Car park, %d decks" % (N + 1)), "size": Vector3(W, roof + 3.2, D), "drop_y": 2.2,
		"kind": "car_park", "storeys": N, "basement": 0, "frame": "concrete frame"}


## A deck slab at y (its underside), T thick, cut as generator.gd's _slab_grid cuts a floor (a cell over each column
## line), leaving out the cells inside `open` (the bays over a ramp) but keeping those over the column lines' strips
## round it.
static func _deck(b: Structure.Builder, W: float, D: float, y: float, T: float, xl: Array, zl: Array, CW: float, n: int, open: Rect2) -> void:
	var cuts := func(lines: Array, half: float) -> Array:
		var out: Array = [-half, half]
		for k in lines.size():
			out.append(float(lines[k]) - CW / 2)
			out.append(float(lines[k]) + CW / 2)
			if k < lines.size() - 1:
				for m in range(1, n):
					var a: float = float(lines[k]) + CW / 2
					var e: float = float(lines[k + 1]) - CW / 2
					out.append(a + m * (e - a) / n)
		out = out.map(func(v): return clampf(v, -half, half))
		out.sort()
		var clean: Array = []
		for v in out:
			if clean.is_empty() or v - clean[-1] > 0.02:
				clean.append(v)
		return clean
	var ux: Array = cuts.call(xl, W / 2)
	var uz: Array = cuts.call(zl, D / 2)
	Members.member(b, "deck", func(): b.with_mat("concrete", func():
		for i in ux.size() - 1:
			for j in uz.size() - 1:
				var cell := Rect2(ux[i], uz[j], ux[i + 1] - ux[i], uz[j + 1] - uz[j])
				if open.has_area() and open.grow(0.01).encloses(cell):
					continue
				b.box("board", ux[i], y, uz[j], ux[i + 1] - ux[i], T, uz[j + 1] - uz[j])))


# ------------------------------------------------------------------ shaped frame buildings

## A frame building on a grid of bays whose footprint is not a plain box: an L (one front corner left out), a U (the
## middle of the front left out, a courtyard), a T (both front corners left out) or, with mode "stepped", a tower that
## steps back from the front and one side as it rises, its lower roofs terraces behind parapets. A concrete frame with
## brick or precast walls and windows between the columns, or a steel frame behind glass. Columns stand at every corner
## of a bay that storey has, beams run under each floor along every edge of its bays, and the floor slab covers its
## bays, cut so a cell sits over each column; a storey's bays are always among those of the storey under it, so every
## column stands on one below. Walls go round the outside edges of each storey's bays; parapets round every roof.
## Inside: a stair in the back left bay (present on every storey), toilets beside it, a meeting room and open plan.
static func shaped(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String, mode: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	var shape: String = "stepped" if mode == "stepped" else Generator._pick(rng, ["L", "L", "U", "T"])
	var steel := rng.randf() < (0.6 if shape == "stepped" else 0.35)
	var nx := 3 if lot.x / 4 < 4.0 else rng.randi_range(3, 4)
	var bx := snappedf(clampf(lot.x / nx, 4.0, 5.6), 0.1)
	var nz := 3 if lot.y / 3 >= 4.2 and shape != "T" else 2
	var bz := snappedf(clampf(lot.y / nz, 4.2, 6.0), 0.1)
	var W := nx * bx
	var D := nz * bz
	var N := rng.randi_range(8, 12) if shape == "stepped" else rng.randi_range(3, 7)
	var G := snappedf(rng.randf_range(4.0, 4.6), 0.1)
	var H := snappedf(rng.randf_range(3.2, 3.6), 0.1)
	var T := 0.3
	var CW := 0.5 if steel else 0.6
	var BD := 0.45 if steel else 0.5
	var WALL := 0.3
	var frame := "steel" if steel else "concrete"
	Members.design(b, "steel_moment" if steel else "rc_frame", Members.pick_redundancy(rng, "shaped"), "pads")
	var walls: String = "glass" if steel else Generator._pick(rng, ["brick", "brick_buff", "brick_dark", "precast", "precast", "concrete"])
	var render: int = Generator._pick(rng, Generator.RENDER) if walls == "concrete" else -1
	var trim_mat: String = Generator._pick(rng, ["aluminium", "steel"]) if steel else Generator._pick(rng, ["precast", "stone", "granite"])
	var n := Buildings.chunks(detail)
	var xs: Array = []
	for i in nx + 1:
		xs.append(-W / 2 + i * bx)
	var zs: Array = []
	for j in nz + 1:
		zs.append(-D / 2 + j * bz)
	var col_lo := func(c: float, half: float) -> float: return minf(half - CW, maxf(-half, c - CW / 2))
	var cx: Array = xs.map(func(x): return col_lo.call(x, W / 2) + CW / 2)
	var cz: Array = zs.map(func(z): return col_lo.call(z, D / 2) + CW / 2)
	# Which bays each storey has: [i][j] -> bool, j = nz - 1 the front row.
	var full := func() -> Array:
		var g: Array = []
		for i in nx:
			var row: Array = []
			for j in nz:
				row.append(true)
			g.append(row)
		return g
	var base: Array = full.call()
	match shape:
		"L":
			base[nx - 1][nz - 1] = false
		"U":
			for i in range(1, nx - 1):
				base[i][nz - 1] = false
		"T":
			base[0][nz - 1] = false
			base[nx - 1][nz - 1] = false
	var masks: Array = []
	var t1 := rng.randi_range(3, 5)
	var t2 := t1 + rng.randi_range(2, 4)
	for s in N + 1:
		var m: Array = base.map(func(r): return r.duplicate())
		if shape == "stepped":
			# The first setback takes the front row; the second the right-hand column of bays too.
			if s >= t1:
				for i in nx:
					m[i][nz - 1] = false
			if s >= t2:
				for j in nz:
					m[nx - 1][j] = false
		masks.append(m)
	var has := func(m: Array, i: int, j: int) -> bool: return i >= 0 and j >= 0 and i < nx and j < nz and m[i][j]
	var node_on := func(m: Array, i: int, j: int) -> bool:
		return has.call(m, i - 1, j - 1) or has.call(m, i, j - 1) or has.call(m, i - 1, j) or has.call(m, i, j)
	var levels := Generator.basement_levels(N + 1, rng)
	if levels > 0:
		# Deeper beams under a heavy frame: a concrete one, or a tall one (the edge columns' cells rest partly on them).
		Generator.basement(b, W, D, levels, cx, cz, CW, T, n, 0.9 if steel and N < 9 else 1.15, N + 1)
	var storey := func(s: int) -> float: return 0.0 if s == 0 else G + T + (s - 1) * (H + T)
	var height := func(s: int) -> float: return G if s == 0 else H
	for s in N + 1:
		var m: Array = masks[s]
		var y0: float = storey.call(s)
		var h: float = height.call(s)
		var top := y0 + h
		b.with_mat(frame, func():
			for i in nx + 1:
				for j in nz + 1:
					if node_on.call(m, i, j):
						Buildings.column(b, cx[i] - CW / 2, y0, cz[j] - CW / 2, CW, h, CW, 3 if s == 0 else 1)
			# Girders along every edge of this storey's bays, column face to column face. In steel they are welded to
			# the columns: with no core or bracing, the rigid frame is what keeps the building square (a moment
			# frame); in concrete they are cast with the columns.
			var gj := "welded" if steel else ""
			for i in nx:
				for j in nz + 1:
					if has.call(m, i, j) or has.call(m, i, j - 1):
						Members.girder(b, true, cx[i] + CW / 2, cx[i + 1] - CW / 2, cz[j], top, BD, 0.3 if steel else 0.4, gj)
			for i in nx + 1:
				for j in nz:
					if has.call(m, i, j) or has.call(m, i - 1, j):
						Members.girder(b, false, cz[j] + CW / 2, cz[j + 1] - CW / 2, cx[i], top, BD, 0.3 if steel else 0.4, gj), true)
		_bay_slab(b, W, D, top, T, cx, cz, xs, zs, CW, n, m)
		# Walls round the outside edges of this storey's bays.
		var mid := nx / 2
		for i in nx:
			for j in nz:
				if not m[i][j]:
					continue
				for e in [[0, 1], [0, -1], [1, 0], [-1, 0]]:
					if has.call(m, i + e[0], j + e[1]):
						continue
					var along_x: bool = e[0] == 0
					var u0: float = (cx[i] if along_x else cz[j]) + CW / 2
					var u1: float = (cx[i + 1] if along_x else cz[j + 1]) - CW / 2
					var line: float
					if along_x:
						line = cz[j + 1] if e[1] > 0 else cz[j]
					else:
						line = cx[i + 1] if e[0] > 0 else cx[i]
					var outward: float = float(e[0] + e[1])
					var door: bool = s == 0 and along_x and e[1] > 0 and (i == mid or (shape == "U" and i == 0))
					if steel:
						var glass_h := h - BD - 0.03
						Generator._curtain(b, along_x, line - 0.05, u0, u1, y0, glass_h, 2 if u1 - u0 < 4.6 else 3)
					else:
						# The wall's outer face flush with the columns' outer faces. Infill, not load-bearing: it stops a few
						# centimetres under the beam over it (a soft joint), so the floor above never rests on it.
						var plane := line + CW / 2 - WALL if outward > 0 else line - CW / 2
						var hh := h - BD - 0.05
						var w := u1 - u0
						var ops: Array = []
						if door:
							ops = [[u0 + w / 2 - 0.9, u0 + w / 2 + 0.9, 0.0, 2.5, "window"]]
						else:
							var g := minf(w * 0.55, 3.2)
							ops = [[u0 + (w - g) / 2, u0 + (w + g) / 2, 0.9, minf(hh - 0.4, 2.5) if s == 0 else hh - 0.45, "window"]]
						wall(b, walls, along_x, plane, u0, u1, y0, hh, WALL, ops, false, hh / 3.0, 1.5)
		# Parapets round the parts of this storey's roof that the storey above leaves open.
		var above: Array = masks[s + 1] if s < N else []
		var deck := top + T
		b.with_mat(trim_mat if steel else walls, func():
			for i in nx:
				for j in nz:
					if not m[i][j] or (s < N and above[i][j]):
						continue
					for e in [[0, 1], [0, -1], [1, 0], [-1, 0]]:
						if has.call(m, i + e[0], j + e[1]) and not (s < N and has.call(above, i + e[0], j + e[1])):
							continue
						if s < N and has.call(above, i + e[0], j + e[1]):
							continue
						var along_x: bool = e[0] == 0
						var a: float = (cx[i] if along_x else cz[j]) + CW / 2
						var z: float = (cx[i + 1] if along_x else cz[j + 1]) - CW / 2
						# Out to the corners where no column of the storey above stands there.
						var n0 := [i, j + (1 if e[1] > 0 else 0)] if along_x else [i + (1 if e[0] > 0 else 0), j]
						var n1 := [i + 1, j + (1 if e[1] > 0 else 0)] if along_x else [i + (1 if e[0] > 0 else 0), j + 1]
						# Along x, out to the corners where no column of the storey above stands (the pieces along z stop
						# at the columns' faces, so the two never overlap at a corner).
						if along_x and (s == N or not node_on.call(above, n0[0], n0[1])):
							a -= CW / 2
						if along_x and (s == N or not node_on.call(above, n1[0], n1[1])):
							z += CW / 2
						var line: float = (cz[j + 1] if e[1] > 0 else cz[j]) if along_x else (cx[i + 1] if e[0] > 0 else cx[i])
						var outward: float = float(e[0] + e[1])
						var t := 0.25
						var plane := line + CW / 2 - t if outward > 0 else line - CW / 2
						if along_x:
							b.box("block", a, deck, plane, z - a, 0.95, t)
						else:
							b.box("block", plane, deck, a, t, 0.95, z - a))
	var roof: float = storey.call(N + 1)
	# A lift motor room and plant on the top roof, over the stair bay.
	b.with_mat("concrete", func(): b.box("block", cx[0] + CW / 2 + 0.4, roof, cz[0] + CW / 2 + 0.4, 2.4, 2.2, 2.0))
	b.with_mat("steel", func():
		for k in rng.randi_range(1, 3):
			var ux: float = cx[1] + CW / 2 + 0.5 + k * 1.6
			if ux + 1.3 < cx[2] - CW / 2:
				b.box("block", ux, roof, cz[0] + CW / 2 + 0.6, 1.2, 0.85, 0.9))
	if levels == 0:
		var m0: Array = masks[0]
		for i in nx + 1:
			for j in nz + 1:
				if node_on.call(m0, i, j):
					# A tall frame with no basement stands on piles: a pile cap under each column.
					if N >= 7:
						b.foundation = "piles"
						Members.pile_cap(b, cx[i] - CW / 2 - 0.5, cz[j] - CW / 2 - 0.5, CW + 1.0, CW + 1.0)
					else:
						Buildings.footing(b, cx[i] - CW / 2 - 0.4, cz[j] - CW / 2 - 0.4, CW + 0.8, CW + 0.8)
	if render >= 0:
		for p in b.pieces:
			if p.mat == "concrete" and p.pos.y > 0.0 and not p.trim and p.kind == "block":
				p.paint = render
	# The rooms: each storey's bays, inside its outer walls, with the column lines as the bays' shared edges.
	var inset := 0.05 + (0.05 if steel else WALL)
	var floors: Array = []
	var shapes: Array = []
	for s in N + 1:
		var m: Array = masks[s]
		floors.append({"y0": storey.call(s), "h": height.call(s), "ground": s == 0})
		var rects: Array = []
		for i in nx:
			for j in nz:
				if not m[i][j]:
					continue
				var x0: float = cx[i] + (0.0 if has.call(m, i - 1, j) else (inset - CW / 2 if not steel else 0.05))
				var x1: float = cx[i + 1] - (0.0 if has.call(m, i + 1, j) else (inset - CW / 2 if not steel else 0.05))
				var z0: float = cz[j] + (0.0 if has.call(m, i, j - 1) else (inset - CW / 2 if not steel else 0.05))
				var z1: float = cz[j + 1] - (0.0 if has.call(m, i, j + 1) else (inset - CW / 2 if not steel else 0.05))
				rects.append(Rect2(x0, z0, x1 - x0, z1 - z0))
		shapes.append(rects)
	var r0: Rect2 = shapes[0][0]
	var stair := Rect2(r0.position.x, r0.position.y, minf(3.4, r0.size.x - 0.6), minf(2.6, r0.size.y - 0.6))
	Interiors.fit_out(b, {"kind": "shaped", "W": W, "D": D, "wall": 0.3, "xs": cx, "zs": cz, "col": CW,
		"floors": floors, "beam": BD, "core": Rect2(), "front": "+z", "shapes": shapes, "stair": stair})
	Buildings.fixtures(b, "panel", 3.2, 0.55, 220)
	var label := ""
	var WALL_NAMES := {"brick": "Red brick", "brick_buff": "Yellow brick", "brick_dark": "Dark brick", "precast": "Precast", "concrete": "Rendered"}
	if shape == "stepped":
		label = ("Stepped glass tower" if steel else "Stepped %s tower" % WALL_NAMES[walls].to_lower())
	else:
		label = "%s-shaped %s offices" % [shape, "glass" if steel else WALL_NAMES[walls].to_lower()]
	return {"structure": b.finish(name, label), "size": Vector3(W, roof + 2.2, D), "drop_y": G + T + 1.2,
		"kind": "shaped" if shape != "stepped" else "stepped", "storeys": N + 1, "basement": levels,
		"frame": "steel frame" if steel else "concrete frame"}


## A floor slab over a storey's bays (mask[i][j]), its underside at y, cut as generator.gd's _slab_grid cuts one so a
## cell sits over each column line; a cell is kept when its middle is inside one of the storey's bays (grid xs, zs).
static func _bay_slab(b: Structure.Builder, W: float, D: float, y: float, T: float, cx: Array, cz: Array, xs: Array, zs: Array, CW: float, n: int, mask: Array) -> void:
	var cuts := func(lines: Array, half: float) -> Array:
		var out: Array = [-half, half]
		for k in lines.size():
			out.append(float(lines[k]) - CW / 2)
			out.append(float(lines[k]) + CW / 2)
			if k < lines.size() - 1:
				for m in range(1, n):
					var a: float = float(lines[k]) + CW / 2
					var e: float = float(lines[k + 1]) - CW / 2
					out.append(a + m * (e - a) / n)
		out = out.map(func(v): return clampf(v, -half, half))
		out.sort()
		var clean: Array = []
		for v in out:
			if clean.is_empty() or v - clean[-1] > 0.02:
				clean.append(v)
		return clean
	var ux: Array = cuts.call(cx, W / 2)
	var uz: Array = cuts.call(cz, D / 2)
	var inside := func(x: float, z: float) -> bool:
		for i in xs.size() - 1:
			for j in zs.size() - 1:
				if mask[i][j]:
					# A bay reaches to its column lines' outer faces at the building's edge, to the lines inside it.
					var x0: float = float(cx[i]) - (CW / 2 if i == 0 or not mask[i - 1][j] else 0.0)
					var x1: float = float(cx[i + 1]) + (CW / 2 if i == xs.size() - 2 or not mask[i + 1][j] else 0.0)
					var z0: float = float(cz[j]) - (CW / 2 if j == 0 or not mask[i][j - 1] else 0.0)
					var z1: float = float(cz[j + 1]) + (CW / 2 if j == zs.size() - 2 or not mask[i][j + 1] else 0.0)
					# Inclusive: a cell over a column line between two bays has its middle on the line.
					if x >= x0 - 0.001 and x <= x1 + 0.001 and z >= z0 - 0.001 and z <= z1 + 0.001:
						return true
		return false
	# One deck member, its panels cast together.
	Members.member(b, "deck", func(): b.with_mat("concrete", func():
		for i in ux.size() - 1:
			for j in uz.size() - 1:
				if inside.call((float(ux[i]) + float(ux[i + 1])) / 2, (float(uz[j]) + float(uz[j + 1])) / 2):
					b.box("board", ux[i], y, uz[j], ux[i + 1] - ux[i], T, uz[j + 1] - uz[j])))
