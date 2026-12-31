class_name Foundations
extends RefCounted
## Foundations built for the ground they stand on (Ground). The builders lay a footing or a pile cap under every column
## and a strip under every bearing wall, as before; once a building is finished, adapt() makes them what its site
## calls for (Ground.choose): spread footings bearing on the ground where it is strong enough near the surface, or pile
## caps on groups of piles (or one large caisson each, under a tower's columns) where it is not. Under a basement,
## basement() lays the raft itself: bearing straight on rock or dense ground, or carried on piles that go down to rock
## or into the firm layer, two by two under every column and one more under any stretch of raft between them. Those
## piles are real pieces: the raft stands on them, so both structural checks carry the basement's columns down through
## the raft into each pile and the pile into the ground at its toe, and a pile that crushes, plunges into the ground or
## is pulled out (Soil) takes its share of the raft with it.
##
## The piles under a street-level building's pile caps are not pieces: its columns stand on the street as before, and
## Soil works the load each column brings down out over the piles under its cap (a rigid cap on a pile group: the load
## shared by the piles' positions about its centre), draws them, and lets the cap go when they give.

## The site the buildings being built stand on (set by Generator for each map).
static var site := Ground.CLASSIC

## The raft's piles, two by two under each column: their spacing (m, centre to centre, three diameters) and how far a
## pile's centre keeps from the raft's edge.
const GROUP_SPACING := 1.5
const EDGE := 0.35
## The pile caps under a basement raft: how deep (m, under the raft) and half their width round the column.
const CAP := 1.0
const CAP_HALF := 1.15


## The building is finished: makes its footings and pile caps what its site calls for, and records which (s.foundation).
## A building with a basement already has its raft (basement()). Returns the foundation kind.
static func adapt(s: Structure, storeys: int, basement_levels: int, tower := false) -> String:
	if basement_levels > 0 and s.foundation in ["raft", "piled_raft"]:
		return s.foundation
	var kind := Ground.choose(site, storeys, 0, tower)
	var piled := Ground.piled(kind)
	var any := false
	for p in s.pieces:
		if not p.bolted or p.pos.y > 0.0 or not (p.role in ["footing", "pile_cap"]):
			continue
		any = true
		if piled and p.role == "footing":
			p.role = "pile_cap"
			if p.rebar == float(Members.REBAR.footing):
				p.rebar = float(Members.REBAR.pile_cap)
		elif not piled and p.role == "pile_cap":
			p.role = "footing"
			if p.rebar == float(Members.REBAR.pile_cap):
				p.rebar = float(Members.REBAR.footing)
	if any:
		s.foundation = kind
	return kind


## A basement's foundation under a pit W by D (centred on the building), whose lowest floor is at `bottom` (m, negative).
## Columns stand at cxs by czs (centre lines). Lays the raft (`raft` thick under the whole pit, a cell round each
## column), and where the site calls for it a pile cap under each cell on four piles. b.ground is left at the raft's
## underside, as before; a raft on piles is then marked as standing on its caps, and the caps on their piles, rather
## than on the ground. levels: how many basement storeys; storeys: the building's storeys above the street.
static func basement(b: Structure.Builder, W: float, D: float, bottom: float, raft: float, cxs: Array, czs: Array, levels: int, storeys: int) -> void:
	var kind := Ground.choose(site, storeys, levels)
	b.foundation = kind
	var under := bottom - raft
	var cells: Array[Structure.Piece] = []
	var caps: Array[Structure.Piece] = []
	# The raft in cells, one round each column: split halfway between the column lines, so each column stands at the
	# middle of its own cell over its own pile group, and a cell bears on its piles evenly rather than off one corner.
	var bx := _bounds(cxs, W)
	var bz := _bounds(czs, D)
	b.with_mat("concrete", func():
		Members.member(b, "raft", func():
			for i in bx.size() - 1:
				for j in bz.size() - 1:
					cells.append(b.box("block", bx[i], under, bz[j], bx[i + 1] - bx[i], raft, bz[j + 1] - bz[j], -1.0, true)))
		if kind != "piled_raft":
			return
		# Under each column a pile cap, thickening the raft under its cell, on a group of four piles going down from it
		# to the site's toe (to rock where it is in reach). The cell bears squarely on its cap and the cap on its piles,
		# so the column's load goes down through them rather than sideways along the raft.
		var toe := maxf(Ground.pile_toe(site, true), -(under - CAP) + 6.0)
		var length := toe + (under - CAP)
		var ps := Ground.RAFT_PILE
		for i in bx.size() - 1:
			for j in bz.size() - 1:
				var cell := Rect2(bx[i], bz[j], bx[i + 1] - bx[i], bz[j + 1] - bz[j])
				var col := _column_in(cell, cxs, czs)
				var r := Rect2(col - Vector2(CAP_HALF, CAP_HALF), Vector2(2 * CAP_HALF, 2 * CAP_HALF))
				# Wide enough to reach under the cell's middle (a cell at the edge has its column off to one side),
				# inside the cell so no two caps touch.
				r = r.merge(Rect2(cell.get_center() - Vector2(0.3, 0.3), Vector2(0.6, 0.6)))
				r = r.intersection(cell.grow(-0.05))
				if r.size.x < 0.8 or r.size.y < 0.8:
					continue
				caps.append(b_cap(b, r, under))
				var at: Array[Vector2] = []
				for dx in [-0.5, 0.5]:
					for dz in [-0.5, 0.5]:
						var q := Vector2(clampf(col.x + dx * GROUP_SPACING, r.position.x + 0.3, r.end.x - 0.3),
							clampf(col.y + dz * GROUP_SPACING, r.position.y + 0.3, r.end.y - 0.3))
						_add_pile(at, q)
				Members.member(b, "pile", func():
					for q in at:
						b.box("post", q.x - ps / 2, under - CAP - length, q.y - ps / 2, ps, length, ps, -1.0, true)))
	# The raft stands on its pile caps and the caps on their piles, not on the ground: the checks carry it down through
	# them.
	if kind == "piled_raft":
		for c in cells:
			c.anchored = false
		for c in caps:
			c.anchored = false


## A pile cap under a basement raft, over rect r (x and z), its top against the raft's underside at `under`.
static func b_cap(b: Structure.Builder, r: Rect2, under: float) -> Structure.Piece:
	var made: Array[Structure.Piece] = []
	Members.member(b, "pile_cap", func():
		made.append(b.box("block", r.position.x, under - CAP, r.position.y, r.size.x, CAP, r.size.y, -1.0, true)))
	return made[0]


## The column line crossing inside a cell (its middle if none is).
static func _column_in(cell: Rect2, cxs: Array, czs: Array) -> Vector2:
	var best := cell.get_center()
	var near := INF
	for x in cxs:
		for z in czs:
			var q := Vector2(float(x), float(z))
			if cell.has_point(q) and q.distance_to(cell.get_center()) < near:
				near = q.distance_to(cell.get_center())
				best = q
	return best


## Where the raft's cells meet along one side: its edges, and halfway between each pair of column lines.
static func _bounds(lines: Array, width: float) -> PackedFloat32Array:
	var c: Array = lines.duplicate()
	c.sort()
	var out := PackedFloat32Array([-width / 2])
	for k in range(1, c.size()):
		var m := (float(c[k - 1]) + float(c[k])) / 2.0
		if m > out[out.size() - 1] + 0.5 and m < width / 2 - 0.5:
			out.append(m)
	out.append(width / 2)
	return out


## Adds a pile at q unless one already stands within a pile's spacing of it (the groups of neighbouring columns meet).
static func _add_pile(at: Array[Vector2], q: Vector2) -> void:
	for o in at:
		if o.distance_to(q) < Ground.RAFT_PILE * 2.4:
			return
	at.append(q)


## The piles under a street-level pile cap sx by sz (m), as offsets from its centre, and their size: the most piles of
## size d that fit under it at three diameters apart with EDGE to its sides, at least `need` of them where they fit
## (two and a half diameters apart, then). kind "caissons": one large shaft under a square cap, a row of them under a
## long one.
static func layout(sx: float, sz: float, kind: String, need := 0) -> Dictionary:
	var d := Ground.PILE_D
	if kind == "caissons":
		d = clampf(minf(sx, sz) - 0.5, 1.0, Ground.CAISSON_D)
		var nx := maxi(1, floori(sx / (d * 2.5)))
		var nz := maxi(1, floori(sz / (d * 2.5)))
		return {"d": d, "at": _grid(sx, sz, nx, nz, d)}
	var best := []
	for gap in [3.0, 2.5]:
		var nx := maxi(1, floori((sx - 2.0 * EDGE - d) / (gap * d)) + 1)
		var nz := maxi(1, floori((sz - 2.0 * EDGE - d) / (gap * d)) + 1)
		best = _grid(sx, sz, nx, nz, d)
		if best.size() >= need:
			break
	return {"d": d, "at": best}


static func _grid(sx: float, sz: float, nx: int, nz: int, d: float) -> Array:
	var out := []
	var ex := maxf(sx / 2.0 - EDGE - d / 2.0, 0.0)
	var ez := maxf(sz / 2.0 - EDGE - d / 2.0, 0.0)
	for i in nx:
		for j in nz:
			var x := 0.0 if nx == 1 else lerpf(-ex, ex, float(i) / (nx - 1))
			var z := 0.0 if nz == 1 else lerpf(-ez, ez, float(j) / (nz - 1))
			out.append(Vector2(x, z))
	return out


## The roles of the foundation members.
const ROLES := ["footing", "pile_cap", "raft", "pile", "grade_beam", "retaining_wall"]

## A piece that stands on what is under it even though it is fixed in the ground (bolted): a raft on its pile caps,
## a pile cap under a raft on its piles. The
## structural checks take it as grounded only if it bears on the ground itself (anchored).
static func carried(p: Structure.Piece) -> bool:
	return (p.role == "raft" or p.role == "pile_cap") and not p.anchored
