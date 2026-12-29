class_name Fracture
extends RefCounted
## Local fine fracture: when a long piece of concrete, stone, brick or timber fails, only the part that gave breaks up
## and the rest stays whole. A column crushed near its foot leaves its lower stump standing on the floor and its upper
## length dropping on top, with the concrete between them crumbled to small chunks, crumbs and grit and the bars that ran
## through it bowed out in a cage. A timber post snaps into two long lengths with splintered ends and a spray of slivers.
## A brick pier gives along a band of courses. A slab punched through by a charge keeps everything round the hole, and
## its bars hang across the hole.
##
## This file only plans the break (which part goes, what stays) and builds the meshes for the broken ends and the bars;
## Fragments spawns the bodies (stubs, small chunks, crumbs) and the effects throw the grit.
##
## A plan, in the piece's own frame (centre at the origin, square to its box):
##   axis   the axis it broke across (its longest)
##   zone   AABB of the part that breaks up
##   stubs  [AABB] the parts that stay whole (two for a bar broken in its middle, one at an end, up to four round a hole
##          in a plate)
##   plate  true for a slab or wall broken in a patch rather than right across
##   ends   [[stub index, outward normal, face AABB]] the broken faces of the stubs, each where it meets the zone

## The families that break locally (steel bends and glass shatters as before).
const FAMILIES := ["concrete", "stone", "brick", "wood"]
## A piece shorter than this (m, its longest side) breaks up whole, as before: it is already about the size of what a
## local break would leave.
const MIN_LONG := {"concrete": 1.2, "stone": 1.2, "brick": 1.5, "wood": 1.0}
## How long the broken part is (m), from shortest to longest, before damage widens it.
const ZONE := {"concrete": Vector2(0.32, 0.55), "stone": Vector2(0.3, 0.5), "brick": Vector2(0.25, 0.44), "wood": Vector2(0.2, 0.36)}
## A part that would stay shorter than this (m) breaks up with the zone instead.
const MIN_STUB := 0.22
## A plate (both long sides at least this, m) breaks in a patch, not right across.
const PLATE := 1.3
## The most local breaks in one physics step; past this a piece breaks up whole (a hundred charges at once still cost
## no more than they did).
const PER_STEP := 10
## The concrete cover over the bars (m): how far in from the faces they run.
const COVER := 0.05
const BAR_R := 0.011              # a bar's radius (about a 22 mm bar)
const BAR_SIDES := 6


## Whether piece `size` of family `fam` should break locally at all.
static func suits(size: Vector3, fam: String) -> bool:
	if not fam in FAMILIES:
		return false
	var longest := maxf(size.x, maxf(size.y, size.z))
	return longest >= float(MIN_LONG[fam])


## The plan for breaking a piece of `size` (rest centre `pos`, for laying brick breaks on the courses) of family `fam`,
## where it gave (`gave`: an offset from its centre in its own frame, or null), `damage` 0 to 1 (a worn piece breaks over
## a longer length), `vertical` whether its long side stands upright as built. Returns {} if it should break up whole.
static func plan(size: Vector3, pos: Vector3, fam: String, gave: Variant, damage: float, rng: RandomNumberGenerator) -> Dictionary:
	if not suits(size, fam):
		return {}
	var order := [0, 1, 2]
	order.sort_custom(func(p, q): return size[p] > size[q])
	var a: int = order[0]
	var b: int = order[1]
	var L := size[a]
	var range_v: Vector2 = ZONE[fam]
	var zl := rng.randf_range(range_v.x, range_v.y) * (1.0 + 0.6 * clampf(damage, 0.0, 1.0))
	zl = minf(zl, L * 0.6)
	var plate := size[b] >= PLATE
	var lo := -size * 0.5
	var hi := size * 0.5
	var z_lo := lo
	var z_hi := hi
	# Along the long side: centred where it gave, else near an end for an upright piece (a column crushes at its foot
	# or its head, where the load comes in), else anywhere along its middle.
	var c := 0.0
	if gave is Vector3:
		c = (gave as Vector3)[a]
	elif a == 1:
		c = (1.0 if rng.randf() < 0.5 else -1.0) * (L * 0.5 - zl * 0.5 - rng.randf_range(0.0, 0.3))
	else:
		c = rng.randf_range(-0.3, 0.3) * L
	c = clampf(c, lo[a] + zl * 0.5, hi[a] - zl * 0.5)
	z_lo[a] = c - zl * 0.5
	z_hi[a] = c + zl * 0.5
	if plate:
		var zb := minf(zl * rng.randf_range(1.3, 1.9), size[b] * 0.7)
		var cb := (gave as Vector3)[b] if gave is Vector3 else rng.randf_range(-0.25, 0.25) * size[b]
		cb = clampf(cb, lo[b] + zb * 0.5, hi[b] - zb * 0.5)
		z_lo[b] = cb - zb * 0.5
		z_hi[b] = cb + zb * 0.5
	# Brick gives along its joints: the broken band starts and ends on a course line (an upright pier) or on a brick
	# joint (a wall broken across its length), where they fall in the world.
	if fam == "brick":
		for ax in ([a, b] if plate else [a]):
			var unit := Fragments.COURSE if ax == 1 else Fragments.BRICK_L * 0.5
			z_lo[ax] = clampf(snappedf(pos[ax] + z_lo[ax], unit) - pos[ax], lo[ax], hi[ax])
			z_hi[ax] = clampf(snappedf(pos[ax] + z_hi[ax], unit) - pos[ax], lo[ax], hi[ax])
			if z_hi[ax] - z_lo[ax] < unit:
				z_hi[ax] = minf(z_lo[ax] + unit * 2.0, hi[ax])
	# What would be left too short to stand as a part of its own goes with the zone.
	for ax in ([a, b] if plate else [a]):
		if z_lo[ax] - lo[ax] < MIN_STUB:
			z_lo[ax] = lo[ax]
		if hi[ax] - z_hi[ax] < MIN_STUB:
			z_hi[ax] = hi[ax]
	var zone := AABB(z_lo, z_hi - z_lo)
	var stubs: Array = []
	# Across the long side: the parts before and after the zone, full width.
	if z_lo[a] > lo[a]:
		var e := hi
		e[a] = z_lo[a]
		stubs.append(AABB(lo, e - lo))
	if z_hi[a] < hi[a]:
		var s := lo
		s[a] = z_hi[a]
		stubs.append(AABB(s, hi - s))
	# Round a hole in a plate: the strips beside it, within the zone's length.
	if plate:
		if z_lo[b] > lo[b]:
			var s := lo
			s[a] = z_lo[a]
			var e := hi
			e[a] = z_hi[a]
			e[b] = z_lo[b]
			stubs.append(AABB(s, e - s))
		if z_hi[b] < hi[b]:
			var s := lo
			s[a] = z_lo[a]
			s[b] = z_hi[b]
			var e := hi
			e[a] = z_hi[a]
			stubs.append(AABB(s, e - s))
	if stubs.is_empty():
		return {}
	# The broken faces: where each stub meets the zone.
	var ends: Array = []
	for n in stubs.size():
		var st: AABB = stubs[n]
		for ax in 3:
			for side in [-1, 1]:
				var face_at: float = st.end[ax] if side > 0 else st.position[ax]
				var zone_at: float = zone.position[ax] if side > 0 else zone.end[ax]
				if absf(face_at - zone_at) > 0.001:
					continue
				# The part of that face the zone covers.
				var f_lo := st.position.max(zone.position)
				var f_hi := st.end.min(zone.end)
				f_lo[ax] = face_at
				f_hi[ax] = face_at
				var ok := true
				for o in 3:
					if o != ax and f_hi[o] - f_lo[o] < 0.02:
						ok = false
				if not ok:
					continue
				var nrm := Vector3.ZERO
				nrm[ax] = side
				ends.append([n, nrm, AABB(f_lo, f_hi - f_lo)])
	return {"axis": a, "across": b, "zone": zone, "stubs": stubs, "plate": plate, "ends": ends}


## The rough broken end of a stub, as a mesh in the piece's own frame: the face (`face`, flat across `nrm`) raised into
## a jagged lump standing out into the zone, up to `depth` (m), with low walls down to the face round its edge so it
## closes on the stub. Concrete and stone get sharp facets with a few big lumps (aggregate and spalls); brick, whole
## bricks standing proud in steps of a course; wood, a ragged face with long splinters of the grain torn out of it.
## Vertex alpha is how cracked the shader draws it (1 minus damage).
static func end_mesh(st: SurfaceTool, fam: String, nrm: Vector3, face: AABB, depth: float, rng: RandomNumberGenerator) -> void:
	var ax := 0
	for k in 3:
		if absf(nrm[k]) > 0.5:
			ax = k
	var u_ax := (ax + 1) % 3
	var v_ax := (ax + 2) % 3
	var u := Vector3.ZERO
	u[u_ax] = 1.0
	var v := Vector3.ZERO
	v[v_ax] = 1.0
	var o := face.position
	var su := face.size[u_ax]
	var sv := face.size[v_ax]
	if fam == "brick":
		_brick_end(st, nrm, o, u, v, su, sv, rng)
		return
	# A grid of heights over the face, lowest round its edge so the lump meets the stub's sides.
	var nu := clampi(int(su / 0.07) + 2, 4, 11)
	var nv := clampi(int(sv / 0.07) + 2, 4, 11)
	var h := PackedFloat32Array()
	h.resize(nu * nv)
	var lumps: Array = []
	for k in rng.randi_range(2, 4):
		lumps.append([rng.randf(), rng.randf(), rng.randf_range(0.15, 0.4), rng.randf_range(0.4, 1.0)])
	for j in nv:
		for i in nu:
			var fu := i / float(nu - 1)
			var fv := j / float(nv - 1)
			var edge := minf(minf(fu, 1.0 - fu), minf(fv, 1.0 - fv))
			var hh := rng.randf_range(0.0, 0.35)
			for l in lumps:
				var d := Vector2(fu - l[0], fv - l[1]).length()
				hh += maxf(0.0, 1.0 - d / l[2]) * l[3]
			if fam == "wood":
				hh = rng.randf_range(0.0, 0.25)
			h[j * nu + i] = clampf(hh, 0.0, 1.0) * depth * smoothstep(0.0, 0.18, edge)
	var col := Color(1, 1, 1, 0.35)
	var pts := PackedVector3Array()
	pts.resize(nu * nv)
	for j in nv:
		for i in nu:
			pts[j * nu + i] = o + u * su * i / float(nu - 1) + v * sv * j / float(nv - 1) + nrm * h[j * nu + i]
	for j in nv - 1:
		for i in nu - 1:
			var p00 := pts[j * nu + i]
			var p10 := pts[j * nu + i + 1]
			var p01 := pts[(j + 1) * nu + i]
			var p11 := pts[(j + 1) * nu + i + 1]
			_tri(st, p00, p10, p11, nrm, col)
			_tri(st, p00, p11, p01, nrm, col)
	if fam == "wood":
		_splinters(st, nrm, o, u, v, su, sv, depth, rng)


static func _brick_end(st: SurfaceTool, nrm: Vector3, o: Vector3, u: Vector3, v: Vector3, su: float, sv: float, rng: RandomNumberGenerator) -> void:
	# Whole bricks left standing proud of the break, in steps: along a wall's length a brick (0.25 m) at a time, up a pier
	# a course at a time. The face itself is drawn flat under them.
	var col := Color(1, 1, 1, 0.6)
	var p00 := o
	var p10 := o + u * su
	var p01 := o + v * sv
	var p11 := o + u * su + v * sv
	_tri(st, p00, p10, p11, nrm, col)
	_tri(st, p00, p11, p01, nrm, col)
	var up := absf(nrm.y) > 0.5
	var step := Fragments.COURSE if up else Fragments.BRICK_L * 0.5
	var bl := Fragments.BRICK_L
	var bd := Fragments.BRICK_D
	# Bricks in a row along u, one brick deep along v.
	var rows := maxi(1, int(sv / bd))
	for r in rows:
		var x := -rng.randf() * bl
		while x < su:
			var x0 := maxf(x, 0.0)
			var x1 := minf(x + bl - 0.01, su)
			if x1 - x0 > 0.05 and rng.randf() < 0.55:
				var hgt := step * rng.randi_range(1, 2)
				var lo := o + u * x0 + v * (r * bd + 0.005)
				_block(st, lo, u * (x1 - x0), v * minf(bd - 0.01, sv - r * bd - 0.005), nrm * hgt, col)
			x += bl


## Long thin splinters torn out of a timber end: sharp slivers standing out of the face along the grain, leaning a
## little, some as long as the break.
static func _splinters(st: SurfaceTool, nrm: Vector3, o: Vector3, u: Vector3, v: Vector3, su: float, sv: float, depth: float, rng: RandomNumberGenerator) -> void:
	var col := Color(1, 1, 1, 0.55)
	var n := clampi(int(su * sv * 260.0), 10, 34)
	for k in n:
		var base := o + u * rng.randf_range(0.04, 0.96) * su + v * rng.randf_range(0.04, 0.96) * sv
		var w := rng.randf_range(0.008, 0.03)
		var len := rng.randf_range(0.03, 1.0) * depth * 3.2
		if rng.randf() < 0.2:
			len *= 1.8
		var lean := (u * rng.randf_range(-0.25, 0.25) + v * rng.randf_range(-0.25, 0.25))
		var tip := base + (nrm + lean).normalized() * len
		# A flat-ish sliver: wider across one way than the other, tapering to its tip.
		var a1 := u * w
		var a2 := v * w * rng.randf_range(0.3, 0.7)
		var b0 := base + a1
		var b1 := base + a2
		var b2 := base - a1
		var b3 := base - a2
		var t2 := tip + (a1 + a2) * 0.15
		_tri(st, b0, b1, t2, nrm, col)
		_tri(st, b1, b2, t2, nrm, col)
		_tri(st, b2, b3, t2, nrm, col)
		_tri(st, b3, b0, t2, nrm, col)


## A box from corner `lo` along edges a, b, c.
static func _block(st: SurfaceTool, lo: Vector3, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var p := [lo, lo + a, lo + a + b, lo + b, lo + c, lo + a + c, lo + a + b + c, lo + b + c]
	var mid := lo + (a + b + c) * 0.5
	for f in [[0, 1, 2, 3], [4, 7, 6, 5], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]]:
		var out: Vector3 = (p[f[0]] + p[f[2]]) * 0.5 - mid
		_tri(st, p[f[0]], p[f[1]], p[f[2]], out, col)
		_tri(st, p[f[0]], p[f[2]], p[f[3]], out, col)


## One triangle, turned to face `out` (any direction when out is zero: the winding given), flat shaded.
static func _tri(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, out: Vector3, col: Color) -> void:
	var n := (p1 - p0).cross(p2 - p0)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	# Godot draws clockwise faces as the front, so the cross product points away from the viewer.
	if out != Vector3.ZERO and n.dot(out) > 0.0:
		var t := p1
		p1 = p2
		p2 = t
		n = -n
	for p in [p0, p1, p2]:
		st.set_color(col)
		st.set_normal(-n)
		st.add_vertex(p)


## The reinforcing bars across a broken zone of concrete, in the piece's frame: the bars that ran along its long side
## through the zone, each running on a little into the stubs either side, bowed out where the concrete crushed off them
## (a column: outwards from its middle, the cage that crushed concrete leaves) or bent the way the blow pushed (`push`, in
## the piece's frame; zero for a crush), with one or two of the ties round them still on, one sprung open. In a plate
## the bars of its mesh run both ways across the hole, sagging (`down`, the piece's frame's way down) or blown out.
static func cage_mesh(plan_d: Dictionary, size: Vector3, push: Vector3, down: Vector3, rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var zone: AABB = plan_d.zone
	var a: int = plan_d.axis
	var b: int = plan_d.across
	var c: int = 3 - a - b
	var ua := Vector3.ZERO
	ua[a] = 1.0
	var embed := 0.12
	var a0 := maxf(zone.position[a] - embed, -size[a] * 0.5)
	var a1 := minf(zone.end[a] + embed, size[a] * 0.5)
	var crush := push.length() < 0.5
	var pdir := push.normalized() if not crush else Vector3.ZERO
	var zl := zone.size[a]
	if plan_d.plate:
		# A mesh of bars at mid thickness, every 0.2 m both ways, across the hole.
		for dir_ax in [a, b]:
			var other: int = b if dir_ax == a else a
			var span0 := maxf(zone.position[dir_ax] - embed, -size[dir_ax] * 0.5)
			var span1 := minf(zone.end[dir_ax] + embed, size[dir_ax] * 0.5)
			var x := ceilf((zone.position[other] + 0.06) / 0.2) * 0.2
			while x < zone.end[other] - 0.06:
				var pts: Array = []
				var sag := rng.randf_range(0.05, 0.22) * (zone.size[dir_ax] / 0.8)
				var off := Vector3.ZERO
				off[other] = x
				off[c] = rng.randf_range(-0.25, 0.25) * size[c]
				var bend := down * sag if crush else pdir * sag * 1.6
				if rng.randf() < 0.18:
					x += 0.2
					continue   # one snapped off and gone
				for k in 7:
					var t := k / 6.0
					var p := off
					p[dir_ax] = lerpf(span0, span1, t)
					var inside := clampf(minf(p[dir_ax] - zone.position[dir_ax], zone.end[dir_ax] - p[dir_ax]) / 0.15, 0.0, 1.0)
					p += bend * sin(t * PI) * inside
					p += Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.012 * inside
					pts.append(p)
				_bar(st, pts)
				x += 0.2
		return st.commit()
	# A bar member: bars in each corner, and halfway along each side when the section is big enough.
	var hb := size[b] * 0.5 - COVER
	var hc := size[c] * 0.5 - COVER
	var spots: Array = []
	for sb in [-1.0, 1.0]:
		for sc in [-1.0, 1.0]:
			spots.append(Vector2(sb * hb, sc * hc))
	if size[b] > 0.45:
		spots.append(Vector2(0, hc))
		spots.append(Vector2(0, -hc))
	if size[c] > 0.45:
		spots.append(Vector2(hb, 0))
		spots.append(Vector2(-hb, 0))
	var bows: Array = []
	for s in spots:
		var sp: Vector2 = s
		var out := Vector3.ZERO
		out[b] = sp.x
		out[c] = sp.y
		var outward := out.normalized()
		var amount := rng.randf_range(0.04, 0.16) * clampf(zl / 0.45, 0.6, 1.8)
		var bend := outward * amount if crush else (pdir * 0.8 + outward * 0.35).normalized() * amount * 1.4
		bows.append(bend)
		var pts: Array = []
		var lean := rng.randf_range(0.35, 0.65)    # where along the zone it bowed most
		for k in 9:
			var t := k / 8.0
			var p := out + ua * lerpf(a0, a1, t)
			var z := clampf((p[a] - zone.position[a]) / zl, 0.0, 1.0)
			var shape := sin(pow(z, log(0.5) / log(lean)) * PI)
			p += bend * shape
			pts.append(p)
		_bar(st, pts)
	# The ties: hoops round the bars across the zone, one still round them, one sprung open on one side.
	var ties := 1 if zl < 0.4 else 2
	for n in ties:
		var z := rng.randf_range(0.3, 0.7) if ties == 1 else (0.3 if n == 0 else 0.72)
		var at := lerpf(zone.position[a], zone.end[a], z)
		var corners: Array = []
		for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var p := ua * at
			p[b] = s.x * hb
			p[c] = s.y * hc
			var outward := Vector3.ZERO
			outward[b] = s.x
			outward[c] = s.y
			var amount := rng.randf_range(0.02, 0.1) * clampf(zl / 0.45, 0.6, 1.8)
			p += (outward.normalized() * amount) if crush else pdir * amount * 1.2
			corners.append(p)
		var open := rng.randi_range(0, 3) if n == ties - 1 else -1
		for k in 4:
			if k == open:
				# Sprung open: the hook end sticking out instead of closing the hoop.
				var p0: Vector3 = corners[k]
				var p1: Vector3 = corners[(k + 1) % 4]
				_bar(st, [p0, p0 + (p1 - p0) * 0.3 + (p0 - ua * at).normalized() * 0.08], 0.006)
				continue
			_bar(st, [corners[k], corners[(k + 1) % 4]], 0.006)
	return st.commit()


## A round bar along the polyline `pts`.
static func _bar(st: SurfaceTool, pts: Array, r := BAR_R) -> void:
	for k in pts.size() - 1:
		var p0: Vector3 = pts[k]
		var p1: Vector3 = pts[k + 1]
		var d := (p1 - p0).normalized()
		if d.length_squared() < 0.5:
			continue
		var e1 := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
		var e2 := d.cross(e1).normalized()
		for s in BAR_SIDES:
			var t0 := TAU * s / BAR_SIDES
			var t1 := TAU * (s + 1) / BAR_SIDES
			var n0 := e1 * cos(t0) + e2 * sin(t0)
			var n1 := e1 * cos(t1) + e2 * sin(t1)
			# Two triangles per side, clockwise seen from outside.
			for q in [[p0, n0], [p1, n0], [p1, n1], [p0, n0], [p1, n1], [p0, n1]]:
				st.set_normal(q[1])
				st.add_vertex(q[0] + q[1] * r)
