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
## (The figures for every material are in MaterialLib.LIB, scripts/materials.gd: E, G, tension, ductile, cracks.)
const STIFF := MaterialLib.LIB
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
		# The braces are in the model as one truss link each (below), not as their stair of boxes.
		modelled[i] = 1 if holds[i] and not inner[i] and not hangs[i] and not truss[i] else 0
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
	_make_links(p)
	# Damage goes in as the strength StructureSolver gives it (_strength: reinforced concrete holds until its bars
	# yield, plain concrete and masonry lose theirs faster), so both checks weaken a damaged piece alike.
	native.set_param("damage_weakens", 1.0)


## The braces as truss links (one per brace member): the pieces of each, and for the overlays the last force in each
## over what it holds (signed: > 0 pulled) and its state (0 whole, 1 buckled, 2 torn).
var link_pieces: Array = []
var link_util := PackedFloat32Array()
var link_state := PackedByteArray()
## A solid box of the game's steel stands for a real member about this much stiffer along its axis (a 0.3 m box of
## E 1e7 t/m2 against a real HE 300 B column of E 210 GPa); a brace's real EA is scaled by the same, so it takes its
## proper share of the load beside the game's columns and beams.
const LINK_STIFF_K := 2.8


## One truss link per brace: an axial spring from the gusset point at its foot, on the piece its lowest step stands
## on, to the one at its head, on the piece its highest step meets, with the brace's real axial stiffness and what it
## holds pushed (buckling) and pulled (yield or tearing), from Members.brace_capacity.
func _make_links(p: Array[Structure.Piece]) -> void:
	if not native.has_method("set_links"):
		return
	var groups := {}
	for r in ranges.size():
		var f0: int = ranges[r][0]
		for i in range(f0, f0 + int(ranges[r][1])):
			if truss[i]:
				var key := Vector2i(r, memb[i])
				if not groups.has(key):
					groups[key] = PackedInt32Array()
				groups[key].append(i)
	var la := PackedInt32Array()
	var lb := PackedInt32Array()
	var pa := PackedVector3Array()
	var pb := PackedVector3Array()
	var ea := PackedFloat64Array()
	var ct := PackedFloat64Array()
	var cc := PackedFloat64Array()
	for key in groups:
		var list: PackedInt32Array = groups[key]
		var lo := list[0]
		var hi := list[0]
		for i in list:
			if pos[i].y < pos[lo].y:
				lo = i
			if pos[i].y > pos[hi].y:
				hi = i
		var q: Structure.Piece = p[lo]
		var tip_a := pos[lo] - q.axis * q.bar.x * 0.5
		var tip_b := pos[hi] + p[hi].axis * p[hi].bar.x * 0.5
		var ga := _gusset(lo, tip_a)
		var gb := _gusset(hi, tip_b)
		# -1: nothing to bolt to (the brace hangs loose at that end and carries nothing); GROUND: its base plate on the
		# foundation.
		if ga == -1 or gb == -1 or ga == gb:
			continue
		var length := q.bar.x * list.size()
		var props := Members.section_props(q.section)
		var e := float(MaterialLib.LIB[q.mat].real.E) * Members.T_PER_GPA * LINK_STIFF_K
		la.append(ga if ga >= 0 else -1)
		lb.append(gb if gb >= 0 else -1)
		pa.append(tip_a)
		pb.append(tip_b)
		ea.append(e * props.x / maxf(length, 0.1))
		ct.append(q.ax_tens * RESERVE)
		cc.append(q.ax_comp * RESERVE)
		link_pieces.append(list)
	native.set_links(la, lb, pa, pb, ea, ct, cc)
	link_util.resize(link_pieces.size())
	link_state.resize(link_pieces.size())


## A brace end bolted to its base plate on the foundation (no piece: the ground itself).
const GROUND := -2
## How far from a brace's end its gusset plate may reach to the column, beam or slab it is bolted to: the plate
## bridges the clear gap a brace is built with (about 4 cm) and the thickness of the plate itself.
const GUSSET_REACH := 0.2


## What a brace's end step (i) is bolted to: the modelled piece (not another brace) it shares the largest face with;
## failing that the nearest modelled piece within GUSSET_REACH of its end point (tip), the gusset plate bridging the
## gap; failing that, for an end at the foot of the building, the foundation (GROUND). -1 when there is nothing.
func _gusset(i: int, tip: Vector3) -> int:
	var best := -1
	var best_a := 0.0
	for e in range(nb_start[i], nb_start[i + 1]):
		var j := nb[e]
		if not modelled[j] or truss[j]:
			continue
		var a := _face_area(i, j)
		if a > best_a:
			best_a = a
			best = j
	if best >= 0:
		return best
	var best_d := GUSSET_REACH
	for r in ranges.size():
		var f0: int = ranges[r][0]
		if i < f0 or i >= f0 + int(ranges[r][1]):
			continue
		for j in range(f0, f0 + int(ranges[r][1])):
			if not modelled[j] or truss[j]:
				continue
			var d := ((tip - pos[j]).abs() - size[j] / 2).max(Vector3.ZERO).length()
			if d < best_d:
				best_d = d
				best = j
	if best >= 0:
		return best
	if grounded[i] and tip.y < GUSSET_REACH:
		return GROUND
	return -1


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
	# A brace carries load only while every piece of it still stands where it was built and none of its joints is torn.
	var on := PackedByteArray()
	if not link_pieces.is_empty():
		on.resize(link_pieces.size())
		for k in link_pieces.size():
			var whole := true
			var list: PackedInt32Array = link_pieces[k]
			for i in list:
				if not mask[i] or not done[i]:
					whole = false
					break
			on[k] = 1 if whole else 0
		native.set_link_active(on)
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
	# The braces: how hard each was pushed or pulled; a buckled or torn one gives (its pieces come down), as a bent or
	# snapped brace would no longer hold the bay.
	if not link_pieces.is_empty():
		link_util = native.get_link_util()
		link_state = native.get_link_state()
		for k in link_pieces.size():
			if not on[k]:
				continue
			var u_k := absf(link_util[k])
			var list: PackedInt32Array = link_pieces[k]
			for i in list:
				if i < first or i >= last:
					break
				axial_r[i] = maxf(axial_r[i], u_k)
				if link_util[k] > 0.0:
					if u_k > 1.0:
						tension_r[i] = maxf(tension_r.get(i, 0.0), u_k)
				else:
					crush_r[i] = maxf(crush_r[i], u_k)
				if link_state[k] != 0:
					_strain(i, maxf(u_k, 1.01), failed)
				else:
					util[i] = maxf(util[i], u_k)
	var br: PackedInt32Array = native.get_broken()
	var loose := PackedInt32Array()
	var strained := PackedInt32Array()
	var ratios := PackedFloat32Array()
	for i in range(first, last):
		if not active[i]:
			continue
		crush_r[i] = cr[i]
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
			loose.append(i)
			continue
		strained.append(i)
		ratios.append(r)
	var whole := false
	var nopath := failed.size()
	if not loose.is_empty():
		whole = _loose_parts(first, last, loose, dp, active, failed)
	if debug_frame and (nopath > 20 or loose.size() > 20):
		print("frame pass [%d]: active %d, no way down %d, loose %d (moves as a whole: %s), failed now %d, strained %d" % [first, active.count(1), nopath, loose.size(), whole, failed.size(), strained.size()])
	# A live building free to move as a whole: the analysis of a structure that isn't held says nothing true of the
	# stresses in it (a part that turns freely is not strained by turning), so none of them fails it. The physics moves
	# it, and the check looks again once it has come to rest.
	if not whole:
		for k in strained.size():
			_strain(strained[k], ratios[k], failed)
		# Connections the analysis tore. (Not from a structure free to move: a mechanism's joints pull apart by
		# metres in the analysis, and tearing them all would leave a live tower with no way down at all.)
		for k in range(0, br.size(), 3):
			_break(br[k], br[k + 1], br[k + 2])
	# What the frame doesn't model keeps the load figure of what it hangs on, for the overlays.
	for i in range(first, last):
		if mask[i] and done[i] and not active[i]:
			load_of[i] = mass[i]
			var h := lump_to[i]
			holder[i] = h
			if h >= 0:
				disp[i] = disp[h]
	return failed


## What a mechanism looks like in the frame: a part of the building that is free to move as a whole (a storey cut on one
## side leaves the rest rocking on its remaining columns' edges) comes out of the analysis moving metres, or thousands
## of metres, as one body: the analysis is linear, and nothing holds it. Every piece of it reads as loose. Failing them
## one by one dropped the whole hotel as a heap of storey sections in the second after its half front cut, with nothing
## left to turn it over: it never toppled. A part that moves together is one mass: when it is big and tall enough and
## its movement is a turn about a line (a rigid turn fits it), it goes over as one mass about that line, exactly as
## StructureSolver's toppling does (topples). A part that drops straight, or a few loose pieces, still fail one by one.
const MECH_TURN := 0.8       ## a part counts as turning when its turn times its height is at least this much of its slide
const MECH_FIT := 0.35       ## and a rigid turn explains its movement to within this much (root mean square, scaled)

func _loose_parts(first: int, last: int, loose: PackedInt32Array, dp: PackedVector3Array, active: PackedByteArray,
		failed: PackedInt32Array) -> bool:
	var whole := false
	var is_loose := {}
	for i in loose:
		is_loose[i] = true
	# A live building (LiveFrame) moves by the physics: what the analysis finds free to move, it leaves to the physics,
	# all of it (the pieces round the foot of a part that turns barely move, and failed one by one they would cut the
	# part off from the ground: the whole tower would drop).
	if live_first.has(first):
		if debug_tip: print("frame: live building moves (%d pieces free to), left to the physics" % loose.size())
		return loose.size() >= TOPPLE_MIN_PIECES
	var seen := {}
	for s0 in loose:
		if seen.has(s0):
			continue
		var part := PackedInt32Array([s0])
		seen[s0] = true
		var k := 0
		while k < part.size():
			var i := part[k]
			k += 1
			for e in range(nb_start[i], nb_start[i + 1]):
				var j := nb[e]
				if seen.has(j) or not is_loose.has(j):
					continue
				if not torn.is_empty() and torn.has(mini(i, j) * 1000003 + maxi(i, j)):
					continue
				seen[j] = true
				part.append(j)
		var t := {}
		if part.size() >= TOPPLE_MIN_PIECES:
			# In a live building a part free to move as a whole is the physics' to move (LiveFrame): not a failure.
			if live_first.has(first):
				if debug_tip: print("frame: live building moves as a whole (%d pieces), left to the physics" % part.size())
				whole = true
				continue
			t = _mechanism_topple(part, dp, active, first, last)
		if t.is_empty():
			for i in part:
				if not failed.has(i):
					failed.append(i)
			continue
		topples.append(t)
		for i in t.members:
			if not failed.has(i):
				failed.append(i)
	return whole


## Fits one rigid movement (a slide t at the part's centre of mass and a turn w) to the movement the analysis found for
## every piece of a loose part, and when the part turns, returns it as a topple ({members, pivot, dir}); else {}.
func _mechanism_topple(part: PackedInt32Array, dp: PackedVector3Array, active: PackedByteArray, first: int,
		last: int) -> Dictionary:
	var scale := 0.0
	var m := 0.0
	var c := Vector3.ZERO
	var y0 := INF
	var y1 := -INF
	var structural := 0
	for i in part:
		scale = maxf(scale, dp[i].length())
		m += mass[i]
		c += pos[i] * mass[i]
		y0 = minf(y0, pos[i].y - size[i].y / 2)
		y1 = maxf(y1, pos[i].y + size[i].y / 2)
		if not inner[i]:
			structural += 1
	if debug_frame or debug_tip:
		print("loose part: %d pieces (%d structural), %.1f m tall, moves up to %.3f m" % [part.size(), structural, y1 - y0, scale])
	if m <= 0.0 or scale <= 0.0 or structural < TOPPLE_MIN_PIECES or y1 - y0 < TOPPLE_HEIGHT * 0.5:
		return {}
	c /= m
	var tr := Vector3.ZERO
	for i in part:
		tr += dp[i] / scale * mass[i]
	tr /= m
	# The turn: the part's inertia (about its centre) against the moment of its pieces' movement about it.
	var a := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	var b := Vector3.ZERO
	for i in part:
		var d := pos[i] - c
		var w := mass[i]
		var dd := d.dot(d)
		a.x += Vector3(dd - d.x * d.x, -d.x * d.y, -d.x * d.z) * w
		a.y += Vector3(-d.y * d.x, dd - d.y * d.y, -d.y * d.z) * w
		a.z += Vector3(-d.z * d.x, -d.z * d.y, dd - d.z * d.z) * w
		b += d.cross(dp[i] / scale - tr) * w
	if absf(a.determinant()) < 1e-9:
		return {}
	var wv: Vector3 = a.inverse() * b
	var err := 0.0
	var norm := 0.0
	for i in part:
		var u := dp[i] / scale
		err += (u - tr - wv.cross(pos[i] - c)).length_squared() * mass[i]
		norm += u.length_squared() * mass[i]
	var fit := sqrt(err / maxf(norm, 1e-12))
	var h := y1 - y0
	if debug_frame or debug_tip:
		print("mechanism: %d pieces, %.1f m tall, slide %s turn %s (turn x height %.2f), fit %.2f" % [part.size(), h, tr, wv, wv.length() * h, fit])
	if wv.length() * h < MECH_TURN * tr.length() or fit > MECH_FIT or absf(wv.y) > 0.6 * wv.length():
		return {}
	# The line it turns about, the point of it nearest the centre of mass; the pivot is where that line passes under the
	# part, at the foot of the part, toward the way it goes.
	var q := c + wv.cross(tr) / wv.length_squared()
	var dir := Vector2(tr.x, tr.z)
	if dir.length() < 1e-6:
		return {}
	dir = dir.normalized()
	var pivot := Vector3(q.x, clampf(q.y, y0 - 0.5, y0 + 1.0), q.z)
	# Nothing it holds that the frame leaves out stays behind: the rooms' insides, the glass and what hangs on it go too.
	var in_part := {}
	for i in part:
		in_part[i] = true
	var members := PackedInt32Array()
	for i in range(first, last):
		if in_part.has(i):
			if not grounded[i]:
				members.append(i)
		elif not active[i] and lump_to[i] >= 0 and in_part.has(lump_to[i]):
			members.append(i)
	if debug_frame or debug_tip:
		print("  goes over as one mass: %d pieces, pivot %s, toward %s" % [members.size(), pivot, dir])
	return {"members": members, "pivot": pivot, "dir": dir}
