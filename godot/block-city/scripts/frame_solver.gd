class_name FrameSolver
extends StructureSolver
## The structural check as a real frame analysis (native/, the BlockFrame extension in C++). It finds which pieces still
## have a way to the ground and what topples exactly as StructureSolver does, but the weight is no longer passed down
## piece by piece: every standing piece of the structure becomes a body with six ways to move, every face where two
## of them touch a set of springs as stiff as the two materials and the connection (welded, bolted, a beam on its seat,
## mortar...), and the whole building is solved at once, as engineering software solves a frame. Each face then tells
## the true forces through it: pressing, pulling, sliding both ways, twisting and bending both ways. A floor sags before
## it fails, and when a column goes its load really moves to the columns beside it. Steel yields and stays bent at a
## plastic hinge, concrete and masonry crack and lose stiffness, and both are kept from run to run.
##
## What it fills is what StructureSolver fills (failures, overloads, torn connections, the overlays' arrays), plus how
## far each piece has moved and bows (disp, sag). With the extension missing (available() false), PieceWorld keeps
## to StructureSolver.

## Stiffness of each material (tonnes-force per square metre), the section already in it: steel and aluminium members
## are I-sections and tubes, so a solid box of them is far stiffer than the member (their density in Structure is
## also below the metal's own); concrete is cracked a little in service, as the design codes take it. G is the shear
## stiffness. tension: what the material holds pulling apart where nothing else says (concrete and precast through
## their bars). ductile: yields and stays bent. cracks: cracks and softens before it breaks.
const STIFF := {
	"concrete": {"E": 1.8e6, "G": 7.5e5, "tension": 260.0, "cracks": 1},
	"steel": {"E": 1.0e7, "G": 3.9e6, "tension": 6000.0, "ductile": 1},
	"wood": {"E": 1.0e6, "G": 6.5e4, "tension": 360.0},
	"brick": {"E": 4.0e5, "G": 1.6e5, "tension": 20.0, "cracks": 1},
	"stone": {"E": 1.2e6, "G": 5.0e5, "tension": 22.0, "cracks": 1},
	"glass": {"E": 7.0e6, "G": 2.9e6, "tension": 5.0},
	"fixture": {"E": 1.0e5, "G": 4.0e4, "tension": 5.0},
	"brick_buff": {"E": 3.5e5, "G": 1.4e5, "tension": 17.0, "cracks": 1},
	"brick_dark": {"E": 6.0e5, "G": 2.4e5, "tension": 30.0, "cracks": 1},
	"sandstone": {"E": 8.0e5, "G": 3.2e5, "tension": 18.0, "cracks": 1},
	"granite": {"E": 2.5e6, "G": 1.0e6, "tension": 45.0, "cracks": 1},
	"precast": {"E": 2.2e6, "G": 9.0e5, "tension": 300.0, "cracks": 1},
	"aluminium": {"E": 3.5e6, "G": 1.3e6, "tension": 2500.0, "ductile": 1},
	"plaster": {"E": 1.5e5, "G": 6.0e4, "tension": 10.0},
	"ceiling_tile": {"E": 2.0e4, "G": 8.0e3, "tension": 1.0},
	"fabric": {"E": 1.0e3, "G": 4.0e2, "tension": 4.0},
	"roof_tile": {"E": 4.0e5, "G": 1.6e5, "tension": 15.0},
	"shingle": {"E": 4.0e5, "G": 1.6e5, "tension": 40.0},
	"corrugated": {"E": 5.0e6, "G": 1.9e6, "tension": 900.0, "ductile": 1},
}
## How much of a member's full bending stiffness each connection passes on: a weld or a cast joint all of it, a
## bolted shear tab a part, a beam on its seat almost none (it turns freely: a pin).
const JOINT_ROT := {"contact": 1.0, "continuous": 1.0, "cast": 1.0, "welded": 1.0, "bolted": 0.35, "bearing": 0.02,
	"mortar": 1.0, "nailed": 0.25}
## Connections that only press: a beam on its seat and mortar beds open where they would pull, and rock on an edge
## when the weight on them no longer reaches past the bending, instead of holding on in tension. (So does a plain
## contact between materials that hold little pull, such as stacked stone.)
const JOINT_UNI := ["bearing", "mortar"]
## What mortar holds pulling apart (t/m2) in the frame check: about 0.15 MPa, a fair bond for brick in lime-cement
## mortar. StructureSolver's figure (Members.JOINTS) is lower because it only ever looks at the root of an overhang,
## where the whole moment is put on the top of one joint; the frame check sees every joint's own small pulls (a wall
## shortening under load beside a stiffer steel frame), which a real wall shrugs off.
const MORTAR_BOND := 15.0
## Infill touches its frame only loosely: it is built into the bay after the frame, with a gap packed at the top, so
## it shares only this much of the stiffness of a full joint with the columns and beams around it.
const INFILL_GAP := 0.1
## Strength kept in reserve: the analysis is linear (no arching across a masonry opening, no membrane action in a
## floor, no load finding its way round a yielded joint other than by the hinges and cracks it models), so it finds
## a little more stress in an untouched building than the building really has. Every material holds this much more
## than StructureSolver.STRENGTH says, so both checks agree that what is built stands.
const RESERVE := 1.1
## Cladding sheets meet the next sheet only at a lapped edge with a few screws: each is carried by the frame it is
## fixed to, not by its neighbour, so sheet to sheet they share only this much of a full joint's stiffness.
const SHEET_LAP := 0.05
## A piece that moves further than this (m) under its own weight is not held (it turns on a pin, or hangs on a face
## that can't hold it): it fails straight away, like a piece with no way down.
const LOOSE := 0.75

var native: Object           ## the BlockFrame doing the analysis
## How far each piece has moved (m) and how far it bows between its supports or along its own length (m), from the
## last run; flags: 1 a plastic hinge in or at it, 2 cracked.
var disp := PackedVector3Array()
var sag := PackedFloat32Array()
var flags := PackedByteArray()
var frame_ms := 0.0          ## time in the frame analysis itself in the last run (ms)
var frame_dofs := 0          ## size of the largest system solved in the last run
var frame_solves := 0        ## analyses in the last run (one per building per pass)
var debug_frame := false     ## prints what the frame analysis finds loose
## Per piece: whether it is part of the frame model (it holds something up, and is not the insides or hung).
var modelled := PackedByteArray()
## Per piece not in the model: the modelled piece its weight goes to (the insides to their host; glass, trim and what
## hangs to the modelled piece they touch most), or -1.
var lump_to := PackedInt32Array()
## Whether the extension has the member checks (buckling, punching, grain); an older build leaves them to the classic
## check's figures only.
var members_native := false


static func available() -> bool:
	return ClassDB.class_exists("BlockFrame")


func _init(p: Array[Structure.Piece], r: Array, inside := PackedByteArray()) -> void:
	super(p, r, inside)
	native = ClassDB.instantiate("BlockFrame")
	disp.resize(n)
	sag.resize(n)
	flags.resize(n)
	modelled.resize(n)
	lump_to.resize(n)
	lump_to.fill(-1)
	for i in n:
		modelled[i] = 1 if holds[i] and not inner[i] and not hangs[i] else 0
	for i in n:
		if modelled[i]:
			continue
		if inner[i]:
			lump_to[i] = host[i] if host[i] >= 0 and modelled[host[i]] else -1
			continue
		var best_a := 0.0
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if modelled[j]:
				var a := _face_area(i, j)
				if a > best_a:
					best_a = a
					lump_to[i] = j
	var tied := PackedByteArray()
	tied.resize(n)
	for i in n:
		tied[i] = 1 if p[i].bolted else 0
	native.set_pieces(pos, size, mat, grounded, tied)
	# The building's own reinforcing, as StructureSolver reads it: bending strength (bend_k) and concrete's pull
	# through its bars (by its steel ratio against the usual one). StructureSolver's tie (a building's redundancy,
	# scaling what its connections hold) stays out: redundancy is what the frame analysis works out for itself, as
	# the load finds the other ways down, and scaling the connections as well would count it twice (the top storey
	# of a building cut on one side tore apart before its first floor gave).
	var tens_k := PackedFloat32Array()
	tens_k.resize(n)
	for i in n:
		tens_k[i] = clampf(rebar[i] / Members.REBAR_REF, 0.3, 1.8) if rebar.size() == n and rebar[i] >= 0.0 else 1.0
	native.set_piece_factors(bend_k if bend_k.size() == n else PackedFloat32Array(), tens_k,
		PackedFloat32Array())
	var ca := PackedInt32Array()
	var cb := PackedInt32Array()
	var ct := PackedInt32Array()
	var cw := PackedFloat32Array()
	for i in n:
		if not modelled[i]:
			continue
		for e in range(nb_start[i], nb_start[i + 1]):
			var j := nb[e]
			if j <= i or not modelled[j]:
				continue
			ca.append(i)
			cb.append(j)
			ct.append(jt[e])
			var wk := 1.0
			if (infill[i] and frame[j]) or (infill[j] and frame[i]):
				wk = INFILL_GAP
			elif p[i].role == "sheathing" and p[j].role == "sheathing":
				wk = SHEET_LAP
			cw.append(wk)
	native.set_contacts(ca, cb, ct, cw)
	# The member checks (MemberChecks): timber across its grain, and what each slab-on-column ring holds before the slab
	# punches through (buckling goes in before every solve, as the bracing changes).
	members_native = native.has_method("set_buckling")
	if members_native:
		native.set_crush_k(crush_k)
		var caps := PackedFloat32Array()
		caps.resize(ca.size())
		for k in ca.size():
			caps[k] = punch_pair.get(mini(ca[k], cb[k]) * 1000003 + maxi(ca[k], cb[k]), 0.0) if punch_on else 0.0
		native.set_punching(caps)
	var mats: Array = []
	for m in MAT_NAMES:
		var d: Dictionary = STIFF[m].duplicate()
		d.crush = STRENGTH[m].crush * RESERVE
		d.bend = STRENGTH[m].bend * RESERVE
		d.shear = STRENGTH[m].shear * RESERVE
		d.tension = d.tension * RESERVE
		mats.append(d)
	native.set_materials(mats)
	var joints: Array = []
	for jn in Members.JOINT_NAMES:
		var d: Dictionary = Members.JOINTS[jn].duplicate()
		# A connection kind added later without its own figure here passes on bending stiffness in proportion to the
		# bending strength it keeps (a pin none, a moment connection all of it).
		d.rot = JOINT_ROT.get(jn, clampf(float(d.get("moment", 1.0)), 0.02, 1.0))
		d.uni = 1 if jn in JOINT_UNI else 0
		if jn == "mortar":
			d.tension = MORTAR_BOND
		joints.append(d)
	native.set_joint_types(joints)
	# Damage goes in as the strength StructureSolver gives it (_strength: reinforced concrete holds until its bars
	# yield, plain concrete and masonry lose theirs faster), so both checks weaken a damaged piece alike.
	native.set_param("damage_weakens", 1.0)


func failures(which: Array, mask: PackedByteArray) -> PackedInt32Array:
	frame_ms = 0.0
	frame_dofs = 0
	frame_solves = 0
	for k in which:
		for i in range(ranges[k][0], ranges[k][0] + ranges[k][1]):
			disp[i] = Vector3.ZERO
			sag[i] = 0.0
	return super(which, mask)


func _publish(failed: PackedInt32Array) -> void:
	super(failed)
	_shown_lock.lock()
	_shown["disp"] = disp.duplicate()
	_shown["sag"] = sag.duplicate()
	_shown["flags"] = flags.duplicate()
	_shown_lock.unlock()


## One pass over one building: which pieces still have a way to the ground (any way: the frame analysis, not a reach,
## decides whether a long way holds), what topples, then the analysis of what stands.
func _support_pass(first: int, count: int, mask: PackedByteArray) -> PackedInt32Array:
	var last := first + count
	var skip := _rigid_tip(first, last, mask)
	var done := PackedByteArray()
	done.resize(n)
	var queue := PackedInt32Array()
	var rank := PackedInt32Array()
	rank.resize(n)
	for i in range(first, last):
		if mask[i] and grounded[i] and not skip[i]:
			done[i] = 1
			queue.append(i)
	var hang_best := PackedFloat64Array()
	var hang_order := PackedInt32Array()
	var at := 0
	while at < queue.size():
		var i := queue[at]
		at += 1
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
			if hangs[j] and absf(bp.y + bsz.y / 2 - (ap.y - asz.y / 2)) < 0.04:
				if hang_best.is_empty():
					hang_best.resize(n)
					hang_best.fill(INF)
				_hang_down(j, i, 0.0, hang_best, done, hang_order, PackedInt32Array(), mask)
				continue
			if inner[i] and not inner[j]:
				continue
			if infill[i] and frame[j]:
				continue
			if hangs[i]:
				continue
			# Nothing is held up by what rests on top of it: a floor does not hang from the wall standing on it.
			if bp.y + bsz.y / 2 <= ap.y - asz.y / 2 + 0.03:
				continue
			done[j] = 1
			rank[j] = rank[i] + 1
			queue.append(j)
	var failed := PackedInt32Array()
	for i in range(first, last):
		if mask[i] and not done[i]:
			failed.append(i)
	for i in range(first, last):
		var h := host[i]
		if mask[i] and done[i] and inner[i] and h >= first and h < last and not done[h]:
			done[i] = 0
			failed.append(i)
	_tip_over(first, last, mask, done, failed)

	# The frame: every modelled piece still held, loaded with its own weight, what lands on it, and the weight of what
	# it carries without that being part of the frame (the rooms' insides, its glass, the dressing on it).
	var active := PackedByteArray()
	active.resize(n)
	var loads := PackedFloat64Array()
	loads.resize(n)
	var any := false
	for i in range(first, last):
		if not mask[i] or not done[i]:
			continue
		var w := mass[i] + float(impact.get(i, 0.0))
		if modelled[i]:
			active[i] = 1
			loads[i] += w
			any = true
		else:
			var h := lump_to[i]
			if h >= first and h < last and mask[h] and done[h]:
				loads[h] += w
	if not any:
		return failed
	var keys := PackedInt64Array()
	for k in torn:
		keys.append(k)
	var lost := PackedFloat32Array()
	if not damage.is_empty():
		lost.resize(n)
		for i in range(first, last):
			if active[i] and damage.size() > i and damage[i] > 0.0:
				lost[i] = 1.0 - _strength(i)
	if members_native:
		buckling(first, last, mask)
		native.set_buckling(chi_of, ncr_of)
	var ok: bool = native.solve(active, loads, lost, keys, rank)
	frame_ms += native.get_last_ms()
	frame_dofs = maxi(frame_dofs, native.get_last_dofs())
	frame_solves += 1
	if not ok:
		push_warning("frame analysis failed; this pass falls back to the reach check")
		return failed
	var u: PackedFloat32Array = native.get_util()
	var cr: PackedFloat32Array = native.get_crush()
	var be: PackedFloat32Array = native.get_bend()
	var sh: PackedFloat32Array = native.get_shear()
	var te: PackedFloat32Array = native.get_tension()
	var ld: PackedFloat32Array = native.get_load()
	var hd: PackedInt32Array = native.get_holder()
	var dp: PackedVector3Array = native.get_disp()
	var sg: PackedFloat32Array = native.get_sag()
	var fa: PackedVector3Array = native.get_fail_at()
	var fl: PackedByteArray = native.get_flags()
	var br: PackedInt32Array = native.get_broken()
	var bk: PackedFloat32Array = native.get_buckle() if members_native else PackedFloat32Array()
	for k in range(0, br.size(), 3):
		_break(br[k], br[k + 1], br[k + 2])
	for i in range(first, last):
		if not active[i]:
			continue
		crush_r[i] = cr[i]
		if not bk.is_empty() and bk[i] > 0.0:
			buckle_r[i] = bk[i]
			crush_r[i] = maxf(cr[i], bk[i])
		bend_r[i] = be[i]
		shear_r[i] = sh[i]
		load_of[i] = ld[i]
		holder[i] = hd[i]
		disp[i] = dp[i]
		sag[i] = sg[i]
		flags[i] = fl[i]
		if te[i] > 1.0:
			tension_r[i] = te[i]
		var r := u[i]
		if r > 1.0:
			fail_at[i] = fa[i]
		if dp[i].length() > LOOSE:
			if debug_frame: print("loose ", i, " ", dp[i])
			util[i] = maxf(util[i], r)
			if not failed.has(i):
				failed.append(i)
			continue
		_strain(i, r, failed)
	# What the frame doesn't model keeps the load figure of what it hangs on, for the overlays.
	for i in range(first, last):
		if mask[i] and done[i] and not active[i]:
			load_of[i] = mass[i]
			var h := lump_to[i]
			holder[i] = h
			if h >= 0:
				disp[i] = disp[h]
	return failed
