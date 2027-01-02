class_name Variants
extends RefCounted
## Large buildings in many variations (Dec 29): mid-rise and high-rise frames on a seeded column grid, each with its own
## bay widths, storey heights, plan shape (a plain slab, a courtyard block, a podium with a tower on it, set back as it
## rises, a corner cut away), structural system (concrete frame, concrete frame round a core, concrete cross walls,
## steel braced with X or chevron braces, glulam and cross-laminated timber round a concrete core) and skin (curtain
## glass, punched windows in brick or precast, ribbon windows), plus a brick mill with iron columns and heavy timber
## floors. No two seeds give the same building.
##
## Every kind is built on one engine (frame()) that builds the way shaped() in more_buildings.gd does, so each piece is
## the member it would be in a real building: footings or pile caps (or a basement on a raft) under every column, columns
## up through every storey they carry, girders on every bay edge, decks cut so a panel sits over each column, cores and
## cross walls cast floor to floor, braces in the outer bays on gussets, and the skin either curtain glass hung off the
## floors or infill masonry held in the frame. What stands where it would not in a real building, or falls where a
## real one would stand, is a bug.
##
## Materials come from the shared registry (Structure.MATERIALS, StructureSolver.STRENGTH) through mat(): each builder
## asks for the material it would really be made of (glulam, cross-laminated timber, cast iron, high-strength
## concrete...) and gets the nearest one that is there today until the materials work adds it.
##
## Every builder returns what generator.gd's builders return: {"structure", "size", "drop_y", "kind", "storeys",
## "basement", "frame"}. The front faces +z.

## The kinds, and how often each turns up when a seeded map picks one of them (generator.gd).
const KINDS := {"slab_block": 2.0, "podium_tower": 2.0, "courtyard": 1.6, "braced_tower": 2.0, "flats_block": 1.8,
	"mixed_use": 1.8, "timber_tower": 1.5, "mill": 1.5}

const WALL := 0.3            ## infill and parapet thickness
const CORE_T := 0.3          ## core wall thickness
const CROSS_T := 0.25        ## cross wall thickness
const BRACE_IN := 0.12       ## from a column line to the first brace diagonal, inside the glass
const BRACE_SEC := 0.09
const BALCONY_OUT := 1.2

const GLAZING := [0x2b2b2b, 0x3a3f44, 0xdcd5c4, 0x23382f, 0x6b2f2a]


## The material called `name` if the registry (and the structural check) knows it, otherwise `fallback`: the nearest
## material that exists today. Builders ask for what they would really use, so a building picks up a new material the
## moment it is added, with nothing else to change.
static func mat(name: String, fallback: String) -> String:
	if Structure.MATERIALS.has(name) and StructureSolver.MAT_NAMES.has(name) and StructureSolver.STRENGTH.has(name):
		return name
	return fallback


## Bay widths for one side of a footprint: count bays (from nmin to nmax, as many as fit at lo apiece within total),
## each drawn between lo and hi, then scaled down so their sum fits total. pattern "even" makes them all the same,
## "corridor" puts a narrow bay (2.6 to 3.2 m: a corridor between rooms either side) in the middle of an odd count,
## "random" lets each differ.
static func bays(rng: RandomNumberGenerator, total: float, lo: float, hi: float, nmin: int, nmax: int, pattern := "even") -> Array:
	var n := clampi(rng.randi_range(nmin, nmax), nmin, maxi(nmin, floori(total / lo)))
	if pattern == "corridor" and n % 2 == 0:
		n = n + 1 if (n + 1) * 3.0 <= total and (n + 1) <= nmax + 1 else n - 1
		n = maxi(n, 3)
	var w: Array = []
	var base := rng.randf_range(lo, hi)
	for k in n:
		match pattern:
			"even":
				w.append(base)
			"corridor":
				w.append(rng.randf_range(2.6, 3.2) if k == n / 2 else base)
			_:
				w.append(rng.randf_range(lo, hi))
	var sum := 0.0
	for v in w:
		sum += v
	if sum > total:
		w = w.map(func(v): return v * total / sum)
	return w.map(func(v): return floorf(v * 10.0) / 10.0)


## Column grid lines from bay widths, centred on 0.
static func lines(w: Array) -> Array:
	var total := 0.0
	for v in w:
		total += v
	var out: Array = [-total / 2]
	for v in w:
		out.append(float(out[-1]) + v)
	return out


static func full_mask(nx: int, nz: int) -> Array:
	var g: Array = []
	for i in nx:
		var row: Array = []
		for j in nz:
			row.append(true)
		g.append(row)
	return g


# ------------------------------------------------------------------ the engine

## Builds a frame building from a plan P:
##   kind, label, name          what it is, and the structure's name
##   bx, bz                     bay widths along x and z (m)
##   S, G, H, T                 storeys (the street-level one included), its height, the others', the slab
##   frame                      "concrete", "steel" or "wood": columns and girders
##   deck                       the floor's material ("concrete", or cross-laminated timber)
##   CW, BD                     column size, girder depth
##   gj                         how the girders are fixed to the columns ("" cast, "welded", "bolted")
##   masks                      one [i][j] -> bool grid of bays per storey, from the ground up, each a subset of the one
##                              below (so every column stands on one)
##   brace                      "", "x" or "chevron": a braced bay on each face of every storey, set round like a pinwheel
##   core                       Vector2i of the bay holding a concrete core (stair and lift walls) up the full height, or
##                              (-1, -1)
##   cross                      x grid lines (indices) where concrete cross walls replace the girders between columns
##   skin                       Callable(s) -> {"type": "curtain" or "punched", "mat", "ratio" (window width share),
##                              "sill", "lintel"}
##   balconies                  concrete balconies on the front (+z) of the upper storeys
##   parapet                    the parapets' material
##   render                     paint for concrete walls, or -1
##   fins                       a material for vertical fins up the front's column lines, or ""
## Returns the builder dictionary generator.gd expects, the structure finished.
static func frame(b: Structure.Builder, rng: RandomNumberGenerator, P: Dictionary) -> Dictionary:
	var bx: Array = P.bx
	var bz: Array = P.bz
	var nx := bx.size()
	var nz := bz.size()
	var xs := lines(bx)
	var zs := lines(bz)
	var W: float = xs[-1] - xs[0]
	var D: float = zs[-1] - zs[0]
	var S: int = P.S
	var G: float = P.G
	var H: float = P.H
	var T: float = P.T
	var CW: float = P.CW
	var BD: float = P.BD
	var frame_mat: String = P.frame
	var deck_mat: String = P.deck
	var gj: String = P.gj
	var masks: Array = P.masks
	var brace: String = P.get("brace", "")
	var core: Vector2i = P.get("core", Vector2i(-1, -1))
	var cross: Array = P.get("cross", [])
	var skin: Callable = P.skin
	var n := Buildings.chunks(b.detail)
	var col_lo := func(c: float, half: float) -> float: return minf(half - CW, maxf(-half, c - CW / 2))
	var cx: Array = xs.map(func(x): return col_lo.call(x, W / 2) + CW / 2)
	var cz: Array = zs.map(func(z): return col_lo.call(z, D / 2) + CW / 2)
	var has := func(m: Array, i: int, j: int) -> bool: return i >= 0 and j >= 0 and i < nx and j < nz and m[i][j]
	var node_on := func(m: Array, i: int, j: int) -> bool:
		return has.call(m, i - 1, j - 1) or has.call(m, i, j - 1) or has.call(m, i - 1, j) or has.call(m, i, j)
	# The core, inside its bay clear of the girders round it.
	var core_r := Rect2()
	if core.x >= 0:
		var gap := 0.35
		core_r = Rect2(float(cx[core.x]) + CW / 2 + gap, float(cz[core.y]) + CW / 2 + gap,
			float(cx[core.x + 1]) - float(cx[core.x]) - CW - 2 * gap, float(cz[core.y + 1]) - float(cz[core.y]) - CW - 2 * gap)
	var levels := 0
	if core.x < 0 and frame_mat != "wood" and P.get("basement_ok", true):
		levels = Generator.basement_levels(S, rng)
	if levels > 0:
		Generator.basement(b, W, D, levels, cx, cz, CW, T, n, 0.9 if frame_mat == "steel" and S < 9 else 1.15)
	var storey := func(s: int) -> float: return 0.0 if s == 0 else G + T + (s - 1) * (H + T)
	var height := func(s: int) -> float: return G if s == 0 else H
	var cross_at := func(i: int, j: int, m: Array) -> bool: return i in cross and has.call(m, i - 1, j) and has.call(m, i, j)
	for s in S:
		var m: Array = masks[s]
		var y0: float = storey.call(s)
		var h: float = height.call(s)
		var top := y0 + h
		b.with_mat(frame_mat, func():
			for i in nx + 1:
				for j in nz + 1:
					if node_on.call(m, i, j):
						Buildings.column(b, cx[i] - CW / 2, y0, cz[j] - CW / 2, CW, h, CW, 3 if s == 0 else 1)
			for i in nx:
				for j in nz + 1:
					if has.call(m, i, j) or has.call(m, i, j - 1):
						Members.girder(b, true, cx[i] + CW / 2, cx[i + 1] - CW / 2, cz[j], top, BD, 0.3 if frame_mat == "steel" else 0.4, gj)
			for i in nx + 1:
				for j in nz:
					if (has.call(m, i, j) or has.call(m, i - 1, j)) and not cross_at.call(i, j, m):
						Members.girder(b, false, cz[j] + CW / 2, cz[j + 1] - CW / 2, cx[i], top, BD, 0.3 if frame_mat == "steel" else 0.4, gj), true)
		# Cross walls: concrete from floor to the slab over it, column face to column face, where they replace the
		# girder. They carry the floors like bearing walls and keep the building square across its depth.
		for i in cross:
			for j in nz:
				if cross_at.call(i, j, m):
					Members.shear_wall(b, false, float(cx[i]) - CROSS_T / 2, float(cz[j]) + CW / 2, float(cz[j + 1]) - CW / 2, y0, h, CROSS_T,
						maxi(1, roundi((float(cz[j + 1]) - float(cz[j])) / 2.5)))
		if core.x >= 0 and has.call(m, core.x, core.y):
			Towers.core(b, core_r.position.x, core_r.position.y, core_r.size.x, core_r.size.y, y0, h, CORE_T, true)
		slab(b, W, D, top, T, cx, cz, xs, zs, CW, n, m, deck_mat)
		if brace != "":
			_braces(b, brace, m, nx, nz, cx, cz, CW, y0, top - BD, _first_bay(masks[S - 1], nx, nz, core))
		_skin(b, P, s, m, nx, nz, cx, cz, CW, BD, y0, h, has)
		_parapets(b, P.parapet, s, S, masks, nx, nz, cx, cz, CW, top + T, has, node_on)
		if P.get("balconies", false) and s >= 1:
			for i in nx:
				if has.call(m, i, nz - 1) and has.call(masks[s - 1], i, nz - 1):
					Generator._balcony(b, float(cx[i]) + CW / 2 + 0.1, float(cx[i + 1]) - CW / 2 - 0.1, D / 2, y0)
	var roof: float = storey.call(S)
	var top_m: Array = masks[S - 1]
	# Plant on the top roof: a lift motor room over the core (or the stair bay) and a few units.
	var plant_bay := core if core.x >= 0 else _first_bay(top_m, nx, nz)
	var pb := Rect2(float(cx[plant_bay.x]) + CW / 2 + 0.4, float(cz[plant_bay.y]) + CW / 2 + 0.4,
		float(cx[plant_bay.x + 1]) - float(cx[plant_bay.x]) - CW - 0.8, float(cz[plant_bay.y + 1]) - float(cz[plant_bay.y]) - CW - 0.8)
	b.with_mat("concrete", func(): b.box("block", pb.position.x, roof, pb.position.y, minf(2.6, pb.size.x), 2.2, minf(2.2, pb.size.y)))
	var units := rng.randi_range(1, 3)
	b.with_mat("steel", func():
		for k in units:
			var ux := pb.position.x + 2.9 + k * 1.5
			if ux + 1.2 < pb.end.x:
				b.box("block", ux, roof, pb.position.y + 0.2, 1.2, 0.85, 0.9))
	# Foundations: a raft on piles under the core, pile caps under a tall frame's columns, pads under a low one's.
	var solid := Rect2()
	if core.x >= 0:
		Towers.core_raft(b, core_r.position.x, core_r.position.y, core_r.size.x, core_r.size.y)
		solid = core_r.grow(0.6)
	if levels == 0:
		var m0: Array = masks[0]
		var made: Array = []
		for i in nx + 1:
			for j in nz + 1:
				if not node_on.call(m0, i, j):
					continue
				var pad := 0.5 if S >= 8 else 0.4
				var q := Rect2(float(cx[i]) - CW / 2 - pad, float(cz[j]) - CW / 2 - pad, CW + 2 * pad, CW + 2 * pad)
				if q.intersects(solid) or made.any(func(o: Rect2): return o.intersects(q)):
					continue
				made.append(q)
				if S >= 8:
					b.foundation = "piles"
					Members.pile_cap(b, q.position.x, q.position.y, q.size.x, q.size.y)
				else:
					Buildings.footing(b, q.position.x, q.position.y, q.size.x, q.size.y)
		if S < 8 and core.x < 0:
			b.foundation = "pads"
	var render: int = P.get("render", -1)
	if render >= 0:
		for p in b.pieces:
			if p.mat == "concrete" and p.pos.y > 0.0 and not p.trim and p.kind == "block" and p.role in ["infill", ""]:
				p.paint = render
	# Fins up the front on the column lines, fixed to the slab edges.
	var fins: String = P.get("fins", "")
	if fins != "":
		b.with_mat(fins, func():
			for s in range(1, S):
				for i in nx + 1:
					if node_on.call(masks[s], i, nz) and _front_edge(masks[s], i, nz, nx):
						Buildings.trim(b, "+z", D / 2, float(cx[i]) - 0.06, float(cx[i]) + 0.06, storey.call(s), height.call(s), 0.4))
	# The rooms: each storey's bays inside its outer walls, the stair in a bay that every storey has, clear of the core.
	var inset := 0.05 + (WALL if P.get("walled", false) else 0.0)
	var floors: Array = []
	var shapes: Array = []
	for s in S:
		var m: Array = masks[s]
		floors.append({"y0": storey.call(s), "h": height.call(s), "ground": s == 0})
		var rects: Array = []
		for i in nx:
			for j in nz:
				if m[i][j]:
					rects.append(_bay_rect(m, i, j, nx, nz, cx, cz, CW, inset, has))
		# The core's shaft is no one's floor: rooms are planned round it.
		if core.x >= 0:
			rects = Generator.subtract_all(rects, [core_r.grow(0.1)]).filter(func(r: Rect2): return r.size.x >= 0.8 and r.size.y >= 0.8)
		shapes.append(rects)
	var sb := _first_bay(top_m, nx, nz, core)
	var sr := _bay_rect(masks[0], sb.x, sb.y, nx, nz, cx, cz, CW, inset, has)
	var stair := Rect2(sr.position.x, sr.position.y, minf(3.4, sr.size.x - 0.6), minf(2.6, sr.size.y - 0.6))
	if core.x < 0 or not stair.intersects(core_r.grow(0.3)):
		Interiors.fit_out(b, {"kind": "shaped", "W": W, "D": D, "wall": 0.3, "xs": cx, "zs": cz, "col": CW,
			"floors": floors, "beam": BD, "core": core_r, "front": "+z", "shapes": shapes, "stair": stair})
	Buildings.fixtures(b, "panel", 3.2, 0.55, P.get("lights", 220))
	return {"structure": b.finish(P.name, P.label), "size": Vector3(W, roof + 2.2, D), "drop_y": G + T + 1.2,
		"kind": P.kind, "storeys": S, "basement": levels, "frame": P.get("frame_name", "")}


## The first bay (lowest i, then lowest j) present in mask m, other than avoid.
static func _first_bay(m: Array, nx: int, nz: int, avoid := Vector2i(-1, -1)) -> Vector2i:
	for i in nx:
		for j in nz:
			if m[i][j] and Vector2i(i, j) != avoid:
				return Vector2i(i, j)
	return Vector2i(0, 0)


static func _front_edge(m: Array, i: int, j: int, nx: int) -> bool:
	return (i > 0 and m[i - 1][j - 1]) or (i < nx and m[i][j - 1])


## A bay's floor inside the walls round it: to the column lines it shares with the bays beside it, inset from the
## outer edges it doesn't.
static func _bay_rect(m: Array, i: int, j: int, nx: int, nz: int, cx: Array, cz: Array, CW: float, inset: float, has: Callable) -> Rect2:
	var x0: float = float(cx[i]) + (0.0 if has.call(m, i - 1, j) else inset - CW / 2)
	var x1: float = float(cx[i + 1]) - (0.0 if has.call(m, i + 1, j) else inset - CW / 2)
	var z0: float = float(cz[j]) + (0.0 if has.call(m, i, j - 1) else inset - CW / 2)
	var z1: float = float(cz[j + 1]) - (0.0 if has.call(m, i, j + 1) else inset - CW / 2)
	return Rect2(x0, z0, x1 - x0, z1 - z0)


## A floor over a storey's bays, cut so a panel lies over each column line (as more_buildings.gd's _bay_slab), in
## deck_mat: concrete, or cross-laminated timber panels.
static func slab(b: Structure.Builder, W: float, D: float, y: float, T: float, cx: Array, cz: Array, xs: Array, zs: Array, CW: float, n: int, mask: Array, deck_mat: String) -> void:
	var cuts := func(ls: Array, half: float) -> Array:
		var out: Array = [-half, half]
		for k in ls.size():
			out.append(float(ls[k]) - CW / 2)
			out.append(float(ls[k]) + CW / 2)
			if k < ls.size() - 1:
				for q in range(1, n):
					var a: float = float(ls[k]) + CW / 2
					var e: float = float(ls[k + 1]) - CW / 2
					out.append(a + q * (e - a) / n)
		out = out.map(func(v): return clampf(v, -half, half))
		out.sort()
		var clean: Array = []
		for v in out:
			if clean.is_empty() or v - clean[-1] > 0.02:
				clean.append(v)
		return clean
	var ux: Array = cuts.call(cx, W / 2)
	var uz: Array = cuts.call(cz, D / 2)
	var nxb := xs.size() - 1
	var nzb := zs.size() - 1
	var inside := func(x: float, z: float) -> bool:
		for i in nxb:
			for j in nzb:
				if mask[i][j]:
					var x0: float = float(cx[i]) - (CW / 2 if i == 0 or not mask[i - 1][j] else 0.0)
					var x1: float = float(cx[i + 1]) + (CW / 2 if i == nxb - 1 or not mask[i + 1][j] else 0.0)
					var z0: float = float(cz[j]) - (CW / 2 if j == 0 or not mask[i][j - 1] else 0.0)
					var z1: float = float(cz[j + 1]) + (CW / 2 if j == nzb - 1 or not mask[i][j + 1] else 0.0)
					if x >= x0 - 0.001 and x <= x1 + 0.001 and z >= z0 - 0.001 and z <= z1 + 0.001:
						return true
		return false
	Members.member(b, "deck", func(): b.with_mat(deck_mat, func():
		for i in ux.size() - 1:
			for j in uz.size() - 1:
				if inside.call((float(ux[i]) + float(ux[i + 1])) / 2, (float(uz[j]) + float(uz[j + 1])) / 2):
					b.box("board", ux[i], y, uz[j], ux[i + 1] - ux[i], T, uz[j + 1] - uz[j])), "cast" if deck_mat == "concrete" else "")


## One braced bay on each face of a storey, set round like a pinwheel so they resist a push from any side: the face
## toward -z braces its first bay, +z its last, -x its last, +x its first. A face is the outer edge of a storey's bays
## (a setback storey braces its own faces, on bays the storey below has too, so each brace lands on one beneath it).
## The stair's bay is never braced, so its door and flights stay clear.
static func _braces(b: Structure.Builder, kind: String, m: Array, nx: int, nz: int, cx: Array, cz: Array, CW: float, y0: float, y1: float, stair := Vector2i(-1, -1)) -> void:
	var edge := func(i: int, j: int, di: int, dj: int) -> bool:
		var ni := i + di
		var nj := j + dj
		return m[i][j] and (ni < 0 or nj < 0 or ni >= nx or nj >= nz or not m[ni][nj])
	var picks: Array = []
	# -z face: lowest i with an edge on the -z side, at the lowest j for that face.
	for dir in [[0, -1], [0, 1], [-1, 0], [1, 0]]:
		var best := Vector2i(-1, -1)
		for i in nx:
			for j in nz:
				# Not across the stair's bay, whose door and flights it would block, where the face has another.
				if not edge.call(i, j, dir[0], dir[1]) or Vector2i(i, j) == stair:
					continue
				if best.x < 0:
					best = Vector2i(i, j)
					continue
				match dir:
					[0, -1]:
						if j < best.y or (j == best.y and i < best.x): best = Vector2i(i, j)
					[0, 1]:
						if j > best.y or (j == best.y and i > best.x): best = Vector2i(i, j)
					[-1, 0]:
						if i < best.x or (i == best.x and j > best.y): best = Vector2i(i, j)
					[1, 0]:
						if i > best.x or (i == best.x and j < best.y): best = Vector2i(i, j)
		if best.x >= 0:
			picks.append([dir, best])
	for p in picks:
		var dir: Array = p[0]
		var bay: Vector2i = p[1]
		var along_x: bool = dir[0] == 0
		var line: float
		var u0: float
		var u1: float
		if along_x:
			line = float(cz[bay.y + (1 if dir[1] > 0 else 0)])
			u0 = float(cx[bay.x]) + CW / 2 + 0.04
			u1 = float(cx[bay.x + 1]) - CW / 2 - 0.04
		else:
			line = float(cx[bay.x + (1 if dir[0] > 0 else 0)])
			u0 = float(cz[bay.y]) + CW / 2 + 0.04
			u1 = float(cz[bay.y + 1]) - CW / 2 - 0.04
		var inward := -float(dir[0] + dir[1])
		var plane := line + inward * BRACE_IN
		if kind == "x":
			Members.x_brace(b, along_x, plane, u0, u1, y0, y1, BRACE_SEC, inward)
		else:
			Members.chevron(b, along_x, plane, u0, u1, y0, y1, BRACE_SEC)


## The skin round a storey's outer edges: curtain glass between the columns, hung off the floors, or infill walls
## (brick, block or precast) flush with the columns' outer faces with windows in them, stopping just under the girder
## over them so the frame never rests on them. The street-level storey's front has a glazed entrance in the middle bay.
static func _skin(b: Structure.Builder, P: Dictionary, s: int, m: Array, nx: int, nz: int, cx: Array, cz: Array, CW: float, BD: float, y0: float, h: float, has: Callable) -> void:
	var sk: Dictionary = P.skin.call(s)
	var mid := nx / 2
	for i in nx:
		for j in nz:
			if not m[i][j]:
				continue
			for e in [[0, 1], [0, -1], [1, 0], [-1, 0]]:
				if has.call(m, i + e[0], j + e[1]):
					continue
				var along_x: bool = e[0] == 0
				var u0: float = (float(cx[i]) if along_x else float(cz[j])) + CW / 2
				var u1: float = (float(cx[i + 1]) if along_x else float(cz[j + 1])) - CW / 2
				var line: float
				if along_x:
					line = float(cz[j + 1]) if e[1] > 0 else float(cz[j])
				else:
					line = float(cx[i + 1]) if e[0] > 0 else float(cx[i])
				var outward: float = float(e[0] + e[1])
				var w := u1 - u0
				if sk.type == "curtain":
					Generator._curtain(b, along_x, line - 0.05, u0, u1, y0, h - BD - 0.03, 2 if w < 4.6 else 3)
					continue
				var plane := line + CW / 2 - WALL if outward > 0 else line - CW / 2
				var hh := h - BD - 0.05
				var ops: Array = []
				var door: bool = s == 0 and along_x and e[1] > 0 and i == mid
				if door:
					ops = [[u0 + w / 2 - 1.0, u0 + w / 2 + 1.0, 0.0, minf(2.6, hh - 0.4), "window"]]
				else:
					var g := clampf(w * float(sk.ratio), 0.9, w - 0.5)
					var sill: float = sk.sill
					ops = [[u0 + (w - g) / 2, u0 + (w + g) / 2, sill, minf(hh - 0.4, sill + 1.7) if s == 0 else hh - 0.45, "window"]]
				MoreBuildings.wall(b, sk.mat, along_x, plane, u0, u1, y0, hh, WALL, ops, false, hh / 3.0, 1.5, sk.get("lintel", "steel"))


## Parapets round the parts of a storey's roof that the storey above leaves open (as shaped() builds them).
static func _parapets(b: Structure.Builder, pm: String, s: int, S: int, masks: Array, nx: int, nz: int, cx: Array, cz: Array, CW: float, deck: float, has: Callable, node_on: Callable) -> void:
	var m: Array = masks[s]
	var above: Array = masks[s + 1] if s < S - 1 else []
	var last := s == S - 1
	b.with_mat(pm, func():
		for i in nx:
			for j in nz:
				if not m[i][j] or (not last and above[i][j]):
					continue
				for e in [[0, 1], [0, -1], [1, 0], [-1, 0]]:
					if has.call(m, i + e[0], j + e[1]):
						continue
					var along_x: bool = e[0] == 0
					var a: float = (float(cx[i]) if along_x else float(cz[j])) + CW / 2
					var z: float = (float(cx[i + 1]) if along_x else float(cz[j + 1])) - CW / 2
					var n0 := [i, j + (1 if e[1] > 0 else 0)] if along_x else [i + (1 if e[0] > 0 else 0), j]
					var n1 := [i + 1, j + (1 if e[1] > 0 else 0)] if along_x else [i + (1 if e[0] > 0 else 0), j + 1]
					if along_x and (last or not node_on.call(above, n0[0], n0[1])):
						a -= CW / 2
					if along_x and (last or not node_on.call(above, n1[0], n1[1])):
						z += CW / 2
					var line: float = (float(cz[j + 1]) if e[1] > 0 else float(cz[j])) if along_x else (float(cx[i + 1]) if e[0] > 0 else float(cx[i]))
					var outward: float = float(e[0] + e[1])
					var t := 0.25
					var plane := line + CW / 2 - t if outward > 0 else line - CW / 2
					# In lengths of at most 1.6 m (coping-stone lengths), each sitting on the slab under it, so a
					# long run is not one stiff beam bending where the slab under it sags.
					var k := maxi(1, ceili((z - a) / 1.6))
					for q in k:
						var u := a + q * (z - a) / k
						if along_x:
							b.box("block", u, deck, plane, (z - a) / k, 0.95, t)
						else:
							b.box("block", plane, deck, u, t, 0.95, (z - a) / k))


## Masks for S storeys: the same base plan on every storey, with each later rule taking bays away from that storey up.
## rules: [[from storey, Callable(mask) that clears bays]], applied in order, so a storey keeps every bay the one under
## it lost.
static func stack(base: Array, S: int, rules: Array) -> Array:
	var out: Array = []
	for s in S:
		var m: Array = base.map(func(r): return r.duplicate())
		for rule in rules:
			if s >= int(rule[0]):
				rule[1].call(m)
		out.append(m)
	return out


# ------------------------------------------------------------------ the kinds

static func build(kind: String, at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	match kind:
		"slab_block":
			return slab_block(at, lot, detail, id_base, rng, name)
		"podium_tower":
			return podium_tower(at, lot, detail, id_base, rng, name)
		"courtyard":
			return courtyard(at, lot, detail, id_base, rng, name)
		"braced_tower":
			return braced_tower(at, lot, detail, id_base, rng, name)
		"flats_block":
			return flats_block(at, lot, detail, id_base, rng, name)
		"mixed_use":
			return mixed_use(at, lot, detail, id_base, rng, name)
		"timber_tower":
			return timber_tower(at, lot, detail, id_base, rng, name)
		"mill":
			return Mill.build(at, lot, detail, id_base, rng, name)
	return slab_block(at, lot, detail, id_base, rng, name)


static func _curtain_skin(_s: int) -> Dictionary:
	return {"type": "curtain"}


## A mid-century office slab: a long, narrow concrete frame round a concrete core of stair and lift walls, nine to
## fifteen storeys of curtain glass, sometimes a set-back penthouse storey, and fins on some. The core keeps it square.
static func slab_block(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "rc_core_frame", Members.pick_redundancy(rng, "slab_block"), "piles")
	var bx := bays(rng, lot.x, 3.6, 5.2, 3, 4, "even")
	var bz := bays(rng, lot.y - 0.4, 4.2, 5.6, 2, 2, "even")
	var S := rng.randi_range(9, 15)
	var nx := bx.size()
	var nz := bz.size()
	var core := Vector2i(rng.randi_range(0, 1) * (nx - 1) if rng.randf() < 0.5 else nx / 2, rng.randi_range(0, nz - 1))
	var rules: Array = []
	if rng.randf() < 0.5:
		# A penthouse set back from both ends.
		rules.append([S - 1, func(m: Array):
			for j in nz:
				if core.x != 0: m[0][j] = false
				if core.x != nx - 1: m[nx - 1][j] = false])
	var masks := stack(full_mask(nx, nz), S, rules)
	var stone: String = Generator._pick(rng, ["precast", "granite", mat("marble", "sandstone")])
	return frame(b, rng, {"kind": "slab_block", "name": name, "label": "Curtain-wall office slab", "bx": bx, "bz": bz, "S": S,
		"G": snappedf(rng.randf_range(4.2, 5.0), 0.1), "H": snappedf(rng.randf_range(3.3, 3.7), 0.1), "T": 0.3,
		"frame": mat("concrete_hs", "concrete"), "deck": "concrete", "CW": 0.55, "BD": 0.5, "gj": "", "masks": masks, "core": core,
		"skin": _curtain_skin, "parapet": stone, "fins": Generator._pick(rng, ["", "aluminium", stone]),
		"frame_name": "concrete frame round a concrete core"})


## A podium of two or three storeys over the whole lot (shops behind glass or a stone base) with a tower on part of it,
## set back from the street, ten to eighteen storeys: a steel frame round a concrete core in the tower, the podium's
## columns carrying on up where the tower stands.
static func podium_tower(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "steel_core", Members.pick_redundancy(rng, "podium_tower"), "piles")
	var bx := bays(rng, lot.x, 3.6, 5.0, 3, 4, "random")
	var bz := bays(rng, lot.y - 0.4, 3.6, 4.6, 3, 3, "random")
	var nx := bx.size()
	var nz := bz.size()
	var S := rng.randi_range(11, 18)
	var pod := rng.randi_range(2, 3)
	# The tower over two by two bays (or two by three on a long lot), set back from the front.
	var tw := 2 if nx <= 3 else rng.randi_range(2, 3)
	var i0 := rng.randi_range(0, nx - tw)
	var j0 := 0
	var core := Vector2i(i0 + rng.randi_range(0, tw - 1), 0)
	var masks := stack(full_mask(nx, nz), S, [[pod, func(m: Array):
		for i in nx:
			for j in nz:
				m[i][j] = i >= i0 and i < i0 + tw and j >= j0 and j < j0 + 2]])
	var base_mat: String = Generator._pick(rng, ["granite", "precast", mat("marble", "sandstone"), "brick_dark"])
	var skin := func(s: int) -> Dictionary:
		if s < pod and s > 0:
			return {"type": "punched", "mat": base_mat, "ratio": 0.6, "sill": 0.9}
		return {"type": "curtain"}
	return frame(b, rng, {"kind": "podium_tower", "name": name, "label": "Tower on a %s podium" % _mat_word(base_mat), "bx": bx, "bz": bz, "S": S,
		"G": snappedf(rng.randf_range(4.4, 5.2), 0.1), "H": snappedf(rng.randf_range(3.4, 3.8), 0.1), "T": 0.3,
		"frame": "steel", "deck": "concrete", "CW": 0.5, "BD": 0.45, "gj": "bolted", "masks": masks, "core": core,
		"skin": skin, "parapet": base_mat, "fins": "", "frame_name": "steel frame round a concrete core"})


## A perimeter block round a courtyard (or round three sides of one, open at the back, on a shallow lot): a concrete
## frame five to eight storeys high with brick or precast walls and punched windows, balconies on the street front.
static func courtyard(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "rc_frame", Members.pick_redundancy(rng, "courtyard"), "pads")
	var bx := bays(rng, lot.x, 3.8, 5.4, 3, 4, "random")
	var bz := bays(rng, lot.y - 0.4, 3.6, 4.4, 3, 3, "even")
	var nx := bx.size()
	var nz := bz.size()
	var S := rng.randi_range(5, 8)
	var open_back := rng.randf() < 0.35
	var base := full_mask(nx, nz)
	for i in range(1, nx - 1):
		base[i][1] = false
		if open_back:
			base[i][0] = false
	var rules: Array = []
	if rng.randf() < 0.5:
		# The top storey set back from the street.
		rules.append([S - 1, func(m: Array):
			for i in nx:
				m[i][nz - 1] = m[i][nz - 1] and (i == 0 or i == nx - 1)])
	var masks := stack(base, S, rules)
	var walls: String = Generator._pick(rng, ["brick", "brick_buff", "brick_dark", "precast", mat("cinder_block", "concrete")])
	var ratio := rng.randf_range(0.4, 0.62)
	var skin := func(s: int) -> Dictionary:
		return {"type": "punched", "mat": walls, "ratio": ratio if s > 0 else 0.7, "sill": 0.9 if s > 0 else 0.3}
	return frame(b, rng, {"kind": "courtyard", "name": name, "label": "%s courtyard block" % _mat_word(walls).capitalize(), "bx": bx, "bz": bz, "S": S,
		"G": snappedf(rng.randf_range(3.6, 4.4), 0.1), "H": snappedf(rng.randf_range(3.0, 3.3), 0.1), "T": 0.28,
		"frame": "concrete", "deck": "concrete", "CW": 0.5, "BD": 0.45, "gj": "", "masks": masks, "skin": skin, "walled": true,
		"balconies": rng.randf() < 0.6, "parapet": walls if walls != "precast" else "precast",
		"render": Generator._pick(rng, Generator.RENDER) if walls == "concrete" else -1, "frame_name": "concrete frame, infill walls"})


## A steel tower kept square by braces in its outer bays (X or chevron, the braces showing through the glass), ten to
## seventeen storeys, simple bolted connections, set back once or twice as it rises.
static func braced_tower(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	var x := rng.randf() < 0.55
	Members.design(b, "steel_braced_x" if x else "steel_braced_chevron", Members.pick_redundancy(rng, "braced_tower"), "piles")
	var bx := bays(rng, lot.x, 4.0, 5.6, 3, 3, "even")
	var bz := bays(rng, lot.y - 0.4, 4.0, 5.6, 2, 2, "even")
	var nx := bx.size()
	var nz := bz.size()
	var S := rng.randi_range(10, 17)
	var t1 := rng.randi_range(S / 2, S - 3)
	var rules: Array = []
	match rng.randi_range(0, 2):
		0:
			rules.append([t1, func(m: Array):
				for j in nz: m[nx - 1][j] = false])
		1:
			rules.append([t1, func(m: Array):
				for j in nz: m[0][j] = false])
	var masks := stack(full_mask(nx, nz), S, rules)
	return frame(b, rng, {"kind": "braced_tower", "name": name, "label": "%s-braced steel tower" % ("X" if x else "Chevron"), "bx": bx, "bz": bz, "S": S,
		"G": snappedf(rng.randf_range(4.4, 5.0), 0.1), "H": snappedf(rng.randf_range(3.4, 3.8), 0.1), "T": 0.3,
		"frame": "steel", "deck": "concrete", "CW": 0.5, "BD": 0.45, "gj": "bolted", "masks": masks,
		"brace": "x" if x else "chevron", "skin": _curtain_skin, "parapet": "aluminium", "basement_ok": false,
		"frame_name": "steel frame, %s braces" % ("X" if x else "chevron")})


## A block of flats on a concrete frame with concrete cross walls between the flats (the walls carry the floors and keep
## it square across its depth), seven to twelve storeys, a corridor bay down the middle, balconies on the front, the top
## storeys set back.
static func flats_block(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "rc_crosswall", Members.pick_redundancy(rng, "flats_block"), "piles")
	var bx := bays(rng, lot.x, 3.4, 4.6, 3, 4, "even")
	var bz := bays(rng, lot.y - 1.6, 3.4, 4.4, 3, 3, "corridor")
	var nx := bx.size()
	var nz := bz.size()
	var S := rng.randi_range(7, 12)
	var cross: Array = []
	for i in range(1, nx):
		if i % 2 == 1 or rng.randf() < 0.5:
			cross.append(i)
	var rules: Array = []
	var t1 := rng.randi_range(S - 3, S - 1)
	if rng.randf() < 0.6:
		rules.append([t1, func(m: Array):
			for i in nx: m[i][nz - 1] = false])
	var masks := stack(full_mask(nx, nz), S, rules)
	var walls: String = Generator._pick(rng, ["brick", "brick_buff", "precast", "precast", mat("cinder_block", "concrete")])
	var ratio := rng.randf_range(0.45, 0.65)
	var skin := func(s: int) -> Dictionary:
		return {"type": "punched", "mat": walls, "ratio": ratio if s > 0 else 0.7, "sill": 0.9 if s > 0 else 0.3}
	return frame(b, rng, {"kind": "flats_block", "name": name, "label": "%s flats" % _mat_word(walls).capitalize(), "bx": bx, "bz": bz, "S": S,
		"G": snappedf(rng.randf_range(3.4, 4.0), 0.1), "H": snappedf(rng.randf_range(2.9, 3.2), 0.1), "T": 0.25,
		"frame": "concrete", "deck": "concrete", "CW": 0.45, "BD": 0.4, "gj": "", "masks": masks, "cross": cross, "skin": skin,
		"walled": true, "balconies": true, "parapet": walls, "basement_ok": false, "frame_name": "concrete frame, cross walls"})


## Shops behind glass at street level with flats over them on a concrete frame, five to nine storeys of brick or
## precast with punched windows, the top one or two set back from the front, a corner bay cut back on some.
static func mixed_use(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "rc_frame", Members.pick_redundancy(rng, "mixed_use"), "pads")
	var bx := bays(rng, lot.x, 3.8, 5.4, 3, 4, "random")
	var bz := bays(rng, lot.y - 0.4, 4.0, 5.6, 2, 3, "random")
	var nx := bx.size()
	var nz := bz.size()
	var S := rng.randi_range(5, 9)
	var base := full_mask(nx, nz)
	if rng.randf() < 0.35:
		base[nx - 1][nz - 1] = false
	var rules: Array = []
	var t1 := rng.randi_range(S - 2, S - 1)
	rules.append([t1, func(m: Array):
		for i in nx: m[i][nz - 1] = false])
	if nz >= 3 and rng.randf() < 0.4:
		rules.append([S - 1, func(m: Array):
			for i in nx: m[i][nz - 2] = m[i][nz - 2] and i < nx - 1])
	var masks := stack(base, S, rules)
	var walls: String = Generator._pick(rng, ["brick", "brick_buff", "brick_dark", "precast", "concrete", mat("terracotta", "brick")])
	var ratio := rng.randf_range(0.42, 0.6)
	var skin := func(s: int) -> Dictionary:
		if s == 0:
			return {"type": "curtain"}
		return {"type": "punched", "mat": walls, "ratio": ratio, "sill": 0.9}
	return frame(b, rng, {"kind": "mixed_use", "name": name, "label": "Shops and flats in %s" % _mat_word(walls), "bx": bx, "bz": bz, "S": S,
		"G": snappedf(rng.randf_range(4.2, 4.8), 0.1), "H": snappedf(rng.randf_range(3.0, 3.3), 0.1), "T": 0.28,
		"frame": "concrete", "deck": "concrete", "CW": 0.5, "BD": 0.45, "gj": "", "masks": masks, "skin": skin, "walled": true,
		"balconies": rng.randf() < 0.5, "parapet": walls, "render": Generator._pick(rng, Generator.RENDER) if walls == "concrete" else -1,
		"frame_name": "concrete frame, shops below"})


## A mass-timber tower: glulam columns and girders, cross-laminated timber floors, a concrete core of stair and lift walls
## keeping it square, seven to eleven storeys behind glass with timber fins.
static func timber_tower(at: Vector2, lot: Vector2, detail: int, id_base: int, rng: RandomNumberGenerator, name: String) -> Dictionary:
	var b := Structure.Builder.new(at, id_base, detail)
	Members.design(b, "timber_core", Members.pick_redundancy(rng, "timber_tower"), "piles")
	var bx := bays(rng, lot.x, 3.6, 4.8, 3, 4, "even")
	var bz := bays(rng, lot.y - 0.4, 3.6, 4.8, 2, 3, "even")
	var nx := bx.size()
	var nz := bz.size()
	var S := rng.randi_range(7, 11)
	var core := Vector2i(nx / 2, 0)
	var rules: Array = []
	if rng.randf() < 0.5:
		var t1 := rng.randi_range(S - 3, S - 1)
		rules.append([t1, func(m: Array):
			m[0][nz - 1] = false
			m[nx - 1][nz - 1] = false])
	var masks := stack(full_mask(nx, nz), S, rules)
	var glulam := mat("glulam", "wood")
	return frame(b, rng, {"kind": "timber_tower", "name": name, "label": "Mass-timber tower", "bx": bx, "bz": bz, "S": S,
		"G": snappedf(rng.randf_range(4.0, 4.6), 0.1), "H": snappedf(rng.randf_range(3.1, 3.4), 0.1), "T": 0.24,
		"frame": glulam, "deck": mat("clt", "wood"), "CW": 0.55, "BD": 0.55, "gj": "bolted", "masks": masks, "core": core,
		"skin": _curtain_skin, "parapet": "aluminium", "fins": glulam, "frame_name": "glulam frame and timber floors round a concrete core"})


static func _mat_word(m: String) -> String:
	return {"brick": "red brick", "brick_buff": "yellow brick", "brick_dark": "dark brick", "precast": "precast", "concrete": "rendered",
		"granite": "granite", "sandstone": "stone", "limestone": "limestone", "cmu": "block", "terracotta": "terracotta"}.get(m, m)
