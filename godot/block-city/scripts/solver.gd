class_name StructureSolver
extends RefCounted
## The structural check: works out which still pieces are no longer held up. It only reads the pieces and a copy of
## which of them still stand, so it can run on a worker thread while the game goes on.
##
## Weight flows down from every still piece to the ground: straight down through what it stands on, or sideways
## through what it is joined to, the way a real building carries its loads (slabs on columns, walls on slabs, bricks
## over a window on a steel lintel). A piece falls when there is no way down to the ground without reaching out
## sideways further than its material spans, or when the weight on it crushes it or bends a sideways joint past what
## that material holds. Failures are taken out and the check runs again, so a collapse spreads the way it would.

## How much of a material's span (Structure.MATERIALS) a piece may reach out from what holds it up before it falls.
const SPAN_K := 1.0
## How much of a support's reach a piece standing squarely on it takes back (metres).
const STACK_RELIEF := 0.8
## How much of the moment summed along an overhang (weight times its lever arm back to the joint) a sideways joint
## feels against its bending strength. 1 is the plain sum; the per-joint check beside it is unchanged.
const MOMENT_K := 1.0
## A connected part of a building tips over when its centre of mass lies further than this (metres) outside the
## outline of what it stands on at the ground.
const TIP_MARGIN := 0.3
## A true cantilever is weaker at its root than a span is at its supports. In a span the weight on each side of a
## support balances the other and the floor runs on past it, so the joint mostly passes weight down; at the root of an
## overhang that reaches out to a free edge nothing balances it, the top of the joint is pulled apart and it cracks
## open there first. A sideways joint whose load comes only from pieces that lead out to a free edge, never from a part
## held up from somewhere else as well, keeps this much of its bending strength.
const CANTILEVER_K := 0.5
## A tall part of a building toppling: when a connected part at least this tall (metres, top to bottom) has its centre
## of mass outside what still stands under it, it goes over as one stiff mass, turning about the edge of its remaining
## supports nearest that centre, instead of its floors first peeling off one by one wherever they reach out too far. A
## building's frame of floors and walls is stiff as a whole even where one floor alone could not carry itself.
const TOPPLE_HEIGHT := 8.0
const TOPPLE_MIN_PIECES := 40
## Toppling parts found by the last run: {members, pivot (world point on the supports' edge, at their top), dir (the
## way it leans, x and z)}. Their members are among the failures; the falling code turns them as one mass.
var topples: Array = []
## Buildings that stand in the physics as live structures (LiveFrame), by their first piece: for them, going over as a
## whole is the physics' to find, not this check's (no toppling, no tipping over), so only what fails in itself is
## reported.
var live_first := {}

## Every piece, copied into flat arrays when the block is built: reading objects from a worker thread is slow in
## GDScript, plain arrays are not.
const MAT_NAMES := ["concrete", "steel", "wood", "brick", "stone", "glass", "fixture", "brick_buff", "brick_dark", "sandstone", "granite", "precast", "aluminium", "plaster", "ceiling_tile", "fabric", "roof_tile", "shingle", "corrugated"]
const GLASS := 5
var n := 0
var pos := PackedVector3Array()
var size := PackedVector3Array()
var mass := PackedFloat64Array()
var mat := PackedInt32Array()
var bearing := PackedByteArray()
var holds := PackedByteArray()       ## 0 for glass and trim: held up by what they touch, holding nothing up
var grounded := PackedByteArray()
var hangs := PackedByteArray()       ## 1 for what is fixed under the piece above it (a light and its rod)
## 1 for the insides (partitions, ceilings, furniture, lights: PieceWorld.is_interior). They are held up like
## anything else, but they hold up nothing of the structure, only other insides, and their weight goes straight to
## the structural piece they stand on (host) instead of being worked through the load pass one by one.
var inner := PackedByteArray()
var host := PackedInt32Array()
var nb_start := PackedInt32Array()
var nb := PackedInt32Array()
## The connection at each joint (parallel to nb): an index into Members.JOINT_NAMES.
var jt := PackedByteArray()
## 1 for masonry infill (role "infill"): held in the frame, it holds up only other infill and what is not frame (its
## windows, the dressing on it), never a column, beam or floor, and the frame passes it none of its weight.
var infill := PackedByteArray()
## 1 for the members that carry the building's weight (Members.FRAME).
var frame := PackedByteArray()
## What each connection type holds (Members.JOINTS), by index: shear per square metre of joint face (< 0: the
## material's own), the share of bending kept at the root of an overhang, and the pull per square metre.
var j_shear := PackedFloat64Array()
var j_moment := PackedFloat64Array()
var j_tension := PackedFloat64Array()
## Connections that let go in the last run (key as torn -> the connection's name). The member they held is released
## whole (it falls if it has no other way down) rather than being overloaded and broken up.
var broken := {}
var _broke_now := false
## Whether the last run went on until nothing more failed or let go (false when it stopped at its last pass): the
## connections it tore have then already been followed through, and need no second check of their own.
var converged := false
## Where each piece overloaded in the last run gave: the middle of the joint face where it bent or sheared worst (piece
## -> world point). A steel member broken up there kinks at that joint, not at its middle (Fragments._smash_steel).
var fail_at := {}
## How far past what its connection holds in pull the root of an overhang was pulled in the last run (piece -> ratio,
## only those that tore off), for the tests and the debug view.
var tension_r := {}
var span_of := PackedFloat64Array()
## Per piece: how much further (or less far) than its material's span it reaches out, from how well its building is
## tied together (Structure.Piece.tie): only the members that span (decks, beams, girders, joists, lintels, rafters).
var reach_k := PackedFloat32Array()
## Per piece: how well tied in its connections are (Structure.Piece.tie), scaling what they hold.
var tie := PackedFloat32Array()
## Per piece: its reinforcing (Structure.Piece.rebar, -1 none set), and its concrete's bending strength against an
## ordinary member of its role (1 as reinforced as usual, less for less bar, 0.55 for plain concrete).
var rebar := PackedFloat32Array()
var bend_k := PackedFloat32Array()
var bend_of := PackedFloat64Array()
var crush_of := PackedFloat64Array()
var shear_of := PackedFloat64Array()

## What happens inside members (MemberChecks): buckling, punching, timber across its grain, floors hanging as a cable.
## role_s: each piece's member role. comp: 1 for what can buckle (a column, stud, pile or wall standing on its end);
## bracing: 1 for floors and beams that brace a column where they frame into its side; sheathed: 1 for sheathing (it
## braces a stud along its weak side). fam_s: its material family. up/down: the next piece of the same column or wall
## standing squarely on it / under it (-1 none), so a column made of several stacked pieces is followed as one.
var role_s := PackedStringArray()
var fam_s := PackedStringArray()
var comp := PackedByteArray()
var bracing := PackedByteArray()
var sheathed := PackedByteArray()
var up := PackedInt32Array()
var down := PackedInt32Array()
## Per piece, its crushing strength pressed on its top and bottom faces against the material's (timber lying flat is
## pressed across its grain: MemberChecks.GRAIN_ACROSS).
var crush_k := PackedFloat32Array()
## From the last pass over its building: how far each column is free to bow (m, its effective length), the share of
## its crushing strength it keeps against buckling (1 for a stocky one), and the load (tonnes) at which it buckles
## outright (0: not slender enough to check).
var eff_len := PackedFloat32Array()
var chi_of := PackedFloat32Array()
var ncr_of := PackedFloat32Array()
## Its use against buckling (what it carries against chi times its crushing strength), only for slender ones: for the
## tests and the overlays (the crush overlay shows it too).
var buckle_r := PackedFloat32Array()
## Slab-on-column contacts (an index into nb) -> what the ring of slab round the column's head holds (tonnes), and the
## slabs punched through in the last run (slab -> column).
var punch_e := {}
var punch_pair := {}           ## the same, keyed by the pair (smaller index * 1000003 + larger), for the frame check
var punch_r := PackedFloat32Array()
var punched := {}
## Floors that can hang as a cable from the columns either side once one under them has gone (MemberChecks.can_hang),
## how far beyond their span they can then reach (by how well tied in they are), and from the last run: which hang
## (piece -> 1) and how far each sags (m), drawn by PieceWorld. A hanging floor's joints carry the cable's pull, the
## weight times about 2.5 (H = W L / 8 d for a sag d a tenth of its length), and tear when that is more than they hold.
var hang_ok := PackedByteArray()
var hang_reach := PackedFloat32Array()
var hanging := {}
var hang_sag := PackedFloat32Array()
## Switches for the member checks (all on in the game; the tests and tools turn one off to compare).
var buckle_on := true
var punch_on := true
var hang_on := true
const HANG_SAG := 0.1        # sag as a share of the length it hangs across
const HANG_PULL := 1.0 / (4.0 * HANG_SAG)   # pull at a joint against the weight passing through it
const HANG_BEND := 0.9       # its bending, once it hangs, is held at this: the joints have hinged, the pull carries it
var ranges: Array
var debug_support := false
var debug_tip := false
var dbg_parent := PackedInt32Array()
var dbg_best := PackedFloat64Array()
var last_ms := 0.0
var result := PackedInt32Array()
## How hard each piece is working, from the last run: the larger of the weight on it against its crushing strength and
## the bending at its worst sideways joint against what that joint holds. 0 idle, 1 at its limit. Floors draw their
## sag from it, and overloaded pieces wait a moment before they give.
var util := PackedFloat32Array()
## Overloaded pieces from the last run (piece -> how far over, util), kept standing for now: they give after a delay.
var over := {}
## With delays on, overloaded pieces are reported in `over` instead of failing at once; only pieces with no way left
## to the ground fail straight away (and whatever then loses its way down with them).
var delayed := false

## For the overlays (overlays.gd): what each piece went through in the last run, kept beside util. They are only read
## back and decide nothing. load_of: tonnes passing through the piece (its own weight and all it holds up). crush_r,
## bend_r, shear_r: the weight on it against its crushing strength, the worst bending at a joint (off-centre on what it
## rests on, or hanging off a neighbour) against what that joint holds, and the worst weight passed sideways through a
## joint face against what that face holds: 1 is at the limit, like util, which is the largest of the three. holder: the
## piece that takes the largest share of its weight (-1 for the ground, or nothing).
var load_of := PackedFloat32Array()
var crush_r := PackedFloat32Array()
var bend_r := PackedFloat32Array()
var shear_r := PackedFloat32Array()
var holder := PackedInt32Array()
## How many runs have finished, and a copy of the arrays above as they stood at the end of the last one (see shown()),
## so the drawing can read them on the main thread while the next run is already going on another core.
var runs := 0
var _shown := {}
var _shown_lock := Mutex.new()

## How strong each material is, in game units tuned so the buildings stand with room to spare and fail the way real
## ones do. crush: tonnes per square metre of cross-section a piece carries straight down. bend: how hard a sideways
## joint resists bending, per unit of its section (width times depth squared over six, as for a real beam), so a deep
## joint holds far more than a thin one. Concrete's reinforcing bars make it many times brick or stone. shear: tonnes
## per square metre of joint face that a piece hanging off a neighbour sideways can pass through that joint before it
## shears off: a tenth or so of concrete's crushing strength (its bars help here too), only a few per cent of brick's
## and stone's, whose mortar is what gives.
const STRENGTH := {
	"concrete": {"crush": 1800.0, "bend": 1500.0, "shear": 220.0},
	"steel": {"crush": 6000.0, "bend": 90000.0, "shear": 3600.0},
	"wood": {"crush": 450.0, "bend": 3200.0, "shear": 120.0},
	"brick": {"crush": 950.0, "bend": 160.0, "shear": 40.0},
	"stone": {"crush": 750.0, "bend": 320.0, "shear": 45.0},
	"glass": {"crush": 60.0, "bend": 5.0, "shear": 10.0},
	"fixture": {"crush": 40.0, "bend": 4.0, "shear": 5.0},
	"brick_buff": {"crush": 800.0, "bend": 140.0, "shear": 34.0},
	"brick_dark": {"crush": 1500.0, "bend": 220.0, "shear": 60.0},
	"sandstone": {"crush": 600.0, "bend": 260.0, "shear": 36.0},
	"granite": {"crush": 1600.0, "bend": 480.0, "shear": 90.0},
	"precast": {"crush": 2100.0, "bend": 1800.0, "shear": 260.0},
	"aluminium": {"crush": 2500.0, "bend": 30000.0, "shear": 1500.0},
	# Partitions carry nothing but themselves and the wall over a door, so they need little strength, and they have
	# little.
	"plaster": {"crush": 120.0, "bend": 60.0, "shear": 12.0},
	"ceiling_tile": {"crush": 8.0, "bend": 1.5, "shear": 1.0},
	"fabric": {"crush": 30.0, "bend": 3.0, "shear": 4.0},
	# Roof coverings carry only themselves and the course above, but the stepped courses hang off the gable walls at
	# their ends: clay is brittle in bending, shingle on its boards less so; corrugated sheet is thin steel, strong
	# for its weight and stiff along the ribs.
	"roof_tile": {"crush": 400.0, "bend": 120.0, "shear": 30.0},
	"shingle": {"crush": 200.0, "bend": 400.0, "shear": 40.0},
	"corrugated": {"crush": 900.0, "bend": 6000.0, "shear": 400.0},
}


## inside: which pieces are the insides (PieceWorld.interior); left out, they are told by PieceWorld.is_interior.
func _init(p: Array[Structure.Piece], r: Array, inside := PackedByteArray()) -> void:
	ranges = r
	n = p.size()
	pos.resize(n); size.resize(n); mass.resize(n); mat.resize(n); bearing.resize(n); grounded.resize(n); holds.resize(n); hangs.resize(n); inner.resize(n)
	infill.resize(n); frame.resize(n)
	reach_k.resize(n); tie.resize(n); rebar.resize(n); bend_k.resize(n)
	role_s.resize(n); fam_s.resize(n); comp.resize(n); bracing.resize(n); sheathed.resize(n); crush_k.resize(n)
	hang_ok.resize(n); hang_reach.resize(n)
	nb_start.resize(n + 1)
	for i in n:
		var q := p[i]
		pos[i] = q.pos
		size[i] = q.size
		mass[i] = q.mass
		mat[i] = MAT_NAMES.find(q.mat)
		bearing[i] = 1 if q.bearing else 0
		holds[i] = 0 if (q.trim or q.mat == "glass") else 1
		grounded[i] = 1 if (q.anchored or q.bolted) else 0
		hangs[i] = 1 if q.hangs else 0
		inner[i] = inside[i] if inside.size() == n else (1 if PieceWorld.is_interior(q) else 0)
		infill[i] = 1 if q.role == "infill" else 0
		frame[i] = 1 if q.role in Members.FRAME else 0
		tie[i] = q.tie
		reach_k[i] = clampf(q.tie, 1.0, 1.35) if q.role in SPANNING else 1.0
		rebar[i] = q.rebar
		bend_k[i] = 1.0
		if q.rebar == 0.0:
			bend_k[i] = 0.55
		elif q.rebar > 0.0:
			bend_k[i] = clampf(0.55 + 0.45 * q.rebar / float(Members.REBAR.get(q.role, Members.REBAR_REF)), 0.55, 1.4)
		role_s[i] = q.role
		var fam := MemberChecks.family_of(q.mat)
		fam_s[i] = fam
		var thin := minf(q.size.x, q.size.z)
		var standing := q.size.y >= 1.2 * thin and q.size.y >= 0.3
		comp[i] = 1 if standing and holds[i] and not inner[i] and not hangs[i] and MemberChecks.buckles(fam) \
			and (q.role in MemberChecks.COMPRESSION or (q.role == "" and q.bearing)) else 0
		bracing[i] = 1 if q.role in MemberChecks.BRACING or (q.role == "" and not standing and q.kind in ["beam", "board"]) else 0
		sheathed[i] = 1 if q.role == "sheathing" else 0
		crush_k[i] = MemberChecks.GRAIN_ACROSS if fam == "wood" and maxf(q.size.x, q.size.z) >= 1.5 * q.size.y else 1.0
		hang_ok[i] = 1 if MemberChecks.can_hang(q) else 0
		hang_reach[i] = clampf(1.6 + 0.8 * (q.tie - 1.0), 1.3, 2.0)
		nb_start[i] = nb.size()
		nb.append_array(q.neighbours)
		if q.joints.size() == q.neighbours.size():
			jt.append_array(q.joints)
		else:
			var z := PackedByteArray()
			z.resize(q.neighbours.size())
			jt.append_array(z)
	nb_start[n] = nb.size()
	util.resize(n)
	eff_len.resize(n); chi_of.resize(n); ncr_of.resize(n); buckle_r.resize(n); punch_r.resize(n); hang_sag.resize(n)
	chi_of.fill(1.0)
	load_of.resize(n); crush_r.resize(n); bend_r.resize(n); shear_r.resize(n); holder.resize(n)
	holder.fill(-1)
	_find_hosts()
	for m in MAT_NAMES:
		span_of.append(Structure.MATERIALS[m].span * SPAN_K)
		bend_of.append(STRENGTH[m].bend)
		crush_of.append(STRENGTH[m].crush)
		shear_of.append(STRENGTH[m].shear)
	for jn in Members.JOINT_NAMES:
		j_shear.append(Members.JOINTS[jn].shear)
		j_moment.append(Members.JOINTS[jn].moment)
		j_tension.append(Members.JOINTS[jn].tension)
	_link_columns()
	_find_punching(p)
	_design_buckling()
	# For comparing runs by hand: BC_MEMBER_OFF=buckle,punch,hang turns those checks off.
	var off := OS.get_environment("BC_MEMBER_OFF")
	if off != "":
		buckle_on = not "buckle" in off
		punch_on = not "punch" in off
		hang_on = not "hang" in off


## The stacked pieces of each column or wall: the one standing squarely on each (of the same family and about as thick),
## and the one it stands on. Where several stand on it (staggered brick courses) the one sharing the largest face.
func _link_columns() -> void:
	up.resize(n)
	down.resize(n)
	up.fill(-1)
	down.fill(-1)
	for i in n:
		if not comp[i]:
			continue
		var t := minf(size[i].x, size[i].z)
		var best_a := 0.0
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if not comp[j] or fam_s[j] != fam_s[i] or not _rests_on(j, i) or not _on_top(i, j):
				continue
			var tj := minf(size[j].x, size[j].z)
			if absf(tj - t) > 0.35 * maxf(t, tj) + 0.02:
				continue
			var a := _face_area(i, j)
			if a > best_a:
				best_a = a
				up[i] = j
		if up[i] >= 0 and down[up[i]] < 0:
			down[up[i]] = i


## What each column keeps against buckling as built, with every floor that braces it in place. The strengths in STRENGTH
## are what members carry in the buildings as they are designed (the designer sized each column for its own height
## between floors, buckling and all): a column loses strength to buckling only as far as it has become more slender
## than that, as the floors bracing it fall away. So an untouched building stands exactly as before.
var design_chi := PackedFloat32Array()

func _design_buckling() -> void:
	var all := PackedByteArray()
	all.resize(n)
	all.fill(1)
	for r in ranges:
		buckling(r[0], r[0] + r[1], all, true)
	design_chi = chi_of.duplicate()
	chi_of.fill(1.0)


## Every concrete slab resting squarely on a column's head: what the ring of slab round the head holds before it
## punches through (MemberChecks.punch_capacity).
func _find_punching(p: Array[Structure.Piece]) -> void:
	for i in n:
		if role_s[i] != "deck" or fam_s[i] != "concrete":
			continue
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if role_s[j] != "column" or fam_s[j] != "concrete" or not _rests_on(i, j) or not _on_top(j, i):
				continue
			punch_e[e] = MemberChecks.punch_capacity(size[i].y, size[j].x, size[j].z, p[i].rebar)
			punch_pair[mini(i, j) * 1000003 + maxi(i, j)] = punch_e[e]


## Damage per piece (0 to 1) for the next run: a damaged piece keeps only part of its strength.
var damage := PackedFloat32Array()
const DAMAGE_WEAKENS := 0.7
## Reinforced concrete under damage: the concrete round the bars cracks and spalls, but the bars hold the member
## together and keep it carrying a share of its load (REBAR_HOLD, more for more bar) until the damage reaches the
## point where they yield (REBAR_YIELD, later for more bar); past that it goes quickly. Plain concrete (rebar 0) has
## nothing to hold it once it cracks and loses its strength faster than the rest (PLAIN_WEAKENS).
const REBAR_HOLD := Vector2(0.3, 0.48)
const REBAR_YIELD := Vector2(0.72, 0.86)
const PLAIN_WEAKENS := 0.9
## The members whose reach out from a support depends on how well the building is tied together (reach_k).
const SPANNING := ["deck", "beam", "girder", "joist", "transfer", "lintel", "rafter", "purlin", "ridge"]

## For a worker thread: runs the check and keeps the answer in result.
## Extra weight (tonnes) landing on pieces right now: a falling floor hitting the one below loads it far more than
## its weight at rest would.
var impact := {}

## Joints torn apart (key: smaller piece index * 1000003 + larger): they carry nothing any more, though both pieces
## may still stand.
var torn := {}

func run(which: Array, mask: PackedByteArray, dmg := PackedFloat32Array(), hits := {}, tears := {}) -> void:
	damage = dmg
	impact = hits
	torn = tears
	_own_torn = false
	result = failures(which, mask)


## Connection between i and j (of type t) lets go: the joint is torn from now on in this run, and the next pass finds
## out whether its member still has another way down.
func _break(i: int, j: int, t: int) -> void:
	var key := mini(i, j) * 1000003 + maxi(i, j)
	if broken.has(key):
		return
	if not _own_torn:
		torn = torn.duplicate()
		_own_torn = true
	torn[key] = true
	broken[key] = Members.JOINT_NAMES[t]
	_broke_now = true
	if debug_support:
		print("connection ", Members.JOINT_NAMES[t], " gives between ", i, " and ", j, " at ", pos[i])


var _own_torn := false

func _strength(i: int) -> float:
	if damage.size() <= i:
		return 1.0
	var d := damage[i]
	var plain := 1.0 - DAMAGE_WEAKENS * d
	var r := rebar[i]
	if r < 0.0 or d <= 0.0:
		return plain
	if r == 0.0:
		return maxf(1.0 - PLAIN_WEAKENS * d, 0.0)
	return rebar_strength(d, r)


## What a reinforced concrete member keeps of its strength at damage d with reinforcing r (see REBAR_HOLD).
static func rebar_strength(d: float, r: float) -> float:
	var k := clampf(r / Members.REBAR_REF, 0.3, 1.8)
	var t := (k - 0.3) / 1.5
	var hold := lerpf(REBAR_HOLD.x, REBAR_HOLD.y, t)
	var yield_at := lerpf(REBAR_YIELD.x, REBAR_YIELD.y, t)
	var plain := 1.0 - DAMAGE_WEAKENS * d
	if d < yield_at:
		return maxf(plain, hold)
	return minf(plain, hold) * maxf(1.0 - (d - yield_at) / (1.0 - yield_at), 0.0)


## Whether piece i's bars are what holds it now: reinforced concrete damaged past where its concrete alone would
## carry less than the bars do, and not yet past where they yield. For the cracks drawn and the tests.
func held_by_bars(i: int) -> bool:
	if rebar[i] <= 0.0 or damage.size() <= i:
		return false
	var d := damage[i]
	var k := clampf(rebar[i] / Members.REBAR_REF, 0.3, 1.8)
	var t := (k - 0.3) / 1.5
	return 1.0 - DAMAGE_WEAKENS * d < lerpf(REBAR_HOLD.x, REBAR_HOLD.y, t) and d < lerpf(REBAR_YIELD.x, REBAR_YIELD.y, t)


## How much a connection between i and j holds, against its type's own figure: the less well tied of the two.
func _tie(i: int, j: int) -> float:
	return minf(tie[i], tie[j])


## Runs the check over the given buildings until nothing more fails (a collapse spreading), on a copy of which
## pieces are still standing. Safe to run on a worker thread: it only reads its own arrays.
func failures(which: Array, mask: PackedByteArray) -> PackedInt32Array:
	var t0 := Time.get_ticks_usec()
	var all := PackedInt32Array()
	over.clear()
	topples.clear()
	broken.clear()
	fail_at.clear()
	tension_r.clear()
	punched.clear()
	hanging.clear()
	_own_torn = false
	converged = false
	for k in which:
		for i in range(ranges[k][0], ranges[k][0] + ranges[k][1]):
			util[i] = 0.0
			buckle_r[i] = 0.0; punch_r[i] = 0.0; hang_sag[i] = 0.0
			load_of[i] = 0.0; crush_r[i] = 0.0; bend_r[i] = 0.0; shear_r[i] = 0.0; holder[i] = -1
	for pass_n in 8:
		var failed := PackedInt32Array()
		_over_now.clear()
		_broke_now = false
		for k in which:
			failed.append_array(_support_pass(ranges[k][0], ranges[k][1], mask))
		for i in _over_now:
			over[i] = maxf(over.get(i, 0.0), _over_now[i])
		if failed.is_empty() and not _broke_now:
			converged = true
			break
		for i in failed:
			if mask[i]:
				mask[i] = 0
				all.append(i)
	last_ms = (Time.get_ticks_usec() - t0) / 1000.0
	_publish(all)
	return all


## Keeps a copy of what the last run found per piece, for the overlays (a few array copies: well under a millisecond).
func _publish(failed: PackedInt32Array) -> void:
	var d := {"runs": runs + 1, "util": util.duplicate(), "load": load_of.duplicate(), "crush": crush_r.duplicate(),
		"bend": bend_r.duplicate(), "shear": shear_r.duplicate(), "holder": holder.duplicate(), "over": over.duplicate(),
		"failed": failed.duplicate(), "fail_at": fail_at.duplicate()}
	_shown_lock.lock()
	_shown = d
	runs += 1
	_shown_lock.unlock()


## What the last finished run found per piece (see _publish): empty until the first run has finished.
func shown() -> Dictionary:
	_shown_lock.lock()
	var d := _shown
	_shown_lock.unlock()
	return d


var _over_now := {}

## Records how hard piece i works; past 1 it is overloaded: failed now, or (with delays) noted in _over_now.
func _strain(i: int, ratio: float, failed: PackedInt32Array) -> void:
	util[i] = maxf(util[i], ratio)
	if ratio <= 1.0:
		return
	if delayed:
		_over_now[i] = maxf(_over_now.get(i, 0.0), ratio)
	elif not failed.has(i):
		failed.append(i)


func _support_pass(first: int, count: int, mask: PackedByteArray) -> PackedInt32Array:
	var last := first + count
	# 1. Can each piece reach the ground? A search outwards from the pieces on the ground. Standing on something
	#    (its centre over what is under it) takes back part of the reach; hanging off a neighbour adds the distance
	#    between them, limited by the hanging piece's material span.
	var best := PackedFloat64Array()
	best.resize(n)
	best.fill(INF)
	var done := PackedByteArray()
	done.resize(n)
	var order := PackedInt32Array()
	var parent := PackedInt32Array()
	# 1 where the best way to a piece reaches out sideways further than its span: it can only be hanging (see below).
	var via_hang := PackedByteArray()
	via_hang.resize(n)
	if debug_support:
		parent.resize(n)
		parent.fill(-1)
	hc.clear()
	hi.clear()
	var skip := _rigid_tip(first, last, mask)
	buckling(first, last, mask)
	for i in range(first, last):
		if mask[i] and grounded[i] and not skip[i]:
			best[i] = 0.0
			_push(0.0, i)
	while not hi.is_empty():
		var cost := hc[0]
		var i := hi[0]
		_pop()
		if done[i]:
			continue
		done[i] = 1
		order.append(i)
		# Glass is held by its frame and holds nothing up itself; nor does trim on a face.
		if not holds[i]:
			continue
		var ap := pos[i]
		var asz := size[i]
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if done[j] or not mask[j] or skip[j]:
				continue
			if not torn.is_empty() and torn.has(mini(i, j) * 1000003 + maxi(i, j)):
				continue
			var bp := pos[j]
			var bsz := size[j]
			# A light fixed under a ceiling hangs from it, straight down: it reaches no further than the ceiling does.
			# What hangs is worked through at once, with whatever hangs under it, rather than put on the heap: it
			# holds nothing else up, and that way the number of lamps, rods and ceilings in a building can't change
			# the order in which pieces of equal cost come off the heap (standing on something takes reach back, so
			# that order matters at the margin: a window sill elsewhere in the building could lose its support).
			if hangs[j] and absf(bp.y + bsz.y / 2 - (ap.y - asz.y / 2)) < 0.04:
				_hang_down(j, i, cost, best, done, order, parent, mask)
				continue
			# The insides hold up only other insides (a lamp on a desk, a panel beside the next): never the structure.
			if inner[i] and not inner[j]:
				continue
			# Infill is held in the frame and holds none of it up: a floor whose columns have gone does not hang on the
			# brick panels between them.
			if infill[i] and frame[j]:
				continue
			# What hangs holds up only what hangs under it: a ceiling's rod can't prop up the floor it hangs from, and a
			# rod standing on its ceiling panel must not carry a way down from one slab, through the ceiling, to another.
			if hangs[i]:
				continue
			# Nothing is held up by what rests on top of it: a floor can't hang from the wall standing on it.
			if bp.y + bsz.y / 2 <= ap.y - asz.y / 2 + 0.03:
				continue
			# Standing on something takes back only part of how far the support has reached out: a wall on a
			# well-held floor is fine, but weight can't zig-zag sideways for free, wall to lintel to wall to lintel.
			var top_of := _on_top(i, j)
			var c2 := maxf(cost - STACK_RELIEF, 0.0) if top_of else cost + Vector2(ap.x - bp.x, ap.z - bp.z).length()
			var hung := false
			if not top_of:
				var sp := span_of[mat[j]] * reach_k[j]
				if bearing[j]:
					sp = maxf(sp, 1.0)
				# A floor whose bars or steel run through can reach further, hanging as a cable between the columns
				# either side (whether it does is settled once its weight is known, below).
				if c2 > sp + 0.01 and (not hang_on or not hang_ok[j] or c2 > sp * hang_reach[j] + 0.01):
					continue
				hung = c2 > sp + 0.01
			if c2 < best[j] - 1e-6:
				best[j] = c2
				via_hang[j] = 1 if hung else 0
				if debug_support:
					parent[j] = i
				_push(c2, j)
	if debug_support:
		dbg_parent = parent
		dbg_best = best
	var failed := PackedInt32Array()
	for i in range(first, last):
		if mask[i] and not done[i]:
			failed.append(i)
	# The insides go with the structural piece they stand on: once their floor has gone they don't hang on, sideways,
	# from the partitions and ceilings of the rooms beside them.
	for i in range(first, last):
		var h := host[i]
		if mask[i] and done[i] and inner[i] and h >= first and h < last and not done[h]:
			done[i] = 0
			failed.append(i)
	_tip_over(first, last, mask, done, failed)
	# Floors reaching beyond their span: they can only be hanging as a cable between two held parts (settled below, once
	# it is known whether they lie in a span), and with them every floor piece of the same run, whose joints then carry
	# the cable's pull instead of bending.
	var beyond := PackedByteArray()
	var run := PackedByteArray()
	var any_hang := false
	for i in range(first, last):
		if done[i] and mask[i] and via_hang[i]:
			if beyond.is_empty():
				beyond.resize(n)
				run.resize(n)
			beyond[i] = 1
			any_hang = true
	if any_hang:
		var stack := PackedInt32Array()
		for i in range(first, last):
			if beyond[i]:
				run[i] = 1
				stack.append(i)
		while not stack.is_empty():
			var i := stack[-1]
			stack.resize(stack.size() - 1)
			for e in range(nb_start[i], nb_start[i + 1]):
				var j := nb[e]
				if run[j] or not hang_ok[j] or not done[j] or not mask[j] or _is_torn(i, j):
					continue
				if absf(pos[j].y - pos[i].y) > 0.5 * maxf(size[i].y, size[j].y):
					continue
				run[j] = 1
				stack.append(j)
	# 2. Weight. Each piece passes its own weight and everything resting on it down to what holds it: shared among
	#    everything it stands squarely on (a slab on three columns puts a third on each), or, if it stands squarely
	#    on nothing, among what it rests on off-centre and the neighbours it hangs off, nearer a support than itself.
	#    The pieces are taken from the top down (and at one height furthest from a support first), so every piece
	#    has all its load before it passes it on.
	var load := PackedFloat64Array()
	load.resize(n)
	var carried := PackedFloat64Array()   # weight arriving from above, for crushing
	carried.resize(n)
	# Where each piece's load sits: the load-weighted sum of where its weight came from (x and z), so the weight a
	# long overhang passes back towards its support keeps its lever arm as it goes, and the root joint feels the
	# whole moment instead of only the last piece's.
	var mx := PackedFloat64Array()
	mx.resize(n)
	var mz := PackedFloat64Array()
	mz.resize(n)
	# The same for the part of the load that arrives sideways, from pieces further out: that weight hangs at the far
	# face as a point load, while the piece's own weight and what rests on it is spread along it, so at its first
	# joint only half its lever arm counts (as for a real beam under an even load).
	var ls := PackedFloat64Array()
	ls.resize(n)
	var sx := PackedFloat64Array()
	sx.resize(n)
	var sz := PackedFloat64Array()
	sz.resize(n)
	# The insides put their weight straight onto the structural piece they stand on, while both still stand.
	var seq: Array = []
	for i in order:
		if not inner[i]:
			seq.append(i)
			continue
		var h := host[i]
		load_of[i] = mass[i]
		holder[i] = h
		if h >= 0 and done[h]:
			load[h] += mass[i]
			carried[h] += mass[i]
			mx[h] += mass[i] * pos[i].x
			mz[h] += mass[i] * pos[i].z
	seq.sort_custom(func(x, y):
		var hx := pos[x].y - size[x].y / 2
		var hy := pos[y].y - size[y].y / 2
		if absf(hx - hy) > 0.01:
			return hx > hy
		return best[x] > best[y])
	# Whether the weight passing through each piece comes, at least in part, from a run of pieces that meets another
	# held part (the middle of a span, where the weight splits both ways). Zero means everything hanging off it leads
	# out to a free edge: a true cantilever (see CANTILEVER_K).
	var meets := PackedByteArray()
	meets.resize(n)
	var at := PackedInt32Array()
	at.resize(n)
	at.fill(-1)
	for k in seq.size():
		at[seq[k]] = k
	for k in seq.size():
		var i: int = seq[k]
		load[i] += mass[i]
		mx[i] += mass[i] * pos[i].x
		mz[i] += mass[i] * pos[i].z
		if impact.has(i):
			load[i] += impact[i]
			carried[i] += impact[i]
			mx[i] += impact[i] * pos[i].x
			mz[i] += impact[i] * pos[i].z
		load_of[i] = load[i]
		if grounded[i] or hangs[i]:
			continue   # standing on the ground: the ground takes it (a hanging light's few kilos go uncounted)
		var bp := pos[i]
		var bsz := size[i]
		var holders: Array = []   # [index, weight, kind: 0 squarely under, 1 off-centre under, 2 side]
		var total := 0.0
		var square_total := 0.0
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if at[j] <= k or not holds[j] or hangs[j]:
				continue   # a hanging light holds up only the lamp on it, which weighs next to nothing
			if infill[j] and frame[i]:
				continue   # the frame passes none of its weight to the infill it holds
			if not torn.is_empty() and torn.has(mini(i, j) * 1000003 + maxi(i, j)):
				continue
			var ap := pos[j]
			var asz := size[j]
			var resting := bp.y > ap.y and absf(absf(ap.y - bp.y) - (asz.y + bsz.y) / 2) < 0.04
			var f := _face_area(j, i)
			var w := 0.0
			var kind := 0
			if resting and _on_top(j, i):
				w = f
			elif resting:
				w = f * 0.5; kind = 1
			elif ap.y - asz.y / 2 < bp.y + bsz.y / 2 - 0.02:
				w = f * 0.3; kind = 2
			else:
				continue
			if kind > 0 and best[j] >= best[i] - 1e-6:
				continue
			holders.append([j, w, kind, e])
			total += w
			if kind == 0:
				square_total += w
		if holders.is_empty():
			continue
		# A span or a cantilever? Piece i lies in a span when something beside it on the far side from what holds it is
		# not hanging off it (held from elsewhere, or itself splitting its weight back the other way), or when it hangs
		# off holders on opposite sides.
		if not inner[i] and not meets[i]:
			var low: Array = []
			for e in range(nb_start[i], nb_start[i + 1]):
				var j := nb[e]
				if not done[j] or not holds[j] or hangs[j] or inner[j]:
					continue
				# Something further from the ground than i by the reach search can still hold it up, if it stands
				# squarely on something of its own (a post at the far end of a beam): it is not hanging off i.
				if best[j] > best[i] + 1e-6 and not _stands(j, done):
					continue
				if not torn.is_empty() and torn.has(mini(i, j) * 1000003 + maxi(i, j)):
					continue
				var ap := pos[j]
				var asz := size[j]
				if ap.y + asz.y / 2 < bp.y - bsz.y / 2 + 0.03 or ap.y - asz.y / 2 > bp.y + bsz.y / 2 - 0.03:
					continue   # under it or over it, not beside it
				var d := Vector2(ap.x - bp.x, ap.z - bp.z)
				if d.length() > 1e-4:
					low.append(d.normalized())
			# What it rests on off-centre holds it up too: a beam with a wall at one end and a column under the other
			# spans between them.
			for u in holders:
				if u[2] == 1:
					var d := Vector2(pos[u[0]].x - bp.x, pos[u[0]].z - bp.z)
					if d.length() > 1e-4:
						low.append(d.normalized())
			for u in holders:
				if u[2] == 0 or meets[i]:
					continue
				var hd := Vector2(pos[u[0]].x - bp.x, pos[u[0]].z - bp.z)
				if hd.length() < 1e-4:
					continue
				hd = hd.normalized()
				for d in low:
					if hd.dot(d) < -0.3:
						meets[i] = 1
						break
		# Something standing squarely on supports gives them all its weight (a brick on the course below doesn't
		# hang off the bricks beside it); only what has nothing squarely under it leans on the rest.
		var only_square := square_total > 0.0
		if only_square:
			total = square_total
		var worst := 0.0
		var worst_at := Vector3.INF
		var top_part := 0.0
		var cx := mx[i] / maxf(load[i], 1e-9)
		var cz := mz[i] / maxf(load[i], 1e-9)
		for u in holders:
			if only_square and u[2] != 0:
				continue
			var j: int = u[0]
			var part: float = load[i] * u[1] / total
			if part > top_part:
				top_part = part
				holder[i] = j
			load[j] += part
			mx[j] += part * cx
			mz[j] += part * cz
			if u[2] == 2:
				if meets[i]:
					meets[j] = 1
				ls[j] += part
				sx[j] += part * cx
				sz[j] += part * cz
			if u[2] < 2:
				carried[j] += part
			# A slab on a column's head: the ring of slab round the head shears through past what it holds. Only the
			# slab's own weight and what reaches it sideways through the slab passes through that ring; a column standing
			# on the slab over the one below passes its load straight down through the slab's middle. A floor landing on
			# it from above (impact) comes through the ring too: that is how a falling floor punches the next one.
			if u[2] == 0 and punch_on and not punch_e.is_empty() and punch_e.has(u[3]):
				var pcap: float = punch_e[u[3]] * _strength(i)
				var through := part * minf((ls[i] + mass[i] + float(impact.get(i, 0.0))) / maxf(load[i], 1e-9), 1.0)
				punch_r[i] = maxf(punch_r[i], through / maxf(pcap, 1e-6))
				if through > pcap:
					punched[i] = j
					fail_at[i] = _joint_mid(i, j)
					_break(i, j, jt[u[3]])
			if u[2] == 2 and mat[i] != GLASS:
				# Shear: everything piece i passes sideways into j goes through the face where they meet, and that face
				# holds only so much before it slides off.
				var shear := shear_of[mat[i]] * _face_area(j, i) * _strength(i)
				var sr := part / maxf(shear, 1e-6)
				shear_r[i] = maxf(shear_r[i], sr)
				if sr > worst:
					worst = sr
					worst_at = _joint_mid(i, j)
				# The connection itself: bolts, welds, a seat or nails pass only so much sideways before they let go,
				# however strong the two members are.
				var t: int = jt[u[3]]
				if j_shear[t] >= 0.0 and part > j_shear[t] * _face_area(j, i) * _strength(i) * _tie(i, j):
					_break(i, j, t)
				if sr > 1.0 and debug_support:
					print("shear ", MAT_NAMES[mat[j]], "-", MAT_NAMES[mat[i]], " part ", part, " cap ", shear, " at ", bp)
			if u[2] == 0 or mat[i] == GLASS:
				continue
			var ap := pos[j]
			var asz := size[j]
			var lever := 0.0
			var hold := 0.0
			if u[2] == 1:
				# Off-centre: how far its centre sits beyond the edge of what it rests on, bending its own section.
				lever = Vector2(maxf(absf(bp.x - ap.x) - asz.x / 2, 0.0), maxf(absf(bp.z - ap.z) - asz.z / 2, 0.0)).length() * 2.0
				hold = bend_of[mat[i]] * bend_k[i] * minf(bsz.x, bsz.z) * bsz.y * bsz.y / 6.0 * 3.0 * _strength(i)
			else:
				lever = Vector2(ap.x - bp.x, ap.z - bp.z).length()
				hold = bend_of[mat[i]] * bend_k[i] * _section(j, i) * _strength(i)
				if not meets[i] and not inner[i]:
					hold *= CANTILEVER_K
			var ratio := part * lever * 0.5 / maxf(hold, 1e-6)
			var m_root := part * lever * 0.5   # the bending at this joint (tonne-metres)
			if u[2] == 2:
				# The moment at this joint from all the weight hanging beyond it: that weight times how far out from
				# the joint its centre lies, measured along the way from j to i. Along an overhang made of many
				# pieces this grows towards the root, so a long one gives where it meets its support.
				var dir := Vector2(bp.x - ap.x, bp.z - ap.z)
				if dir.length() > 1e-4:
					dir = dir.normalized()
					var lo := (ap - asz / 2).max(bp - bsz / 2)
					var hi2 := (ap + asz / 2).min(bp + bsz / 2)
					var joint := (lo + hi2) / 2
					var jv := Vector2(joint.x, joint.z)
					var spread := (Vector2(mx[i] - sx[i], mz[i] - sz[i]) - jv * (load[i] - ls[i])).dot(dir) * 0.5
					var hung := (Vector2(sx[i], sz[i]) - jv * ls[i]).dot(dir)
					var moment := maxf(spread + hung, 0.0) * part / maxf(load[i], 1e-9)
					ratio = maxf(ratio, moment * MOMENT_K / maxf(hold, 1e-6))
					m_root = maxf(m_root, moment * MOMENT_K)
			# A floor hanging as a cable: its joints have hinged and the cable's pull carries the weight. The pull is about
			# 2.5 times the weight passing through (HANG_PULL); bolts, welds and bars hold only so much of it.
			# Only where it lies in a span (weight from both sides meeting): a run reaching out to a free edge is a
			# cantilever, and bends.
			if u[2] == 2 and any_hang and run[i] and meets[i]:
				var t3: int = jt[u[3]]
				var tcap := j_tension[t3] if j_tension[t3] >= 0.0 else _hang_tension(i)
				var cap3 := tcap * _face_area(j, i) * _strength(i) * _tie(i, j)
				var pull3 := part * HANG_PULL
				if pull3 > cap3:
					tension_r[i] = maxf(tension_r.get(i, 0.0), pull3 / maxf(cap3, 1e-6))
					_break(i, j, t3)
				ratio = minf(ratio, HANG_BEND)
			# At the root of an overhang the connection has to hold the bending too: a welded or cast joint keeps the
			# member's whole strength, a bolted shear tab only part of it, a beam on a seat none (it slides off).
			elif u[2] == 2 and not meets[i] and not inner[i]:
				var t2: int = jt[u[3]]
				var jm := minf(j_moment[t2] * _tie(i, j), 1.0)
				if jm < 1.0 and ratio > 0.05 and ratio > jm:
					_break(i, j, t2)
				# Bending at the root pulls the top of the joint apart and presses the bottom together: the pull is
				# the moment over the lever between the two (two thirds of the joint's depth), taken by the top half of
				# the joint face. Bolts, welds, nails and mortar each hold only so much pull (Members.JOINTS tension),
				# so a heavy overhang tears off at its top fibre even where the connection's bending share would hold.
				elif j_tension[t2] >= 0.0:
					var depth := minf(ap.y + asz.y / 2, bp.y + bsz.y / 2) - maxf(ap.y - asz.y / 2, bp.y - bsz.y / 2)
					var pull := m_root / maxf(depth * 0.67, 0.05)
					var cap := j_tension[t2] * _face_area(j, i) * 0.5 * _strength(i) * _tie(i, j)
					if pull > cap:
						tension_r[i] = maxf(tension_r.get(i, 0.0), pull / maxf(cap, 1e-6))
						_break(i, j, t2)
			bend_r[i] = maxf(bend_r[i], ratio)
			if ratio > worst:
				worst = ratio
				worst_at = _joint_mid(i, j)
			if ratio > 1.0 and debug_support:
				print("bend ", MAT_NAMES[mat[j]], "-", MAT_NAMES[mat[i]], " kind ", u[2], " part ", part, " lever ", lever, " hold ", hold, " at ", bp)
		if worst > 1.0 and worst_at != Vector3.INF:
			fail_at[i] = worst_at
		_strain(i, worst, failed)
	# Hanging floors: one beyond its span with nothing held beyond it (a cantilever, not a span) has no way down after
	# all; the rest hang, and sag as a cable does, most in the middle.
	if any_hang:
		for i in range(first, last):
			if not run[i] or not done[i] or not mask[i]:
				continue
			var sp := _span_eff(i)
			if beyond[i] and not meets[i]:
				util[i] = maxf(util[i], 2.0)
				if not failed.has(i):
					failed.append(i)
				continue
			if beyond[i]:
				hanging[i] = 1
			hang_sag[i] = clampf(HANG_SAG * 2.0 * best[i] * clampf(best[i] / maxf(sp, 0.5), 0.0, 1.5), 0.0, 0.8)
		# What stands inside on a floor that hangs (partitions, furniture) can't stay up on it as it drapes: it slides
		# and tips off.
		if not hanging.is_empty():
			for i in range(first, last):
				if inner[i] and mask[i] and done[i] and host[i] >= 0 and hanging.has(host[i]) and not failed.has(i):
					failed.append(i)
	# 3. Crushing: everything standing on a piece against its own cross-section, and for a slender column or wall against
	# what it keeps once buckling is allowed for (chi). Timber lying flat is pressed across its grain (crush_k).
	for i in order:
		if mat[i] == GLASS or inner[i] or carried[i] <= 0.0:
			continue
		var crush := crush_of[mat[i]] * size[i].x * size[i].z * _strength(i) * crush_k[i] * chi_of[i]
		var cr := carried[i] / crush
		crush_r[i] = maxf(crush_r[i], cr)
		if chi_of[i] < 0.999:
			buckle_r[i] = maxf(buckle_r[i], cr)
			if cr > 1.0 and cr >= util[i]:
				fail_at[i] = pos[i]   # it bows out and kinks halfway up
		_strain(i, cr, failed)
		if carried[i] > crush and debug_support: print("crush ", MAT_NAMES[mat[i]], " load ", carried[i], " cap ", crush, " at ", pos[i])
	return failed


## Buckling, for one building's pieces still standing: how far each column or wall is free to bow and what that leaves
## it (eff_len, chi_of, ncr_of; see MemberChecks). Each column is followed from its foot up through its stacked pieces,
## and cut wherever a floor or beam still framing into its side braces it (within BRACE_REACH of a joint) or a floor
## rests on its head; the bows between those points are its unbraced lengths. Its foot is always held (by the ground or
## what it stands on). A column whose head nothing still braces or stands on bows as a flagpole from its last brace.
func buckling(first: int, last: int, mask: PackedByteArray, as_built := false) -> void:
	var chain := PackedInt32Array()
	var marks := PackedFloat64Array()
	for i in range(first, last):
		chi_of[i] = 1.0
		ncr_of[i] = 0.0
		eff_len[i] = 0.0
	if not buckle_on:
		return
	for i0 in range(first, last):
		if not comp[i0] or not mask[i0]:
			continue
		var d := down[i0]
		if d >= 0 and mask[d] and not _is_torn(d, i0):
			continue   # not the foot of its column: worked out from there
		chain.clear()
		var c := i0
		while c >= 0 and chain.size() < 64:
			chain.append(c)
			var u := up[c]
			if u < 0 or not mask[u] or _is_torn(c, u):
				break
			c = u
		marks.clear()
		marks.append(pos[chain[0]].y - size[chain[0]].y / 2)
		var free_top := false
		for k in chain.size():
			var ci := chain[k]
			var top := pos[ci].y + size[ci].y / 2
			if k == chain.size() - 1:
				if _carries(ci, mask) or _braced_at(ci, top, mask):
					marks.append(top)
				else:
					free_top = true
			elif _braced_at(ci, top, mask) or _braced_at(chain[k + 1], top, mask):
				marks.append(top)
		var top_y := pos[chain[-1]].y + size[chain[-1]].y / 2
		for ci in chain:
			var y := pos[ci].y
			var lo := marks[0]
			var hi := top_y
			var kk := MemberChecks.K_BRACED
			var found := false
			for m in range(1, marks.size()):
				if y <= marks[m] + 1e-4:
					lo = marks[m - 1]
					hi = marks[m]
					found = true
					break
			if not found:
				lo = marks[-1]
				hi = top_y
				if free_top:
					kk = MemberChecks.K_FREE
			var l := maxf(hi - lo, size[ci].y) * kk
			var t := minf(size[ci].x, size[ci].z)
			if _sheathed(ci, mask):
				t = maxf(size[ci].x, size[ci].z)
			var lb := MemberChecks.rel_slenderness(l, t, fam_s[ci])
			eff_len[ci] = l
			chi_of[ci] = MemberChecks.chi(lb, fam_s[ci])
			if not as_built and design_chi.size() == n:
				chi_of[ci] = minf(chi_of[ci] / maxf(design_chi[ci], 0.02), 1.0)
			if lb > MemberChecks.LAMBDA_0:
				ncr_of[ci] = MemberChecks.euler_load(crush_of[mat[ci]] * size[ci].x * size[ci].z * crush_k[ci], lb)


## How far piece i reaches out from a support before it needs something under it (its span, by how well it is tied).
func _span_eff(i: int) -> float:
	var sp := span_of[mat[i]] * reach_k[i]
	return maxf(sp, 1.0) if bearing[i] else sp


## What a hanging floor's own material holds pulled apart where no connection says otherwise (t per m2 of joint face):
## concrete through its bars (more for more bar), steel itself.
func _hang_tension(i: int) -> float:
	var t: float = MemberChecks.HANG_TENSION.get(fam_s[i], 0.0)
	if rebar[i] > 0.0:
		t *= clampf(rebar[i] / Members.REBAR_REF, 0.3, 1.8)
	return t


func _is_torn(i: int, j: int) -> bool:
	return not torn.is_empty() and torn.has(mini(i, j) * 1000003 + maxi(i, j))


## Whether a floor or beam still standing frames into the side of piece i near height y.
func _braced_at(i: int, y: float, mask: PackedByteArray) -> bool:
	for e in range(nb_start[i], nb_start[i + 1]):
		var j := nb[e]
		if not bracing[j] or not mask[j] or _is_torn(i, j):
			continue
		var jlo := pos[j].y - size[j].y / 2
		var jhi := pos[j].y + size[j].y / 2
		var ilo := pos[i].y - size[i].y / 2
		var ihi := pos[i].y + size[i].y / 2
		if jhi <= ilo + 0.03 or jlo >= ihi - 0.03:
			continue   # under it or on it, not beside it
		if jlo <= y + 0.3 and jhi >= y - MemberChecks.BRACE_REACH:
			return true
	return false


## Whether sheathing still standing is fixed to piece i (it braces a stud along its thin side).
func _sheathed(i: int, mask: PackedByteArray) -> bool:
	for e in range(nb_start[i], nb_start[i + 1]):
		var j := nb[e]
		if sheathed[j] and mask[j]:
			return true
	return false


## Tip-over: every connected part of the building that still stands (pieces joined to each other, including the
## insides and glass) has its centre of mass checked against the outline (the bounding rectangle, in x and z) of its
## pieces that stand on the ground. Groups made only of the insides are left alone. If the centre lies outside it by more than TIP_MARGIN the whole part topples:
## all of it fails at once, and the falling code breaks it into sections. One breadth-first walk, so O(n).
func _tip_over(first: int, last: int, mask: PackedByteArray, done: PackedByteArray, failed: PackedInt32Array) -> void:
	if live_first.has(first):
		return
	var seen := PackedByteArray()
	seen.resize(last - first)
	var group := PackedInt32Array()
	for s0 in range(first, last):
		if seen[s0 - first] or not mask[s0] or not done[s0]:
			continue
		group.clear()
		group.append(s0)
		seen[s0 - first] = 1
		var k := 0
		var m := 0.0
		var cx := 0.0
		var cz := 0.0
		var lo := Vector2(INF, INF)
		var hi2 := Vector2(-INF, -INF)
		var structural := false
		while k < group.size():
			var i := group[k]
			k += 1
			if not inner[i]:
				structural = true
			m += mass[i]
			cx += mass[i] * pos[i].x
			cz += mass[i] * pos[i].z
			if grounded[i]:
				lo = lo.min(Vector2(pos[i].x - size[i].x / 2, pos[i].z - size[i].z / 2))
				hi2 = hi2.max(Vector2(pos[i].x + size[i].x / 2, pos[i].z + size[i].z / 2))
			for e in range(nb_start[i], nb_start[i + 1]):
				var j := nb[e]
				if j < first or j >= last or seen[j - first] or not mask[j] or not done[j]:
					continue
				if not torn.is_empty() and torn.has(mini(i, j) * 1000003 + maxi(i, j)):
					continue
				seen[j - first] = 1
				group.append(j)
		# A piece of furniture or fittings on its own (a barrier arm on its post) is fixed where it stands.
		if m <= 0.0 or lo.x == INF or not structural:
			continue
		var c := Vector2(cx, cz) / m
		var out := Vector2(maxf(maxf(lo.x - c.x, c.x - hi2.x), 0.0), maxf(maxf(lo.y - c.y, c.y - hi2.y), 0.0)).length()
		if out <= TIP_MARGIN:
			continue
		if debug_support:
			print("tip over: ", group.size(), " pieces, centre ", c, " outside ", lo, " - ", hi2, " by ", out)
		for i in group:
			done[i] = 0
			failed.append(i)


## Toppling, before anything else: every connected part of the building still standing (whatever its floors could
## reach on their own) has its centre of mass checked against the outline of its pieces on the ground. A tall one whose
## centre lies more than TIP_MARGIN outside goes over as one mass (see TOPPLE_HEIGHT): it is recorded in topples, and
## its pieces are marked so the rest of the check leaves them out (they fail). Its pieces on the ground are not part of
## it: they are the stumps it turns on. Returns the marks.
func _rigid_tip(first: int, last: int, mask: PackedByteArray) -> PackedByteArray:
	var skip := PackedByteArray()
	skip.resize(n)
	if live_first.has(first):
		return skip
	var seen := PackedByteArray()
	seen.resize(last - first)
	var group := PackedInt32Array()
	for s0 in range(first, last):
		if seen[s0 - first] or not mask[s0] or not grounded[s0] or not holds[s0]:
			continue
		group.clear()
		group.append(s0)
		seen[s0 - first] = 1
		var k := 0
		var m := 0.0
		var c := Vector3.ZERO
		var lo := Vector2(INF, INF)
		var hi2 := Vector2(-INF, -INF)
		var y0 := INF
		var y1 := -INF
		var structural := 0
		while k < group.size():
			var i := group[k]
			k += 1
			if not inner[i]:
				structural += 1
			m += mass[i]
			c += mass[i] * pos[i]
			y0 = minf(y0, pos[i].y - size[i].y / 2)
			y1 = maxf(y1, pos[i].y + size[i].y / 2)
			# A piece on the ground holds the part up only if something of it stands on that piece: a footing whose
			# column has gone holds up nothing.
			if grounded[i] and holds[i] and _carries(i, mask):
				lo = lo.min(Vector2(pos[i].x - size[i].x / 2, pos[i].z - size[i].z / 2))
				hi2 = hi2.max(Vector2(pos[i].x + size[i].x / 2, pos[i].z + size[i].z / 2))
			if not holds[i]:
				continue
			for e in range(nb_start[i], nb_start[i + 1]):
				var j := nb[e]
				if j < first or j >= last or seen[j - first] or not mask[j]:
					continue
				if not torn.is_empty() and torn.has(mini(i, j) * 1000003 + maxi(i, j)):
					continue
				seen[j - first] = 1
				group.append(j)
		if structural < TOPPLE_MIN_PIECES or y1 - y0 < TOPPLE_HEIGHT or m <= 0.0 or lo.x == INF:
			continue
		c /= m
		var cxz := Vector2(c.x, c.z)
		var edge := cxz.clamp(lo, hi2)
		if debug_tip:
			print("tip group ", group.size(), " h ", y1 - y0, " centre ", c, " outline ", lo, " - ", hi2)
		if cxz.distance_to(edge) <= TIP_MARGIN:
			# Standing on its footprint as a whole, it may still go over higher up: a storey cut on one side leaves
			# only its other side's columns and walls carrying everything above them (see _section_tip).
			var t := _section_tip(group, y1)
			if not t.is_empty():
				for i in t.members:
					skip[i] = 1
				topples.append(t)
			continue
		# The pivot: the point of the supports' outline nearest the centre, at the top of the supports standing there.
		var top := 0.0
		var members := PackedInt32Array()
		for i in group:
			if grounded[i]:
				if not holds[i] or not _carries(i, mask):
					continue
				var d := Vector2(maxf(absf(pos[i].x - edge.x) - size[i].x / 2, 0.0), maxf(absf(pos[i].z - edge.y) - size[i].z / 2, 0.0)).length()
				if d < 1.5:
					top = maxf(top, pos[i].y + size[i].y / 2)
				continue
			members.append(i)
			skip[i] = 1
		if debug_support:
			print("topple: ", members.size(), " pieces, centre ", c, " pivot ", edge, " at ", top)
		topples.append({"members": members, "pivot": Vector3(edge.x, top, edge.y), "dir": (cxz - edge).normalized()})
	return skip


## Toppling at a storey: the part standing on its footprint as a whole is cut across, just above the foot of each of its
## columns and walls (the bearing pieces at least SECTION_MIN_H tall), and what lies above each cut is weighed against
## the outline of the bearing pieces crossing it. Above a storey whose columns are gone along one side, the weight of
## the floors over the missing half sits outside what is left: the part above goes over as one mass, turning on the
## top of that storey's remaining columns, instead of hanging off them by its welded beams. An intact building's
## columns and walls span its whole plan at every storey, so nothing of it goes over. Returns the topple ({members,
## pivot, dir}, as _rigid_tip) of the lowest such storey, or {} when every one holds.
const SECTION_MIN_H := 1.0
const SECTION_UP := 0.06     # m above the foot of a column where the cut is taken

func _section_tip(group: PackedInt32Array, y_top: float) -> Dictionary:
	var feet := PackedFloat64Array()
	var cols := PackedInt32Array()
	for i in group:
		if inner[i] or not holds[i] or not bearing[i] or size[i].y < 0.25:
			continue
		cols.append(i)
		if size[i].y >= SECTION_MIN_H and not grounded[i]:
			feet.append(snappedf(pos[i].y - size[i].y / 2, 0.1))
	if feet.size() < 2:
		return {}
	feet.sort()
	var levels := PackedFloat64Array()
	for h in feet:
		if levels.is_empty() or h > levels[levels.size() - 1] + 0.05:
			if y_top - h >= TOPPLE_HEIGHT:
				levels.append(h)
	if levels.is_empty():
		return {}
	# The weight above each cut: every piece is added to the band between the cuts its centre lies between, and the
	# bands summed from the top down.
	var k := levels.size()
	var bm := PackedFloat64Array(); bm.resize(k)
	var bx := PackedFloat64Array(); bx.resize(k)
	var bz := PackedFloat64Array(); bz.resize(k)
	var bn := PackedInt32Array(); bn.resize(k)
	for i in group:
		var b := levels.bsearch(pos[i].y - SECTION_UP) - 1
		if b < 0:
			continue
		bm[b] += mass[i]
		bx[b] += mass[i] * pos[i].x
		bz[b] += mass[i] * pos[i].z
		if not inner[i]:
			bn[b] += 1
	var m := 0.0
	var cx := 0.0
	var cz := 0.0
	var count := 0
	var above_m := PackedFloat64Array(); above_m.resize(k)
	var above_c := PackedVector2Array(); above_c.resize(k)
	var above_n := PackedInt32Array(); above_n.resize(k)
	for b in range(k - 1, -1, -1):
		m += bm[b]; cx += bx[b]; cz += bz[b]; count += bn[b]
		above_m[b] = m
		above_c[b] = Vector2(cx, cz) / maxf(m, 1e-9)
		above_n[b] = count
	for b in k:
		if above_n[b] < TOPPLE_MIN_PIECES or above_m[b] <= 0.0:
			continue
		var h := levels[b] + SECTION_UP
		var lo := Vector2(INF, INF)
		var hi2 := Vector2(-INF, -INF)
		for i in cols:
			if pos[i].y - size[i].y / 2 < h and pos[i].y + size[i].y / 2 > h:
				lo = lo.min(Vector2(pos[i].x - size[i].x / 2, pos[i].z - size[i].z / 2))
				hi2 = hi2.max(Vector2(pos[i].x + size[i].x / 2, pos[i].z + size[i].z / 2))
		if lo.x == INF:
			continue   # nothing bearing crosses this cut: what is above hangs, which the reach search sorts out
		var c := above_c[b]
		var edge := c.clamp(lo, hi2)
		if c.distance_to(edge) <= TIP_MARGIN:
			continue
		var members := PackedInt32Array()
		for i in group:
			if pos[i].y > h:
				members.append(i)
		if debug_support or debug_tip:
			print("topple at a storey: ", members.size(), " pieces above ", h, ", centre ", c, " outside ", lo, " - ", hi2)
		return {"members": members, "pivot": Vector3(edge.x, h, edge.y), "dir": (c - edge).normalized()}
	return {}


## For each interior piece, the structural piece its weight ends up on: the one it stands on, or failing that the host
## of the interior piece it stands on (a lamp on a desk on a floor) or, for a panel held only at its sides, of the
## one beside it. What hangs, and whatever finds no host, adds no weight (a light's few kilos go uncounted, as before).
func _find_hosts() -> void:
	host.resize(n)
	host.fill(-1)
	for i in n:
		if not inner[i] or hangs[i]:
			continue
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if not inner[j] and _rests_on(i, j):
				host[i] = j
				break
	for pass_n in 8:
		var changed := false
		for i in n:
			if not inner[i] or hangs[i] or host[i] >= 0:
				continue
			var side := -1
			for e in range(nb_start[i], nb_start[i + 1]):
				var j := nb[e]
				if not inner[j] or host[j] < 0:
					continue
				if _rests_on(i, j):
					side = host[j]
					break
				if side < 0:
					side = host[j]
			if side >= 0:
				host[i] = side
				changed = true
		if not changed:
			break


## Whether anything still standing rests on piece i's top face.
func _carries(i: int, mask: PackedByteArray) -> bool:
	for e in range(nb_start[i], nb_start[i + 1]):
		var j := nb[e]
		if mask[j] and holds[j] and not inner[j] and _rests_on(j, i):
			if torn.is_empty() or not torn.has(mini(i, j) * 1000003 + maxi(i, j)):
				return true
	return false


## Whether piece j stands squarely on something still held up (a post on the floor under it).
func _stands(j: int, done: PackedByteArray) -> bool:
	if grounded[j]:
		return true
	for e in range(nb_start[j], nb_start[j + 1]):
		var m := nb[e]
		if done[m] and holds[m] and not inner[m] and _on_top(m, j):
			return true
	return false


## Whether piece b rests on top of piece a's upper face.
func _rests_on(b: int, a: int) -> bool:
	return pos[b].y > pos[a].y and absf(absf(pos[a].y - pos[b].y) - (size[a].y + size[b].y) / 2) < 0.04


## Marks piece j, hanging from `from` at `cost`, as held, and with it everything that hangs under it in turn (a rod,
## the ceiling panel on it, the lights under that).
func _hang_down(j: int, from: int, cost: float, best: PackedFloat64Array, done: PackedByteArray, order: PackedInt32Array, parent: PackedInt32Array, mask: PackedByteArray) -> void:
	var stack := PackedInt32Array([j])
	var up := PackedInt32Array([from])
	while not stack.is_empty():
		var x := stack[-1]
		var u := up[-1]
		stack.resize(stack.size() - 1)
		up.resize(up.size() - 1)
		if done[x] or cost >= best[x] - 1e-6:
			continue
		best[x] = cost
		done[x] = 1
		order.append(x)
		if debug_support:
			parent[x] = u
		if not holds[x]:
			continue
		var low := pos[x].y - size[x].y / 2
		for e in range(nb_start[x], nb_start[x + 1]):
			var y := nb[e]
			if done[y] or not mask[y] or not hangs[y]:
				continue
			if not torn.is_empty() and torn.has(mini(x, y) * 1000003 + maxi(x, y)):
				continue
			# What hangs is held by its connection pulling straight down: more weight than that holds and it drops.
			var t: int = jt[e]
			if j_tension[t] >= 0.0 and mass[y] > j_tension[t] * _face_area(x, y):
				continue
			if absf(pos[y].y + size[y].y / 2 - low) < 0.04:
				stack.append(y)
				up.append(x)


## The middle of the face where pieces a and b meet (of the overlap of their boxes).
func _joint_mid(a: int, b: int) -> Vector3:
	var lo := (pos[a] - size[a] / 2).max(pos[b] - size[b] / 2)
	var hi := (pos[a] + size[a] / 2).min(pos[b] + size[b] / 2)
	return (lo + hi) / 2


## Whether piece b stands on piece a: resting on its top face, with b's centre over it (give or take 25 cm).
func _on_top(a: int, b: int) -> bool:
	var ap := pos[a]
	var bp := pos[b]
	var asz := size[a]
	if bp.y <= ap.y or absf(absf(ap.y - bp.y) - (asz.y + size[b].y) / 2) > 0.04:
		return false
	return absf(bp.x - ap.x) <= asz.x / 2 + 0.25 and absf(bp.z - ap.z) <= asz.z / 2 + 0.25


func _overlap(a: int, b: int) -> Vector3:
	var lo := (pos[a] - size[a] / 2).max(pos[b] - size[b] / 2)
	var hi := (pos[a] + size[a] / 2).min(pos[b] + size[b] / 2)
	return (hi - lo).abs()


## The area where two pieces touch: the two largest extents of their overlap (the third is about zero).
func _face_area(a: int, b: int) -> float:
	var e := _overlap(a, b)
	var lo := minf(e.x, minf(e.y, e.z))
	return maxf(_two_largest(e), 0.01)


func _two_largest(e: Vector3) -> float:
	var v := [e.x, e.y, e.z]
	v.sort()
	return v[1] * v[2]


## The bending section of the joint between two pieces: width times depth squared over six. Depth is the joint's
## height (a slab bends over its thickness), width the other way along the face.
func _section(a: int, b: int) -> float:
	var e := _overlap(a, b)
	return maxf(maxf(e.x, e.z) * e.y * e.y / 6.0, 0.0005)


## A binary heap of (cost, piece) in two flat arrays, cheapest on top. Equal costs come off lowest piece first, so
## the order the search takes (which, with standing on something taking back part of the reach, can decide where a
## marginal piece is held from) depends only on the pieces and costs themselves, never on what else happens to be in
## the heap: furnishing a building's insides, whose pieces lead to nothing of the structure, can't change whether
## its sills and lintels stand.
var hc := PackedFloat64Array()
var hi := PackedInt32Array()

func _before(a: int, b: int) -> bool:
	return hc[a] < hc[b] or (hc[a] == hc[b] and hi[a] < hi[b])


func _push(c: float, i: int) -> void:
	hc.append(c)
	hi.append(i)
	var k := hc.size() - 1
	while k > 0:
		var p := (k - 1) >> 1
		if not _before(k, p):
			break
		var tc := hc[p]; hc[p] = hc[k]; hc[k] = tc
		var ti := hi[p]; hi[p] = hi[k]; hi[k] = ti
		k = p


func _pop() -> void:
	var last := hc.size() - 1
	hc[0] = hc[last]
	hi[0] = hi[last]
	hc.resize(last)
	hi.resize(last)
	var k := 0
	var sz := last
	while true:
		var l := 2 * k + 1
		var r := l + 1
		var m := k
		if l < sz and _before(l, m): m = l
		if r < sz and _before(r, m): m = r
		if m == k: break
		var tc := hc[m]; hc[m] = hc[k]; hc[k] = tc
		var ti := hi[m]; hi[m] = hi[k]; hi[k] = ti
		k = m
