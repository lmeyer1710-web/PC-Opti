class_name Members
extends RefCounted
## The parts a real building is put together from, each a member of its own with its own role, and the connections
## between them. A footing or pile cap in the ground, columns standing on it, girders framing into the columns, beams
## framing into the girders, joists on the beams, the deck on top; braces across a bay or a shear wall or core to keep
## it square; masonry either carrying the floors (a bearing wall) or only filling the frame (infill); timber studs with
## sheathing nailed on. The builders (buildings.gd, generator.gd) call these, so a new kind of building gets the same
## parts. Each piece keeps its role, the member it belongs to and how that member is fixed to the next (Structure.Piece);
## when the building is finished every joint between two pieces gets a connection type (connect_joints), and the solver
## gives each type its own strength, so a connection can let go on its own while both members stay whole.

## The connections, by how they are made. shear: tonnes per square metre of joint face it passes sideways before it
## slips or its bolts shear (-1: as strong as the weaker piece's own material, the old behaviour). moment: the share of
## the member's bending strength it keeps at the root of an overhang: a welded or cast joint keeps it all, a bolted
## shear tab only a part, a beam sitting on a seat none (it just slides off its seat when nothing holds the far end).
## tension: tonnes per square metre it holds pulling straight apart (what hangs from it), 0 for a seat.
## continuous: inside one member (the steel or concrete itself). cast: concrete poured together, the bars running
## through. contact: pieces that only touch (furniture, dressing, the old buildings), as strong as their material.
const JOINTS := {
	"contact": {"shear": -1.0, "moment": 1.0, "tension": -1.0},
	"continuous": {"shear": -1.0, "moment": 1.0, "tension": -1.0},
	"cast": {"shear": -1.0, "moment": 1.0, "tension": -1.0},
	"welded": {"shear": 2600.0, "moment": 1.0, "tension": 2200.0},
	"bolted": {"shear": 1400.0, "moment": 0.45, "tension": 900.0},
	"bearing": {"shear": 900.0, "moment": 0.0, "tension": 0.0},
	"mortar": {"shear": -1.0, "moment": 1.0, "tension": 4.0},
	"nailed": {"shear": 70.0, "moment": 0.35, "tension": 25.0},
}
## Index order of JOINTS (Piece.joints holds these indices; the solver reads them as numbers).
const JOINT_NAMES := ["contact", "continuous", "cast", "welded", "bolted", "bearing", "mortar", "nailed"]

## Roles that are part of the frame carrying the building's weight down. Infill never holds one of these up.
const FRAME := ["column", "girder", "beam", "joist", "deck", "brace", "shear_wall", "bearing_wall", "footing", "pile_cap", "stud"]
const ROLES := ["column", "girder", "beam", "joist", "deck", "brace", "shear_wall", "infill", "bearing_wall", "stud", "sheathing", "footing", "pile_cap"]


## Runs f with every piece it makes counted as one new member of the given role, fixed to the rest with joint ("" for
## the role's usual connection). Returns the member's number.
static func member(b: Structure.Builder, role: String, f: Callable, joint := "") -> int:
	var old := [b.role, b.member, b.joint]
	b.role = role
	b.member = b.members
	b.members += 1
	b.joint = joint
	f.call()
	var m := b.member
	b.role = old[0]
	b.member = old[1]
	b.joint = old[2]
	return m


## A spread footing: a concrete pad (or strip) under a column or wall, below the street, bolted to the ground. The bottom
## of every load path; it is never blown out or moved.
static func footing(b: Structure.Builder, x: float, z: float, sx: float, sz: float, depth := 0.8) -> void:
	member(b, "footing", func(): b.with_mat("concrete", func(): b.box("block", x, -depth, z, sx, depth, sz, -1.0, true)))


## A pile cap: the thick concrete block that gathers a group of piles under a column where the ground is soft. The piles
## go on down into the ground (the ground holds them, so they are not modelled as pieces); the cap is bolted to it.
static func pile_cap(b: Structure.Builder, x: float, z: float, sx: float, sz: float, depth := 1.1) -> void:
	member(b, "pile_cap", func(): b.with_mat("concrete", func(): b.box("block", x, -depth, z, sx, depth, sz, -1.0, true)))


## A column in segs stacked pieces (so a charge at its foot can take out the bottom without the whole column), of the
## builder's current material. One member per storey: where it meets the column of the next storey there is a splice
## (bolted in steel, cast in concrete), and where it stands on a footing a base plate (bolted).
static func column(b: Structure.Builder, x: float, y: float, z: float, sx: float, h: float, sz: float, segs: int, joint := "") -> void:
	member(b, "column", func():
		for k in segs:
			b.box("post", x, y + k * h / segs, z, sx, h / segs, sz), joint)


## A girder: the main beam between two columns, which the lighter beams frame into. Along x (from a0 to a1, centred on
## c) or along z. joint is how it is fixed to the columns: "welded" for a moment frame, "bolted" for a braced one.
static func girder(b: Structure.Builder, along_x: bool, a0: float, a1: float, c: float, top: float, depth: float, width := 0.4, joint := "") -> void:
	if a1 - a0 > 0.1:
		member(b, "girder", func(): _bar(b, along_x, a0, a1, c, top, depth, width), joint)


## A beam: the secondary member between girders (or a girder and a wall), carrying the deck. It frames into the girder's
## side at its ends, the usual bolted shear tab in steel, cast in concrete: it passes its weight on but little moment.
static func beam(b: Structure.Builder, along_x: bool, a0: float, a1: float, c: float, top: float, depth: float, width := 0.3, joint := "") -> void:
	if a1 - a0 > 0.1:
		member(b, "beam", func(): _bar(b, along_x, a0, a1, c, top, depth, width), joint)


## Joists: light beams close together sitting on the beams (or walls) at their ends, the floor deck on them. A row of
## count joists across from u0 to u1, each spanning a0 to a1.
static func joists(b: Structure.Builder, along_x: bool, a0: float, a1: float, u0: float, u1: float, count: int, top: float, depth: float, width := 0.08, joint := "bearing") -> void:
	for k in count:
		var c := u0 + (k + 0.5) * (u1 - u0) / count
		member(b, "joist", func(): _bar(b, along_x, a0, a1, c, top, depth, width), joint)


static func _bar(b: Structure.Builder, along_x: bool, a0: float, a1: float, c: float, top: float, depth: float, width: float) -> void:
	if along_x:
		b.box("beam", a0, top - depth, c - width / 2, a1 - a0, depth, width)
	else:
		b.box("beam", c - width / 2, top - depth, a0, width, depth, a1 - a0)


## The deck: a concrete slab (cast on steel decking where it sits on steel) in nx by nz panels, all one member, its
## panels cast together. On steel beams it is fixed by studs welded through the decking.
static func deck(b: Structure.Builder, x0: float, z0: float, w: float, d: float, y: float, t: float, nx: int, nz: int, m := "concrete") -> void:
	member(b, "deck", func():
		b.with_mat(m, func():
			for i in nx:
				for j in nz:
					b.box("board", x0 + i * w / nx, y, z0 + j * d / nz, w / nx, t, d / nz)))


## A deck cut on given lines (ux along x, uz along z), so a panel lies exactly over each column: see Generator._slab_grid.
static func deck_cut(b: Structure.Builder, ux: Array, uz: Array, y: float, t: float, m := "concrete") -> void:
	member(b, "deck", func():
		b.with_mat(m, func():
			for i in ux.size() - 1:
				for j in uz.size() - 1:
					b.box("board", ux[i], y, uz[j], ux[i + 1] - ux[i], t, uz[j + 1] - uz[j])))


## A diagonal brace across a bay, in the plane along x (at z = plane) or along z: steel from (u0, y0) to (u1, y1),
## made of short boxes stepped along the diagonal (the pieces are boxes, so a slope is a stair of them, each resting on
## the one below and touching the next). It keeps the bay square against a sideways push; bolted to gussets at each end.
static func brace(b: Structure.Builder, along_x: bool, plane: float, u0: float, y0: float, u1: float, y1: float, steps: int, sec := 0.16) -> void:
	member(b, "brace", func():
		b.with_mat("steel", func():
			var du := (u1 - u0) / steps
			var dy := (y1 - y0) / steps
			for k in steps:
				var u := minf(u0 + k * du, u0 + (k + 1) * du)
				var y := y0 + k * dy
				var w := absf(du) + sec * 0.5
				if along_x:
					b.box("beam", u - sec * 0.25, y, plane - sec / 2, w, dy, sec)
				else:
					b.box("beam", plane - sec / 2, y, u - sec * 0.25, sec, dy, w)), "bolted")


## A shear wall (or one wall of a core): reinforced concrete the full height of a storey, in panels across its length,
## cast to the decks above and below. Stiff and strong in its own plane; it carries floors like a bearing wall too.
static func shear_wall(b: Structure.Builder, along_x: bool, plane: float, u0: float, u1: float, y0: float, h: float, t: float, panels := 1, m := "concrete") -> void:
	member(b, "shear_wall", func():
		b.with_mat(m, func():
			var w := (u1 - u0) / panels
			for k in panels:
				if along_x:
					b.box("block", u0 + k * w, y0, plane, w, h, t)
				else:
					b.box("block", plane, y0, u0 + k * w, t, h, w), true), "cast")


## Masonry laid in courses: rows by cols of blocks over the rectangle (along x at z = plane, or along z at x = plane).
## As infill it fills a frame bay and holds up nothing of the frame (the frame holds it); as a bearing wall it carries
## the floors. Either way the blocks are mortared to each other and to what they stand against.
static func masonry(b: Structure.Builder, role: String, m: String, along_x: bool, plane: float, u0: float, u1: float, y0: float, h: float, t: float, rows: int, cols: int) -> void:
	member(b, role, func():
		b.with_mat(m, func():
			var w := (u1 - u0) / cols
			for r in rows:
				for c in cols:
					if along_x:
						b.box("block", u0 + c * w, y0 + r * h / rows, plane, w, h / rows, t)
					else:
						b.box("block", plane, y0 + r * h / rows, u0 + c * w, t, h / rows, w), role != "infill"), "mortar")


static func infill(b: Structure.Builder, m: String, along_x: bool, plane: float, u0: float, u1: float, y0: float, h: float, t: float, rows: int, cols: int) -> void:
	masonry(b, "infill", m, along_x, plane, u0, u1, y0, h, t, rows, cols)


static func bearing_wall(b: Structure.Builder, m: String, along_x: bool, plane: float, u0: float, u1: float, y0: float, h: float, t: float, rows: int, cols: int) -> void:
	masonry(b, "bearing_wall", m, along_x, plane, u0, u1, y0, h, t, rows, cols)


## A timber stud wall: a bottom plate, studs about `spacing` apart and a top plate, with sheathing boards nailed to one
## face. The studs carry the weight down; the sheathing keeps the wall from racking and holds nothing up itself.
static func stud_wall(b: Structure.Builder, along_x: bool, plane: float, u0: float, u1: float, y0: float, h: float, spacing := 0.6, sheath := 0.02) -> void:
	const PLATE := 0.05
	const STUD := 0.09
	b.with_mat("wood", func():
		member(b, "stud", func():
			_bar_flat(b, along_x, plane, u0, u1, y0, PLATE, STUD)
			_bar_flat(b, along_x, plane, u0, u1, y0 + h - PLATE, PLATE, STUD), "nailed")
		var count := maxi(2, int(round((u1 - u0) / spacing)) + 1)
		for k in count:
			var u := lerpf(u0, u1 - 0.045, float(k) / (count - 1))
			member(b, "stud", func():
				if along_x:
					b.box("post", u, y0 + PLATE, plane, 0.045, h - 2 * PLATE, STUD)
				else:
					b.box("post", plane, y0 + PLATE, u, STUD, h - 2 * PLATE, 0.045), "nailed")
		var boards := maxi(1, int(round((u1 - u0) / 1.2)))
		member(b, "sheathing", func():
			for k in boards:
				var a := u0 + k * (u1 - u0) / boards
				if along_x:
					b.box("board", a, y0, plane + STUD, (u1 - u0) / boards, h, sheath)
				else:
					b.box("board", plane + STUD, y0, a, sheath, h, (u1 - u0) / boards), "nailed"))


static func _bar_flat(b: Structure.Builder, along_x: bool, plane: float, u0: float, u1: float, y: float, h: float, t: float) -> void:
	if along_x:
		b.box("beam", u0, y, plane, u1 - u0, h, t)
	else:
		b.box("beam", plane, y, u0, t, h, u1 - u0)


## Gives every joint of a finished building its connection type (Piece.joints, parallel to Piece.neighbours).
static func connect_joints(pieces: Array[Structure.Piece]) -> void:
	for p in pieces:
		var j := PackedByteArray()
		j.resize(p.neighbours.size())
		for k in p.neighbours.size():
			j[k] = JOINT_NAMES.find(joint_between(p, pieces[p.neighbours[k]]))
		p.joints = j


static func _steel(p: Structure.Piece) -> bool:
	return Structure.family(p.mat) == "steel"


static func _rank(role: String) -> int:
	return {"joist": 0, "brace": 1, "beam": 2, "girder": 3, "deck": 4, "column": 5, "shear_wall": 6, "footing": 7, "pile_cap": 7}.get(role, 9)


## How two touching pieces are fixed together, from their members' roles and materials.
static func joint_between(a: Structure.Piece, b: Structure.Piece) -> String:
	if a.role == "" or b.role == "":
		return "contact"
	if a.member == b.member:
		return "continuous"
	var ra := a.role
	var rb := b.role
	# Masonry is mortared, to the next course and to the frame round it; timber is nailed.
	if ra in ["infill", "bearing_wall"] or rb in ["infill", "bearing_wall"]:
		if (ra in ["infill", "bearing_wall"]) and (rb in ["infill", "bearing_wall"]):
			return "mortar"
		# Masonry on (or under) a frame member: bedded in mortar; a steel lintel or deck on a bearing wall bears on it.
		return "mortar"
	if ra in ["stud", "sheathing"] or rb in ["stud", "sheathing"]:
		return "nailed"
	var steel := _steel(a) or _steel(b)
	if not steel:
		# Timber is nailed (a joist built to sit on its beam bears on it instead).
		if Structure.family(a.mat) == "wood" and Structure.family(b.mat) == "wood":
			var lj := a.joint if _rank(ra) <= _rank(rb) else b.joint
			return lj if lj != "" else "nailed"
		# Concrete poured together, bars running through (precast pieces are grouted the same way here).
		return "cast"
	# A member built with its own connection (a welded moment frame, a seated joist) is fixed that way to what it meets;
	# the lighter member's choice counts (a beam into a girder, a girder into a column).
	# The deck is fixed to steel by studs welded through the decking.
	if ra == "deck" or rb == "deck":
		return "welded"
	var rank := {"joist": 0, "brace": 1, "beam": 2, "girder": 3, "deck": 4, "column": 5, "shear_wall": 6, "footing": 7, "pile_cap": 7}
	var light := a if rank.get(ra, 9) <= rank.get(rb, 9) else b
	var heavy := b if light == a else a
	if light.joint != "":
		return light.joint
	match light.role:
		"deck":
			return "welded"   # shear studs welded through the decking
		"column":
			return "bolted"   # splice plates, or the base plate's anchor bolts into the footing
		"joist":
			return "bearing"
		"brace":
			return "bolted"
		"beam":
			return "bolted"   # a shear tab on the girder's web
		"girder":
			return "bolted" if heavy.role == "column" else "welded"
	return "bolted"
