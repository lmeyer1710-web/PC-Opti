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
	# The connections a steel frame is really put together with, each its own strength (Dec 29).
	# A base plate: the column's foot welded to a thick plate held down by anchor bolts cast into the footing. Stiffer
	# than a plain bolted joint, but the bolts are short and the plate bends, so it keeps only part of the bending.
	"base_plate": {"shear": 1800.0, "moment": 0.6, "tension": 1100.0},
	# A splice partway up a column: flange and web plates bolted across the joint between two lengths of column,
	# placed just above a floor. Nearly as strong as the column in compression and shear, most of it in bending.
	"splice": {"shear": 2200.0, "moment": 0.8, "tension": 1600.0},
	# A shear tab: a single plate welded to the girder's (or column's) side and bolted through the beam's web. It
	# passes the beam's weight on and lets the end turn: it keeps little bending, so a beam cut loose at the far end
	# tears off its tab rather than hanging on.
	"shear_tab": {"shear": 1300.0, "moment": 0.25, "tension": 700.0},
	# A gusset: the plate at the end of a brace, welded to the column and beam and bolted to the brace. Made to take
	# the brace's whole pull or push.
	"gusset": {"shear": 1800.0, "moment": 0.5, "tension": 1400.0},
	# A joist hanger: a pressed steel stirrup nailed to the side of a timber beam with the joist's end sitting in it.
	# Stronger than nails alone, weaker than a joist bearing on top of its beam.
	"hanger": {"shear": 600.0, "moment": 0.1, "tension": 120.0},
}
## Index order of JOINTS (Piece.joints holds these indices; the solver reads them as numbers). New kinds are added at
## the end, so the numbers of the old ones never change.
const JOINT_NAMES := ["contact", "continuous", "cast", "welded", "bolted", "bearing", "mortar", "nailed",
	"base_plate", "splice", "shear_tab", "gusset", "hanger"]

## Roles that are part of the frame carrying the building's weight down. Infill never holds one of these up.
## grade_beam: a concrete beam in the ground tying the footings together. raft and pile: a basement's foundation.
## retaining_wall: a basement wall holding back the earth. lintel: the beam over an opening in a wall. transfer: a
## deep girder carrying a wall or column that does not come down to the ground (over a shop front). rafter, purlin and
## ridge: a pitched timber roof's members (rafters from the eaves up to the ridge beam, purlins along the roof on them).
const FRAME := ["column", "girder", "beam", "joist", "deck", "brace", "shear_wall", "bearing_wall", "footing", "pile_cap", "stud",
	"grade_beam", "raft", "pile", "retaining_wall", "lintel", "transfer", "rafter", "purlin", "ridge"]
const ROLES := ["column", "girder", "beam", "joist", "deck", "brace", "shear_wall", "infill", "bearing_wall", "stud", "sheathing", "footing", "pile_cap",
	"grade_beam", "raft", "pile", "retaining_wall", "lintel", "transfer", "rafter", "purlin", "ridge"]

## Reinforcing bars in concrete members, as the share of the section that is steel: columns carry the most, then
## beams, then walls and slabs; footings little. Concrete pieces with no member keep rebar -1 (as before).
const REBAR := {"column": 0.022, "girder": 0.016, "transfer": 0.02, "beam": 0.014, "lintel": 0.012, "grade_beam": 0.012,
	"deck": 0.008, "shear_wall": 0.007, "retaining_wall": 0.007, "bearing_wall": 0.004, "infill": 0.0, "footing": 0.004,
	"pile_cap": 0.006, "raft": 0.005, "pile": 0.015, "joist": 0.012, "stud": 0.0, "brace": 0.0}
## The share at which a member is normally reinforced; the solver scales concrete's bending and how long it hangs on
## once cracked by rebar against this.
const REBAR_REF := 0.012

## How well each kind of design ties a building together (Structure.Piece.tie). A robust one has its floors and
## connections tied through, top bars run over the supports and connections made for more than they carry, so the
## floors can hang on round a lost column; a minimal one was built with simple connections that carry their own load
## and no more. What the solver does with it: the connections hold tie times as much, and the floors and beams reach
## out further (up to a third again) before they need something under them when tied through.
const REDUNDANCY := {"robust": 1.45, "normal": 1.0, "minimal": 0.7}

## The structural systems, by what carries the floors down and what keeps the building square (Structure.system).
const SYSTEMS := {
	"rc_frame_masonry": "Concrete frame at street level, load-bearing brick above on steel lintels",
	"rc_frame": "Concrete columns, beams and slabs cast together, the frame keeping itself square",
	"rc_flat_slab": "Concrete columns and slabs on down-stand beams, no walls",
	"steel_core": "Steel frame round a concrete core of stair and lift walls, which keeps it square",
	"steel_moment": "Steel moment frame: girders welded to the columns, so the frame keeps itself square",
	"steel_braced_x": "Steel frame with simple bolted connections, kept square by X braces",
	"steel_braced_chevron": "Steel frame with simple bolted connections, kept square by chevron braces",
	"steel_portal": "Steel portal frames with bracing in the end bays and the roof",
	"bearing_masonry": "Load-bearing brick walls with steel lintels over the openings",
	"bearing_stone": "Load-bearing stone walls with arches and lintels, a timber roof",
	"timber_frame": "Timber stud walls, joists and rafters to a ridge beam",
	# The towers (towers.gd).
	"rc_core_flat_slab": "Concrete core and a ring of columns under flat slabs, the balconies cantilevered off the slab edge",
	"rc_core_perimeter": "Concrete core and perimeter columns under flat slabs, the core keeping it square",
	"steel_diagrid": "Steel diagrid on the outside carrying the floor edges round a concrete core, the lattice keeping it square",
	"steel_diagrid_linked": "Two leaning steel towers in diagrid round concrete cores, tied at the top by a bridge of trusses",
	# The large building variations (variants.gd, mill.gd).
	"rc_core_frame": "Concrete columns, girders and slabs round a concrete core of stair and lift walls, which keeps it square",
	"rc_crosswall": "Concrete frame with concrete cross walls between the flats, carrying the floors and keeping it square across its depth",
	"timber_core": "Glulam columns and girders under cross-laminated timber floors, round a concrete core that keeps it square",
	"mill": "Thick load-bearing brick walls round iron columns and heavy timber beams under plank floors",
}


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


## Sets how the building stands: its structural system (SYSTEMS), how well it is tied together (REDUNDANCY) and its
## foundation. Call before building, so every piece gets the building's tie.
static func design(b: Structure.Builder, system: String, redundancy := "normal", foundation := "") -> void:
	b.system = system
	b.redundancy = redundancy
	b.foundation = foundation
	b.tie = REDUNDANCY[redundancy]


## A redundancy for a seeded building, drawn from its own generator so the rest of the seed's choices stay as they were.
static func pick_redundancy(rng: RandomNumberGenerator, kind: String) -> String:
	var r := RandomNumberGenerator.new()
	r.seed = hash([rng.state, kind, "redundancy"])
	var x := r.randf()
	return "robust" if x < 0.3 else ("minimal" if x > 0.75 else "normal")


## A generator of its own for a seeded building's structural choices (bracing, ties), so drawing them leaves the
## seed's other choices (sizes, storeys, materials) as they were.
static func own_rng(rng: RandomNumberGenerator, what: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([rng.state, what])
	return r


## A grade beam: a concrete beam cast in the ground between two footings (or pile caps), tying their tops together so
## the foot of a column can't be pushed out sideways and the footings settle together. Along x (from a0 to a1, centred
## on c) or along z; its top at street level (or the building's ground), depth below that. Fixed by the ground.
static func grade_beam(b: Structure.Builder, along_x: bool, a0: float, a1: float, c: float, depth := 0.5, width := 0.45) -> void:
	if a1 - a0 < 0.2:
		return
	# Its top 5 cm under the street, so it touches only the footings' sides: what stands at street level (a shop
	# window, a wall's first course) stands on the ground, not on it, and isn't tied to the foundations through it.
	var y := b.ground - depth - 0.05
	member(b, "grade_beam", func(): b.with_mat("concrete", func():
		if along_x:
			b.box("block", a0, y, c - width / 2, a1 - a0, depth, width, -1.0, true)
		else:
			b.box("block", c - width / 2, y, a0, width, depth, a1 - a0, -1.0, true)))


## Grade beams between pad footings set out on a grid: footings centred on cxs by czs (centre lines), each `pad` square.
## Along every x line and every z line between neighbouring pads. skip_z: z lines left out (one already on a strip).
static func grade_beams(b: Structure.Builder, cxs: Array, czs: Array, pad: float, skip_z: Array = [], skip_x: Array = []) -> void:
	for z in czs:
		if z in skip_z:
			continue
		for i in cxs.size() - 1:
			grade_beam(b, true, cxs[i] + pad / 2, cxs[i + 1] - pad / 2, z)
	for x in cxs:
		if x in skip_x:
			continue
		for j in czs.size() - 1:
			grade_beam(b, false, czs[j] + pad / 2, czs[j + 1] - pad / 2, x)


## Brace sections, real hot-finished hollow sections (EN 10210) and angles: shape, b (across, in the brace's plane), h
## (out of its plane), t (wall or leg thickness), all metres. rhs/shs: a rectangular or square tube; angles: two angles
## back to back; flat: a flat bar, which buckles under almost nothing and so works only pulled, as real flat X bracing
## does. The buckling curve (EN 1993-1-1 Table 6.2): a for hot-finished tubes, c for angles and flats.
const BRACE_SECTIONS := {
	"RHS 200x100x10": {"shape": "rhs", "b": 0.2, "h": 0.1, "t": 0.01},
	"RHS 250x150x12.5": {"shape": "rhs", "b": 0.25, "h": 0.15, "t": 0.0125},
	"SHS 150x150x10": {"shape": "rhs", "b": 0.15, "h": 0.15, "t": 0.01},
	"SHS 200x200x12.5": {"shape": "rhs", "b": 0.2, "h": 0.2, "t": 0.0125},
	"SHS 120x120x8": {"shape": "rhs", "b": 0.12, "h": 0.12, "t": 0.008},
	"2L 100x100x10": {"shape": "angles", "b": 0.1, "h": 0.21, "t": 0.01},
	"FL 120x12": {"shape": "flat", "b": 0.12, "h": 0.012, "t": 0.012},
}
## Effective length of a brace against its length between gussets (EN 1993-1-1 BB.1: about 0.9 for a member
## bolted at both ends to stiff plates).
const BRACE_K := 0.9
## 1 GPa or 1 MPa in tonnes-force per square metre.
const T_PER_GPA := 101972.0
const T_PER_MPA := 101.972


## Area (m2) and least second moment of area (m4) of a brace section.
static func section_props(sec: String) -> Vector2:
	var d: Dictionary = BRACE_SECTIONS[sec]
	var b: float = d.b
	var h: float = d.h
	var t: float = d.t
	match d.shape:
		"rhs":
			var a := b * h - (b - 2 * t) * (h - 2 * t)
			var i1 := (h * pow(b, 3) - (h - 2 * t) * pow(b - 2 * t, 3)) / 12.0
			var i2 := (b * pow(h, 3) - (b - 2 * t) * pow(h - 2 * t, 3)) / 12.0
			return Vector2(a, minf(i1, i2))
		"angles":
			# Two equal angles of leg b back to back: each leg b x t; the pair's weak axis runs through both heels, the
			# second moment of one angle about its own axis parallel to a leg, twice.
			var a1 := t * (2 * b - t)
			var c := (b * b + b * t - t * t) / (2.0 * (2 * b - t))   # centroid from the heel
			var i1 := (t * pow(b, 3) / 3.0 + (b - t) * pow(t, 3) / 3.0) - a1 * c * c
			return Vector2(2 * a1, 2 * i1)
		"flat":
			return Vector2(b * t, b * pow(t, 3) / 12.0)
	return Vector2(b * h, b * h * minf(b, h) * minf(b, h) / 12.0)


## What a brace of section sec, material m and length between gussets length holds along its axis, in tonnes:
## [buckling resistance pushed (EN 1993-1-1 6.3.1, the flexural buckling curve of its section), resistance pulled (the
## lesser of yielding over its whole area and tearing at its bolt holes)]. From the material's real yield and
## ultimate strengths and stiffness (MaterialLib).
static func brace_capacity(sec: String, m: String, length: float) -> Vector2:
	var real: Dictionary = MaterialLib.LIB[m].real
	var fy: float = float(real.fy) if float(real.get("fy", 0.0)) > 0.0 else float(real.fc)
	var fu: float = float(real.fu) if float(real.get("fu", 0.0)) > 0.0 else fy
	var e: float = float(real.E) * T_PER_GPA
	var p := section_props(sec)
	var npl := p.x * fy * T_PER_MPA
	var lcr := BRACE_K * length
	var ncr := PI * PI * e * p.y / maxf(lcr * lcr, 1e-6)
	var lam := sqrt(npl / maxf(ncr, 1e-9))
	var tube: bool = BRACE_SECTIONS[sec].shape == "rhs"
	var alpha := 0.21 if tube else 0.49
	var phi := 0.5 * (1.0 + alpha * (lam - 0.2) + lam * lam)
	var chi := minf(1.0 / (phi + sqrt(maxf(phi * phi - lam * lam, 0.0))), 1.0)
	# A tube welded to a slotted gusset keeps its whole area; bolted angles and flats lose some to the holes.
	var net := 1.0 if tube else 0.85
	var nt := minf(npl, 0.9 * p.x * net * fu * T_PER_MPA)
	return Vector2(chi * npl, nt)


## How tall each step of a braced bay's diagonals is: the pieces are boxes, so a diagonal is a stair of them. Finer
## reads better and costs more pieces (an office braced on all four faces has two diagonals a face each storey).
const BRACE_STEP := 0.65


## X bracing in one bay: two diagonals crossing, one rising from each bottom corner to the opposite top corner, set
## back to back (the second `sec` further along `plane`'s normal) as real cross braces of angle or flat bar are, bolted
## together where they cross and to gussets at their ends. In the plane along x (at z = plane) or along z, the bay from
## u0 to u1 and from y0 (on the floor) to y1 (under the beam). Either diagonal alone still braces the bay one way.
## back: which way (+1 or -1 along the plane's normal) the second diagonal sits from the first.
## section: the real section of each diagonal (BRACE_SECTIONS), drawn as sec deep out of the plane.
static func x_brace(b: Structure.Builder, along_x: bool, plane: float, u0: float, u1: float, y0: float, y1: float, sec := 0.09, back := 1.0, section := "RHS 200x100x10") -> void:
	var steps := maxi(4, roundi((y1 - y0) / BRACE_STEP))
	brace(b, along_x, plane, u0, y0, u1, y1, steps, sec, section)
	brace(b, along_x, plane + back * sec, u1, y0, u0, y1, steps, sec, section)


## Chevron (inverted V) bracing in one bay: two braces from the bottom corners rising to meet under the middle of the
## beam above, bolted to one gusset there. Leaves the middle of the bay open for a door or a corridor.
static func chevron(b: Structure.Builder, along_x: bool, plane: float, u0: float, u1: float, y0: float, y1: float, sec := 0.14, section := "SHS 150x150x10") -> void:
	var steps := maxi(3, roundi((y1 - y0) / BRACE_STEP))
	var um := (u0 + u1) / 2
	brace(b, along_x, plane, u0, y0, um - sec / 2, y1, steps, sec, section)
	brace(b, along_x, plane, u1, y0, um + sec / 2, y1, steps, sec, section)


## Makes the pieces built since `first` members of `role`, one member for each group that key (a Callable taking the
## piece and returning a String) puts them in: a wall's courses one member, its lintels another. For the older
## buildings, laid course by course round all four walls at once.
static func tag(b: Structure.Builder, first: int, role: String, key: Callable, joint := "") -> void:
	var ids := {}
	for k in range(first, b.pieces.size()):
		var p := b.pieces[k]
		var g: String = key.call(p)
		if g == "":
			continue
		if not ids.has(g):
			ids[g] = b.members
			b.members += 1
		p.role = role
		p.member = ids[g]
		p.joint = joint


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


## A transfer girder: a deep girder that carries a wall (or a column) which does not come down to the ground, over a
## shop front or an open floor, and passes its load sideways to the columns either side. Cast with the floor in
## concrete; in steel bolted to the columns.
static func transfer(b: Structure.Builder, along_x: bool, a0: float, a1: float, c: float, top: float, depth: float, width := 0.5, joint := "") -> void:
	if a1 - a0 > 0.1:
		member(b, "transfer", func(): _bar(b, along_x, a0, a1, c, top, depth, width), joint)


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


## A diagonal brace across a bay, in the plane along x (at z = plane) or along z: a steel member of real section
## (BRACE_SECTIONS) from (u0, y0) to (u1, y1), bolted to gusset plates at each end. It keeps the bay square against a
## sideways push and, once a column under one end is lost, carries that end's load down to the foot of the next one,
## along its axis: a truss member, pushed or pulled, never reaching out piece to piece. It buckles when pushed past
## its buckling resistance and yields or tears at its bolts when pulled past what its section holds (Structure.Piece
## ax_comp, ax_tens; the solvers check it as one straight member).
## The pieces are boxes, so for the joints and the solvers' search the member is built as a stair of short boxes each
## resting on the one below and lapping the next; each box is drawn (and collides, once it falls) as its part of one
## straight bar of the member's section (Structure.Piece.axis, bar). sec: the stair's depth out of the plane, which is
## also how deep the bar is drawn.
static func brace(b: Structure.Builder, along_x: bool, plane: float, u0: float, y0: float, u1: float, y1: float, steps: int, sec := 0.16, section := "SHS 120x120x8", m := "steel_hss") -> void:
	var first := b.pieces.size()
	var du := (u1 - u0) / steps
	var dy := (y1 - y0) / steps
	member(b, "brace", func():
		b.with_mat(m, func():
			# Each step laps the next by at least 7 cm, so they touch (Structure.touching needs 5 cm) even for a slim brace.
			var lap := maxf(sec * 0.5, 0.07)
			for k in steps:
				var u := minf(u0 + k * du, u0 + (k + 1) * du)
				var y := y0 + k * dy
				var w := absf(du) + lap
				if along_x:
					b.box("beam", u - lap / 2, y, plane - sec / 2, w, dy, sec)
				else:
					b.box("beam", plane - sec / 2, y, u - lap / 2, sec, dy, w)), "gusset")
	var d := Vector3(u1 - u0, y1 - y0, 0.0) if along_x else Vector3(0.0, y1 - y0, u1 - u0)
	var length := d.length()
	var cap := brace_capacity(section, m, length)
	var dims: Dictionary = BRACE_SECTIONS[section]
	# Its weight is the real member's (section area times length times the steel's density), not its stair of boxes'.
	var per_step := section_props(section).x * length / steps * float(MaterialLib.LIB[m].real.rho) / 1000.0
	for k in range(first, b.pieces.size()):
		var p := b.pieces[k]
		p.mass = per_step
		p.axis = d / maxf(length, 1e-6)
		p.bar = Vector3(length / steps, float(dims.b), minf(float(dims.h), sec))
		p.truss = true
		p.ax_comp = cap.x
		p.ax_tens = cap.y
		p.section = section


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
	return RANK.get(role, 9)


## How heavy a member is in the order loads pass down, lightest first: a connection between two is made the way the
## lighter one is fixed to the heavier (a joist to its beam, a beam to its girder, a girder to its column).
const RANK := {"rafter": 0, "joist": 0, "purlin": 1, "brace": 1, "beam": 2, "lintel": 2, "ridge": 3, "girder": 3,
	"transfer": 4, "deck": 4, "column": 5, "shear_wall": 6, "retaining_wall": 6, "footing": 7, "pile_cap": 7,
	"grade_beam": 7, "raft": 7, "pile": 7}


## Whether a rests on top of b (its underside on b's top face).
static func _on(a: Structure.Piece, b: Structure.Piece) -> bool:
	return absf((a.pos.y - a.size.y / 2) - (b.pos.y + b.size.y / 2)) < 0.04


## How two touching pieces are fixed together, from their members' roles and materials.
static func joint_between(a: Structure.Piece, b: Structure.Piece) -> String:
	if a.role == "" or b.role == "":
		return "contact"
	if a.member == b.member:
		return "continuous"
	var ra := a.role
	var rb := b.role
	# Masonry is mortared, to the next course and to the frame round it (a steel lintel or a joist end bedded on a
	# bearing wall too); timber studs and sheathing are nailed.
	if ra in ["infill", "bearing_wall"] or rb in ["infill", "bearing_wall"]:
		return "mortar"
	if ra in ["stud", "sheathing"] or rb in ["stud", "sheathing"]:
		return "nailed"
	var light := a if _rank(ra) <= _rank(rb) else b
	var heavy := b if light == a else a
	var steel := _steel(a) or _steel(b)
	if not steel:
		if Structure.family(a.mat) == "wood" and Structure.family(b.mat) == "wood":
			# A timber joist (or rafter) built to sit on its beam bears on it; one whose end butts into the side of a
			# beam hangs in a steel hanger nailed to it. Otherwise nailed.
			if light.role in ["joist", "rafter", "purlin"] and not _on(light, heavy) and not _on(heavy, light):
				return "hanger"
			return light.joint if light.joint != "" else "nailed"
		# Concrete poured together, bars running through (precast pieces are grouted the same way here).
		return "cast"
	# A brace is bolted to a gusset plate at each end, whatever it meets.
	if ra == "brace" or rb == "brace":
		return "gusset"
	# A steel column standing on the floor (the slab cell or ring girder over the column below) stands for the column
	# running on up through it: the two lengths are spliced there, just above the floor.
	if ra == "column" and rb in ["deck", "girder", "beam", "transfer"] and _on(a, b):
		return "splice"
	if rb == "column" and ra in ["deck", "girder", "beam", "transfer"] and _on(b, a):
		return "splice"
	# The deck is fixed to steel by studs welded through the decking.
	if ra == "deck" or rb == "deck":
		return "welded"
	# A steel column on a footing, pile cap or grade beam stands on a base plate held down by anchor bolts; where one
	# length of column meets the next, a bolted splice.
	if light.role == "column" and heavy.role in ["footing", "pile_cap", "grade_beam", "raft", "pile"]:
		return "base_plate"
	if ra == "column" and rb == "column":
		return "splice"
	# A member built with its own connection (a welded moment frame, a seated joist) is fixed that way to what it meets;
	# the lighter member's choice counts (a beam into a girder, a girder into a column).
	if light.joint != "":
		return light.joint
	match light.role:
		"column":
			return "bolted"   # a column into a shear wall or core: bolted to plates cast in the wall
		"joist", "rafter", "purlin":
			return "bearing" if (_on(light, heavy) or _on(heavy, light)) else "shear_tab"
		"beam", "lintel":
			return "shear_tab"   # a plate welded to the girder's or column's side, bolted through the beam's web
		"girder", "transfer", "ridge":
			return "bolted" if heavy.role in ["column", "shear_wall"] else "welded"
	return "bolted"


## Gives the concrete members their reinforcing bars by role (REBAR), where the builder set none. Concrete with no
## member, and every other material, keeps rebar -1: the solver treats it as it did before members had bars.
static func reinforce(pieces: Array[Structure.Piece]) -> void:
	for p in pieces:
		if p.rebar >= 0.0 or p.role == "":
			continue
		if Structure.family(p.mat) == "concrete":
			p.rebar = REBAR.get(p.role, 0.008)


## Stiffness (Young's modulus, GPa) of each material family, for a frame model.
const MODULUS := {"steel": 200.0, "concrete": 30.0, "wood": 11.0, "brick": 6.0, "stone": 25.0, "glass": 70.0,
	"plaster": 2.0, "fixture": 2.0, "ceiling_tile": 0.5, "fabric": 0.01}

## Roles drawn as a line from end to end in a frame model; the rest (decks, walls, foundations) are plates.
const LINE_ROLES := ["column", "girder", "beam", "joist", "brace", "stud", "lintel", "transfer", "rafter", "purlin",
	"ridge", "grade_beam", "pile"]


## The building as a frame: one element per member, and the connections between them. For the frame-analysis solver
## and anything else that wants the structure rather than the pieces. Each element:
##   member, role, mat, rebar, kind ("line" or "plate"), pieces (indices into s.pieces),
##   a, b (world points: a line member's two ends along its axis; a plate's opposite corners), length,
##   section (Vector2: width and depth across the axis), area (m²), iy, iz (second moments of area, m⁴, about the
##   section's horizontal and vertical axes), modulus (GPa), tie (how well tied in).
## Each connection: a, b (element indices), joint (the kind, as Members.JOINTS: most of the faces between them), at
## (world point, the middle of the faces), area (m², the faces' total), fixity (0 a pin, 1 fully fixed: the share
## of bending the joint keeps), shear, tension (what it holds per m² of face, -1: the weaker material's own).
static func frame_model(s: Structure) -> Dictionary:
	var by_member := {}
	for i in s.pieces.size():
		var p := s.pieces[i]
		if p.member < 0 or not (p.role in FRAME):
			continue
		if not by_member.has(p.member):
			by_member[p.member] = PackedInt32Array()
		by_member[p.member].append(i)
	var elements: Array = []
	var index := {}
	for m in by_member:
		var list: PackedInt32Array = by_member[m]
		var p0 := s.pieces[list[0]]
		var lo := Vector3.INF
		var hi := -Vector3.INF
		for i in list:
			var q := s.pieces[i]
			lo = lo.min(q.pos - q.size / 2)
			hi = hi.max(q.pos + q.size / 2)
		var ext := hi - lo
		var e := {"member": m, "role": p0.role, "mat": p0.mat, "rebar": p0.rebar, "tie": p0.tie, "pieces": list,
			"modulus": MODULUS.get(Structure.family(p0.mat), 10.0)}
		if p0.role in LINE_ROLES:
			e.kind = "line"
			var a: Vector3
			var b: Vector3
			var sec: Vector2
			if p0.role == "brace":
				# From the lowest step to the highest: the diagonal.
				var first := s.pieces[list[0]]
				var last := s.pieces[list[list.size() - 1]]
				a = first.pos - Vector3(0, first.size.y / 2, 0)
				b = last.pos + Vector3(0, last.size.y / 2, 0)
				var t := minf(first.size.x, first.size.z)
				sec = Vector2(t, t)
			elif p0.role in ["column", "stud", "pile"] or (ext.y >= ext.x and ext.y >= ext.z):
				var c := (lo + hi) / 2
				a = Vector3(c.x, lo.y, c.z)
				b = Vector3(c.x, hi.y, c.z)
				sec = Vector2(ext.x, ext.z)
			elif ext.x >= ext.z:
				var c := (lo + hi) / 2
				a = Vector3(lo.x, c.y, c.z)
				b = Vector3(hi.x, c.y, c.z)
				sec = Vector2(ext.z, ext.y)
			else:
				var c := (lo + hi) / 2
				a = Vector3(c.x, c.y, lo.z)
				b = Vector3(c.x, c.y, hi.z)
				sec = Vector2(ext.x, ext.y)
			e.a = a
			e.b = b
			e.section = sec
			e.area = sec.x * sec.y
			# Rectangle: about the horizontal axis w d³ / 12, about the vertical d w³ / 12.
			e.iy = sec.x * pow(sec.y, 3) / 12.0
			e.iz = sec.y * pow(sec.x, 3) / 12.0
		else:
			e.kind = "plate"
			e.a = lo
			e.b = hi
			var th := minf(ext.x, minf(ext.y, ext.z))
			e.section = Vector2(maxf(ext.x, ext.z), th)
			e.area = maxf(ext.x, ext.z) * th
			e.iy = e.section.x * pow(th, 3) / 12.0
			e.iz = th * pow(e.section.x, 3) / 12.0
		e.length = (e.b - e.a).length()
		index[m] = elements.size()
		elements.append(e)
	# Connections: every pair of members whose pieces touch.
	var pairs := {}
	for i in s.pieces.size():
		var p := s.pieces[i]
		if not index.has(p.member):
			continue
		for k in p.neighbours.size():
			var q := s.pieces[p.neighbours[k]]
			if q.member == p.member or not index.has(q.member):
				continue
			var ea: int = index[p.member]
			var eb: int = index[q.member]
			if ea > eb:
				continue
			var key := ea * 1000003 + eb
			if not pairs.has(key):
				pairs[key] = {"a": ea, "b": eb, "kinds": {}, "at": Vector3.ZERO, "area": 0.0, "count": 0}
			var c: Dictionary = pairs[key]
			var jn: String = JOINT_NAMES[p.joints[k]] if k < p.joints.size() else "contact"
			c.kinds[jn] = c.kinds.get(jn, 0) + 1
			var lo2 := (p.pos - p.size / 2).max(q.pos - q.size / 2)
			var hi2 := (p.pos + p.size / 2).min(q.pos + q.size / 2)
			var f := (hi2 - lo2).abs()
			var dims := [f.x, f.y, f.z]
			dims.sort()
			c.area += dims[1] * dims[2]
			c.at += (lo2 + hi2) / 2
			c.count += 1
	var connections: Array = []
	for c in pairs.values():
		var best := ""
		for jn in c.kinds:
			if best == "" or c.kinds[jn] > c.kinds[best]:
				best = jn
		var j: Dictionary = JOINTS[best]
		connections.append({"a": c.a, "b": c.b, "joint": best, "at": c.at / c.count, "area": c.area,
			"fixity": clampf(j.moment, 0.0, 1.0), "shear": j.shear, "tension": j.tension})
	return {"system": s.system, "redundancy": s.redundancy, "foundation": s.foundation, "elements": elements,
		"connections": connections}


## Short names of the systems, for a line about a building (the map picker).
const SHORT := {"rc_frame_masonry": "concrete frame, brick bearing walls", "rc_frame": "concrete frame",
	"rc_flat_slab": "concrete flat slabs", "steel_core": "steel frame on a concrete core", "steel_moment": "steel moment frame",
	"steel_braced_x": "steel frame, X braces", "steel_braced_chevron": "steel frame, chevron braces",
	"steel_portal": "steel portal frames", "bearing_masonry": "brick bearing walls", "bearing_stone": "stone bearing walls",
	"timber_frame": "timber frame", "rc_core_flat_slab": "concrete core, flat slabs, cantilevered balconies",
	"rc_core_perimeter": "concrete core and perimeter columns", "steel_diagrid": "steel diagrid round a core",
	"steel_diagrid_linked": "leaning steel diagrid towers tied by a bridge",
	"rc_core_frame": "concrete frame round a core", "rc_crosswall": "concrete frame, cross walls",
	"timber_core": "mass timber round a concrete core", "mill": "brick walls, iron columns, timber floors"}


## A building's structure in a few words: its system and, where it isn't ordinary, how well it is tied together.
static func describe(s: Structure) -> String:
	var t: String = SHORT.get(s.system, s.system)
	match s.redundancy:
		"robust":
			t += ", tied through"
		"minimal":
			t += ", simple connections"
	return t
