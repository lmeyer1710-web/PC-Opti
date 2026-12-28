class_name Fragments
extends Node3D
## Jagged broken chunks. When a charge or a hard landing smashes a piece of concrete, brick or stone, it breaks into a
## few rough, sharp-edged lumps instead of vanishing into dust: each one a real Jolt body that tumbles, piles up and
## then hardens into still rubble like everything else.
##
## The shapes are made once when the game starts (pre-fractured, so breaking costs nothing at the time): a box with
## a handful of random flat cuts taken off it, the way concrete spalls. Each shape is drawn with one multimesh per
## material and uses the same painted textures as the pieces.
##
## Brick is different: it comes apart along its mortar. Its chunks are whole bricks, short runs of bricks in one course
## and small stepped clusters, cut where the joints of the wall's own painted bond are and placed where those bricks
## stood, so the texture's mortar lines fall on the chunks' edges and a broken wall reads as bricks coming apart.

const SHAPES := 12
const MAX_ALIVE := 900            # fragments kept at once; the oldest shrink away past this
const SETTLE_SPEED := 0.22
const SETTLE_TIME := 0.7
const MAX_AGE := 10.0             # a chunk still rocking after this long is made still where it is
## The most chunks made in one physics step. A hundred charges at once smash a thousand pieces; past this the rest
## turn to dust and chips only, which costs nothing on the processor.
const SPAWN_PER_STEP := 90
const MATS := ["concrete", "brick", "stone", "wood", "brick_buff", "brick_dark", "sandstone", "granite", "precast", "plaster"]
## Wood breaks across the grain into long splinters: the same chunk shapes stretched along one axis.
const SPLINTER := Vector3(0.38, 0.38, 2.4)
## Plaster board snaps into flat slabs: the same shapes flattened and spread.
const SLABBY := Vector3(1.3, 0.3, 1.1)

var world: World
var space: RID
var hulls: Array = []             # [points (PackedVector3Array), mesh]
var shape_cache := {}             # "shape:scale" -> RID
var mms := {}                     # "mat:shape" -> MultiMesh
var rebar_mms := {}               # "concrete:shape" -> MultiMesh of the bars sticking out of that shape
const REBAR_SHAPES := 5
var free_slots := {}              # "mat:shape" -> PackedInt32Array of unused instances
var live: Array = []              # {body, key, slot, scale, calm, still, age}
var awake_list: Array = []        # the entries of live still moving (checked on alternate steps, half at a time)
var spawned_step := 0
var spawned_this_step := 0
var rng := RandomNumberGenerator.new()
var stats := {"spawned": 0, "awake": 0, "hits": 0}
## The block's pieces, for chunks flying into them (set by main.gd whenever the block is built).
var pw: PieceWorld
## A chunk faster than this (m/s) reports what it hits: flying debris cracks and knocks loose what it strikes and
## breaks windows across the street. Slower than HIT_STOP it stops reporting (it can't hurt anything any more).
const HIT_SPEED := 5.0
const HIT_STOP := 3.0


## The brick bond as painted (tools/paint_textures.ts): a course every 0.0625 m, bricks 0.25 m long, every other
## course shifted by half a brick. The joints sit on a grid fixed in the world (pieces are textured from where they
## stood), so a chunk cut on that grid shows whole bricks edged with mortar. BRICK_D is one brick deep, about a real
## brick's width.
const BRICK_L := 0.25
const COURSE := 0.0625
const BRICK_D := 0.11
## The brick chunks, one per shape slot (SHAPES of them): rows of [course above the lowest, start in half bricks,
## bricks long]. In a running bond each course starts half a brick along from the one below, so a cluster of two or
## three courses steps in at its ends the way a wall breaks along its joints. The single bricks and pairs come twice,
## chipped differently, as they are the commonest.
const BRICK_SHAPES := [
	[[0, 0, 1]], [[0, 0, 2]], [[0, 0, 3]], [[0, 0, 4]], [[0, 0, 1]], [[0, 0, 2]],
	[[0, 0, 2], [1, 1, 1]], [[0, 0, 1], [1, 1, 1]], [[0, 0, 2], [1, 1, 2]], [[0, 0, 3], [1, 1, 2]],
	[[0, 0, 3], [1, 1, 2], [2, 2, 1]], [[0, 0, 2], [1, 1, 2], [2, 2, 1]],
]
## How often each is picked: loose bricks and short runs mostly, stepped clusters now and then.
const BRICK_ODDS := [3.0, 3.0, 2.0, 1.0, 3.0, 3.0, 2.0, 2.0, 1.5, 1.0, 0.7, 0.7]
## Built in setup, one per entry of BRICK_SHAPES: {mesh, shapes: [[box RID, Transform3D]], x0, x1, mid: Vector3,
## volume, rows}. x0 and x1 are where the cluster begins and ends along its courses, measured from the start of its lowest
## course; mid is the middle of its bounds from there, which is where the body and the mesh are centred.
var bricks: Array = []


## The along-the-wall position of the first joint in course c (any joint: they repeat every brick). Courses with even
## numbers are the shifted ones in the painted bond.
static func brick_joint(c: int) -> float:
	return BRICK_L * 0.5 if c % 2 == 0 else 0.0


func setup(w: World) -> void:
	world = w
	space = get_world_3d().space
	rng.seed = 1234
	for k in SHAPES:
		hulls.append(_make_hull())
	for k in BRICK_SHAPES.size():
		bricks.append(_make_bricks(BRICK_SHAPES[k]))
	var per := int(MAX_ALIVE / float(SHAPES)) + 40
	for m in MATS:
		for k in SHAPES:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = bricks[k].mesh if Structure.family(m) == "brick" else hulls[k][1]
			mm.instance_count = per
			var slots := PackedInt32Array()
			for i in per:
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
				slots.append(per - 1 - i)
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = world.mats[m]
			add_child(mi)
			mms["%s:%d" % [m, k]] = mm
			free_slots["%s:%d" % [m, k]] = slots
			# Broken concrete shows its reinforcing bars: some of the chunk shapes have a few bent steel rods
			# sticking out, drawn in their own multimesh that follows the chunks.
			if Structure.family(m) == "concrete" and k < REBAR_SHAPES:
				var rm := MultiMesh.new()
				rm.transform_format = MultiMesh.TRANSFORM_3D
				rm.mesh = _make_rebar()
				rm.instance_count = per
				for i in per:
					rm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
				var ri := MultiMeshInstance3D.new()
				ri.multimesh = rm
				ri.material_override = _rebar_material()
				add_child(ri)
				rebar_mms["%s:%d" % [m, k]] = rm
	_make_panel_pools()


## Two or three thin rods poking out of a chunk at random angles, each with a kink where it bent as the concrete
## broke away from it.
func _make_rebar() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in rng.randi_range(2, 3):
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 0.6), rng.randf_range(-1, 1)).normalized()
		var bend := (dir + Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(-0.8, 0.2), rng.randf_range(-0.8, 0.8))).normalized()
		var a := dir * 0.1
		var b := dir * rng.randf_range(0.5, 0.75)
		var c := b + bend * rng.randf_range(0.2, 0.45)
		_rod(st, a, b, 0.018)
		_rod(st, b, c, 0.018)
	st.generate_normals()
	return st.commit()


func _rod(st: SurfaceTool, a: Vector3, b: Vector3, r: float) -> void:
	var d := (b - a).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized() * r
	var v := d.cross(u).normalized() * r
	var ring := [u, v, -u, -v]
	for k in 4:
		var p0: Vector3 = ring[k]
		var p1: Vector3 = ring[(k + 1) % 4]
		for q in [a + p0, b + p0, b + p1, a + p0, b + p1, a + p1]:
			st.add_vertex(q)


func _rebar_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.22, 0.13, 0.08)   # rusty steel
	m.metallic = 0.6
	m.roughness = 0.65
	return m


## A unit box with 4 to 7 random cuts: the planes of the box plus cutting planes facing out at random, then the corners
## of what is left, and a mesh of its faces.
func _make_hull() -> Array:
	var planes: Array[Plane] = []
	for ax in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		planes.append(Plane(ax, 0.5))
		planes.append(Plane(-ax, 0.5))
	for c in rng.randi_range(4, 7):
		var nrm := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		planes.append(Plane(nrm, rng.randf_range(0.22, 0.42)))
	var pts := Geometry3D.compute_convex_mesh_points(planes)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_faces(st, planes, pts, Vector3.ZERO, 0.002)
	var mesh := st.commit()
	return [pts, mesh]


## The faces of a convex solid given by its planes and corners, moved by `offset`: each face's corners (those within
## `near` of its plane) sorted round its middle and fanned into triangles.
func _add_faces(st: SurfaceTool, planes: Array[Plane], pts: PackedVector3Array, offset: Vector3, near: float) -> void:
	for pl in planes:
		var on: Array = []
		for p in pts:
			if absf(pl.distance_to(p)) < near:
				on.append(p)
		if on.size() < 3:
			continue
		var mid := Vector3.ZERO
		for p in on:
			mid += p
		mid /= on.size()
		var u: Vector3 = (on[0] - mid).normalized()
		var v := pl.normal.cross(u)
		on.sort_custom(func(a, b): return atan2((a - mid).dot(v), (a - mid).dot(u)) < atan2((b - mid).dot(v), (b - mid).dot(u)))
		for t in range(1, on.size() - 1):
			for p in [on[0], on[t + 1], on[t]]:
				st.set_normal(pl.normal)
				st.add_vertex(p + offset)


## One brick chunk, in metres (drawn at scale 1, so the shader's box mapping reads the mesh as it is): a box per
## course, each a whole number of bricks long and one course high, with two or three of its corners chipped off by a
## few millimetres. The bricks run along local x, the courses up local y, and the depth is local z. The body gets one
## box shape per course, exact and cheaper than a hull; the chips are too small to matter to how it rolls.
func _make_bricks(rows: Array) -> Dictionary:
	var x0 := INF
	var x1 := -INF
	var volume := 0.0
	for r in rows:
		x0 = minf(x0, r[1] * BRICK_L * 0.5)
		x1 = maxf(x1, r[1] * BRICK_L * 0.5 + r[2] * BRICK_L)
		volume += r[2] * BRICK_L * COURSE * BRICK_D
	var mid := Vector3((x0 + x1) * 0.5, rows.size() * COURSE * 0.5, 0.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shapes: Array = []
	for r in rows:
		var half := Vector3(r[2] * BRICK_L, COURSE, BRICK_D) * 0.5
		var centre := Vector3(r[1] * BRICK_L * 0.5 + half.x, (r[0] + 0.5) * COURSE, 0.0) - mid
		var planes: Array[Plane] = []
		for ax in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
			planes.append(Plane(ax, half.dot(ax)))
			planes.append(Plane(-ax, half.dot(ax)))
		var corners: Array = []
		for c in rng.randi_range(2, 3):
			var corner := Vector3(1 if rng.randf() < 0.5 else -1, 1 if rng.randf() < 0.5 else -1, 1 if rng.randf() < 0.5 else -1)
			if corner in corners:
				continue
			corners.append(corner)
			var nrm := (corner * Vector3(rng.randf_range(0.6, 1), rng.randf_range(0.6, 1), rng.randf_range(0.6, 1))).normalized()
			planes.append(Plane(nrm, nrm.dot(corner * half) - rng.randf_range(0.005, 0.01)))
		var pts := Geometry3D.compute_convex_mesh_points(planes)
		_add_faces(st, planes, pts, centre, 0.0005)
		var box := PhysicsServer3D.box_shape_create()
		PhysicsServer3D.shape_set_data(box, half * 0.97)
		shapes.append([box, Transform3D(Basis.IDENTITY, centre)])
	return {"mesh": st.commit(), "shapes": shapes, "x0": x0, "x1": x1, "mid": mid, "volume": volume, "rows": rows}


func _shape(k: int, s: float, stretch := Vector3.ONE) -> RID:
	# k is an index into hulls.
	var key := "%d:%d:%s" % [k, roundi(s * 20), stretch]
	if shape_cache.has(key):
		return shape_cache[key]
	var scaled := PackedVector3Array()
	for p in hulls[k][0]:
		scaled.append(p * stretch * (roundi(s * 20) / 20.0) * 0.97)
	var rid := PhysicsServer3D.convex_polygon_shape_create()
	PhysicsServer3D.shape_set_data(rid, scaled)
	shape_cache[key] = rid
	return rid


## A piece of size `size` at `pos` smashed: breaks it into a few chunks flying off with `vel`.
func smash(pos: Vector3, size: Vector3, mat: String, vel: Vector3, debris := 1.0) -> void:
	# The insides break into their parts whatever the dust (PieceWorld keeps that light for them, and holds them to a
	# few a step: INTERIOR_BREAK_PER_STEP).
	if pw and is_instance_valid(pw) and pw.breaking_interior:
		_smash_interior(pos, size, mat, vel)
		return
	if not mat in MATS or debris < 0.3:
		return
	var volume := size.x * size.y * size.z
	if volume < 0.02:
		return
	var step := Engine.get_physics_frames()
	if step != spawned_step:
		spawned_step = step
		spawned_this_step = 0
	if spawned_this_step >= SPAWN_PER_STEP:
		return
	var fam := Structure.family(mat)
	if fam == "brick":
		_smash_bricks(pos, size, mat, vel, debris)
		return
	var n := clampi(int(volume * 6 * debris), 1 if debris < 1.0 else 2, 4)
	spawned_this_step += n
	var s0 := clampf(pow(volume / n, 1.0 / 3.0) * 1.15, 0.12, 0.9)
	for c in n:
		var s := s0
		var stretch := SPLINTER if mat == "wood" else (SLABBY if mat == "plaster" else Vector3.ONE)
		var k := rng.randi_range(0, SHAPES - 1)
		if fam == "concrete":
			# Concrete cracks into slabs held together by their bars, and spalls in thin flakes off the faces.
			var roll := rng.randf()
			if roll < 0.35:
				stretch = Vector3(1.5, 0.45, 1.25)
				k = rng.randi_range(0, REBAR_SHAPES - 1)          # slabs keep their bars
			elif roll < 0.55:
				stretch = Vector3(1.0, 0.22, 0.9)
				s = clampf(s0 * 0.6, 0.12, 0.4)
				k = rng.randi_range(REBAR_SHAPES, SHAPES - 1)     # a flake has none
		var at := pos + Vector3(rng.randf_range(-0.4, 0.4) * size.x, rng.randf_range(-0.4, 0.4) * size.y, rng.randf_range(-0.4, 0.4) * size.z)
		var basis := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU)
		# Weight from the material: a hull fills about 0.6 of its box. Tonnes, kept in a range the solver handles.
		var heft := clampf(Structure.MATERIALS[mat].density * 0.6 * s * s * s * stretch.x * stretch.y * stretch.z, 0.08, 6.0)
		var shapes := [[_shape(k, s, stretch), Transform3D.IDENTITY]]
		_spawn(mat, k, shapes, Transform3D(basis, at), at, heft, s, stretch, vel, rng.randf_range(0.45, 0.8), s < 0.3)


## The insides break into debris that stays: a partition into a few flat broken sheets of board, a ceiling into loose
## tiles, a long timber into lengths, a smashed cupboard into its panels. Each part is a plain box (drawn as the piece
## was, a unit box scaled), light, passing through the other insides (they sit on PieceWorld.INTERIOR_LAYER and only
## look for the structure, the ground and the rubble), heavily damped so it lies still within a second, and then hardens
## into a still body that stays where it fell. They are kept apart from the chunks (never retired for space), in pools
## big enough for every inside of the classic block; if a pool runs dry, the part is left out (only the dust shows).
const PANEL_MATS := ["plaster", "ceiling_tile", "wood", "fabric", "steel", "aluminium", "stone", "granite", "fixture"]
const PANEL_POOL := {"plaster": 3000, "ceiling_tile": 3000, "wood": 2000}
const PANEL_POOL_OTHER := 600
## A loose part lying still for this long (s) hardens, as PieceWorld.INTERIOR_SETTLE does for whole insides.
const PANEL_SETTLE := 0.35
## Parts are cut no smaller than this along a side (m): a ceiling breaks into tiles about this size, a partition into
## sheets about twice it.
const TILE := 0.75
const SHEET := 1.1
## The thinnest a part's collision box is made (m), so a thin sheet falling fast still lands on a slab.
const PANEL_MIN_THICK := 0.07
var panels: Array = []            # every interior part made (for freeing at exit)
var panel_stats := {"made": 0, "short": 0}


func _make_panel_pools() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	for m in PANEL_MATS:
		if not world.mats.has(m):
			continue
		var per: int = PANEL_POOL.get(m, PANEL_POOL_OTHER)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = box
		mm.instance_count = per
		var slots := PackedInt32Array()
		for i in per:
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
			slots.append(per - 1 - i)
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = world.mats[m]
		add_child(mi)
		mms["panel:" + m] = mm
		free_slots["panel:" + m] = slots


## Breaks one interior piece (centre pos, size, turned by PieceWorld.breaking_basis) into its parts. Each side longer
## than the part size for its kind is cut into two or three at uneven places; the thinnest side is never cut, so a
## board stays a board. At most six parts.
func _smash_interior(pos: Vector3, size: Vector3, mat: String, vel: Vector3) -> void:
	if not mms.has("panel:" + mat):
		return
	var basis: Basis = pw.breaking_basis
	var color: Color = pw.breaking_color
	var thin := 0
	for a in 3:
		if size[a] < size[thin]:
			thin = a
	var step := TILE if mat == "ceiling_tile" else SHEET
	var cuts := [PackedFloat32Array([0.0, 1.0]), PackedFloat32Array([0.0, 1.0]), PackedFloat32Array([0.0, 1.0])]
	var total := 1
	for a in 3:
		if a == thin:
			continue
		var n := clampi(int(size[a] / step + 0.5), 1, 3)
		if total * n > 6:
			n = maxi(1, 6 / total)
		total *= n
		var c := PackedFloat32Array([0.0])
		for k in range(1, n):
			c.append((k + rng.randf_range(-0.25, 0.25)) / n)
		c.append(1.0)
		cuts[a] = c
	for ix in cuts[0].size() - 1:
		for iy in cuts[1].size() - 1:
			for iz in cuts[2].size() - 1:
				var lo := Vector3(cuts[0][ix], cuts[1][iy], cuts[2][iz])
				var hi := Vector3(cuts[0][ix + 1], cuts[1][iy + 1], cuts[2][iz + 1])
				var part := (hi - lo) * size
				# Broken edges: each part a little short of its share, the thin side as it was.
				for a in 3:
					if a != thin:
						part[a] *= rng.randf_range(0.86, 0.96)
				var at := pos + basis * (((lo + hi) * 0.5 - Vector3(0.5, 0.5, 0.5)) * size)
				_spawn_panel(mat, part, Transform3D(basis, at), vel, color)


func _spawn_panel(mat: String, part: Vector3, xform: Transform3D, vel: Vector3, color: Color) -> void:
	var key := "panel:" + mat
	var slots: PackedInt32Array = free_slots[key]
	if slots.is_empty():
		panel_stats.short += 1
		return
	var slot := slots[slots.size() - 1]
	slots.resize(slots.size() - 1)
	free_slots[key] = slots
	var col := Vector3(maxf(part.x, PANEL_MIN_THICK), maxf(part.y, PANEL_MIN_THICK), maxf(part.z, PANEL_MIN_THICK))
	var q := (col * 20.0).round() / 20.0
	var sk := "box:%.2f:%.2f:%.2f" % [q.x, q.y, q.z]
	if not shape_cache.has(sk):
		var sh := PhysicsServer3D.box_shape_create()
		PhysicsServer3D.shape_set_data(sh, q.max(Vector3.ONE * PANEL_MIN_THICK) * 0.5)
		shape_cache[sk] = sh
	var b := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_add_shape(b, shape_cache[sk])
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, clampf(part.x * part.y * part.z * 400.0, 0.3, 4.0))
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, 0.9)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.5)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 2.0)
	PhysicsServer3D.body_set_max_contacts_reported(b, 0)
	PhysicsServer3D.body_set_collision_layer(b, PieceWorld.INTERIOR_LAYER)
	PhysicsServer3D.body_set_collision_mask(b, 1)
	PhysicsServer3D.body_set_space(b, space)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, xform)
	var v0 := vel * 0.5 + Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(0, 0.6), rng.randf_range(-0.8, 0.8))
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v0)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(rng.randf_range(-2, 2), rng.randf_range(-2, 2), rng.randf_range(-2, 2)))
	var mm: MultiMesh = mms[key]
	# The paint it had, with its broken edges showing a little damage.
	mm.set_instance_color(slot, Color(color.r, color.g, color.b, minf(color.a, 0.7)))
	mm.set_instance_custom_data(slot, Color(xform.origin.x, xform.origin.y, xform.origin.z, 0.0))
	var f := {"body": b, "key": key, "slot": slot, "scale": 1.0, "stretch": part, "hitting": false, "mass": 1.0, "calm": 0.0, "still": false, "age": 0.0, "drawn": false, "custom": xform.origin, "quick": true}
	panels.append(f)
	awake_list.append(f)
	panel_stats.made += 1
	_draw_one(f)


## Brick breaks along its mortar into more, smaller chunks than concrete: loose bricks, runs of a few in one course and
## small stepped clusters (BRICK_SHAPES), each one cut on the joints of the painted bond and put where those bricks
## stood in the smashed piece, square to the world as the wall was, so their edges are the wall's own mortar lines.
func _smash_bricks(pos: Vector3, size: Vector3, mat: String, vel: Vector3, debris: float) -> void:
	var n := clampi(int(size.x * size.y * size.z * 14 * debris), 2, 8)
	spawned_this_step += n
	# The bricks run along the wall's longer side; the shorter one is its thickness.
	var along := 0 if size.x >= size.z else 2
	var deep := 2 - along
	var lo := pos - size * 0.5
	var hi := pos + size * 0.5
	# The courses lying wholly inside the piece (or, in one thinner than a course, the one at its middle).
	var c_lo := ceili(lo.y / COURSE - 0.01)
	var c_hi := floori(hi.y / COURSE + 0.01) - 1
	if c_hi < c_lo:
		c_lo = floori(pos.y / COURSE)
		c_hi = c_lo
	# One brick deep: the thickness holds this many layers of bricks side by side, evenly spread through it.
	var layers := maxi(1, floori(size[deep] / BRICK_D + 0.01))
	var total := 0.0
	for w in BRICK_ODDS:
		total += w
	var taken := {}         # "layer:course:half brick" -> true, so no two chunks start inside each other
	var made := 0
	for c in n:
		var k := -1
		var c0 := 0
		var h0 := 0.0
		var layer := 0
		for attempt in 6:
			# Later tries take a single brick or a pair, which fit where a bigger cluster would not.
			var pick := rng.randf() * total
			var kk := 0
			while kk < BRICK_ODDS.size() - 1 and pick > BRICK_ODDS[kk]:
				pick -= BRICK_ODDS[kk]
				kk += 1
			if attempt >= 3:
				kk = [0, 1, 4, 5][rng.randi_range(0, 3)]
			var t: Dictionary = bricks[kk]
			var rows: Array = t.rows
			if c_hi - c_lo + 1 < rows.size():
				continue
			var cc := rng.randi_range(c_lo, c_hi - rows.size() + 1)
			var joint := brick_joint(cc)
			var j_min := ceili((lo[along] - joint - t.x0) / BRICK_L - 0.01)
			var j_max := floori((hi[along] - joint - t.x1) / BRICK_L + 0.01)
			if j_max < j_min:
				continue
			var hh := joint + rng.randi_range(j_min, j_max) * BRICK_L
			var ll := rng.randi_range(0, layers - 1)
			var cells: Array = []
			for r in rows:
				var first := roundi(hh / (BRICK_L * 0.5)) + int(r[1])
				for q in int(r[2]) * 2:
					cells.append("%d:%d:%d" % [ll, cc + int(r[0]), first + q])
			var free := true
			for key in cells:
				if taken.has(key):
					free = false
					break
			if not free:
				continue
			for key in cells:
				taken[key] = true
			k = kk
			c0 = cc
			h0 = hh
			layer = ll
			break
		if k < 0:
			if made > 0:
				continue
			# Too small for a whole brick: one brick on the grid nearest the middle, sticking out a little.
			k = 0
			c0 = clampi(floori(pos.y / COURSE), c_lo, c_hi)
			var joint0 := brick_joint(c0)
			h0 = joint0 + roundi((pos[along] - joint0 - BRICK_L * 0.5) / BRICK_L) * BRICK_L
		var tb: Dictionary = bricks[k]
		var mid: Vector3 = tb.mid
		var across := pos[deep] if layers == 1 else lo[deep] + BRICK_D * 0.5 + layer * (size[deep] - BRICK_D) / (layers - 1)
		var at := Vector3(h0 + mid.x, c0 * COURSE + mid.y, across)
		var basis := Basis.IDENTITY
		var custom := at
		if along == 2:
			# Bricks running along z: the chunk turned a quarter round so its local x (the bricks' length) points
			# along world z. The box mapping adds the local vertex to the custom position, so the custom's x carries
			# the world z the bricks were at, and the texture's joints still land on the chunk's edges.
			at = Vector3(across, c0 * COURSE + mid.y, h0 + mid.x)
			basis = Basis(Vector3.BACK, Vector3.UP, Vector3.LEFT)
			custom = Vector3(at.z, at.y, at.x)
		var heft := clampf(Structure.MATERIALS[mat].density * tb.volume, 0.08, 6.0)
		# Whole bricks with sound faces: only a little cracking drawn on them (more would hide the bond).
		var f := _spawn(mat, k, tb.shapes, Transform3D(basis, at), custom, heft, 1.0, Vector3.ONE, vel, rng.randf_range(0.12, 0.35), true)
		if not f.is_empty():
			f["bricks"] = {"along": along, "course": c0, "start": h0, "rows": tb.rows}
			made += 1


## One chunk: takes a free slot in the multimesh for mat and shape k (retiring the oldest chunk if the pool is full),
## makes its body from `shapes` ([shape RID, local transform]) at `xform`, throws it off with about `vel`, and draws
## it with the texture laid as if it still stood at `custom`. `damage` is how cracked its faces look; `ccd` turns on
## continuous collision for chunks small enough to pass through a floor in one step. Returns the chunk's entry, or an
## empty one if no slot could be had.
func _spawn(mat: String, k: int, shapes: Array, xform: Transform3D, custom: Vector3, heft: float, s: float, stretch: Vector3, vel: Vector3, damage: float, ccd: bool) -> Dictionary:
	var key := "%s:%d" % [mat, k]
	var slots: PackedInt32Array = free_slots[key]
	if slots.is_empty() or live.size() >= MAX_ALIVE:
		_retire_oldest()
		slots = free_slots[key]
		if slots.is_empty():
			return {}
	var slot := slots[slots.size() - 1]
	slots.resize(slots.size() - 1)
	free_slots[key] = slots
	var b := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	for sh in shapes:
		PhysicsServer3D.body_add_shape(b, sh[0], sh[1])
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, heft)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, 0.9)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.4)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.06)
	PhysicsServer3D.body_set_enable_continuous_collision_detection(b, ccd)
	PhysicsServer3D.body_set_max_contacts_reported(b, 2)
	PhysicsServer3D.body_set_space(b, space)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, xform)
	var v0 := vel * rng.randf_range(0.4, 1.0) + Vector3(rng.randf_range(-2, 2), rng.randf_range(0, 3), rng.randf_range(-2, 2))
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v0)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), rng.randf_range(-6, 6)))
	var mm: MultiMesh = mms[key]
	var shade := rng.randf_range(0.8, 1.0)
	# Broken surfaces: cracked and spalled (the piece shader draws damage from the colour's alpha).
	mm.set_instance_color(slot, Color(shade, shade, shade, 1.0 - damage))
	mm.set_instance_custom_data(slot, Color(custom.x, custom.y, custom.z, 0.0))
	var f := {"body": b, "key": key, "slot": slot, "scale": s, "stretch": stretch, "hitting": true, "mass": heft, "calm": 0.0, "still": false, "age": 0.0, "drawn": false, "custom": custom}
	live.append(f)
	awake_list.append(f)
	stats.spawned += 1
	if v0.length() > FLING_SPEED:
		flung.emit(f, mat)
	return f


## A chunk thrown fast (by a charge, mostly): the effects may draw a streak of dust behind it.
signal flung(f: Dictionary, mat: String)
const FLING_SPEED := 9.0


func _retire_oldest() -> void:
	if live.is_empty():
		return
	_retire(live.pop_front(), false)


## Takes a chunk away: its body goes and its drawing is parked out of sight (and it comes off live, unless the caller
## has already taken it off).
func _retire(f: Dictionary, on_live := true) -> void:
	if not f.body.is_valid():
		return
	if on_live:
		live.erase(f)
	PhysicsServer3D.free_rid(f.body)
	f.still = true
	f.body = RID()
	var mm: MultiMesh = mms[f.key]
	mm.set_instance_transform(f.slot, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
	if rebar_mms.has(f.key):
		rebar_mms[f.key].set_instance_transform(f.slot, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
	var slots: PackedInt32Array = free_slots[f.key]
	slots.append(f.slot)
	free_slots[f.key] = slots


func _physics_process(dt: float) -> void:
	# Half the moving chunks are looked at on even steps, the other half on odd ones.
	var parity := Engine.get_physics_frames() & 1
	var keep: Array = []
	for n in awake_list.size():
		var f: Dictionary = awake_list[n]
		if f.still:
			continue
		keep.append(f)
		if (n & 1) != parity:
			continue
		var step := dt * 2.0
		f.age += step
		var st := PhysicsServer3D.body_get_direct_state(f.body)
		if st == null:
			continue
		var speed := st.linear_velocity.length()
		if f.hitting:
			if speed < HIT_STOP:
				f.hitting = false
				PhysicsServer3D.body_set_max_contacts_reported(f.body, 0)
			elif speed > HIT_SPEED and pw and is_instance_valid(pw):
				for c in st.get_contact_count():
					var j: int = pw.rid_to_piece.get(st.get_contact_collider(c), -1)
					if j >= 0:
						pw.debris_hit(j, st.linear_velocity, f.mass)
						stats.hits += 1
		if st.sleeping or speed + st.angular_velocity.length() * 0.2 < SETTLE_SPEED:
			f.calm += step
		else:
			f.calm = 0.0
		var t := st.transform
		if t.origin.y < -10:
			f.calm = 99.0
		# Settle and harden, as the pieces do: a chunk lying still becomes a still body and costs nothing more.
		if f.calm > (PANEL_SETTLE if f.has("quick") else SETTLE_TIME) or f.age > MAX_AGE:
			PhysicsServer3D.body_set_mode(f.body, PhysicsServer3D.BODY_MODE_STATIC)
			PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
			f.still = true
			_just_still.append(f)
	awake_list = keep
	var awake := 0
	for f in awake_list:
		if not f.still:
			awake += 1
	stats.awake = awake


var _step := -1

func _process(_dt: float) -> void:
	# Drawn between their last two physics places, as the pieces are (smooth at any refresh rate).
	var step := Engine.get_physics_frames()
	var refresh := step != _step
	_step = step
	var frac := Engine.get_physics_interpolation_fraction()
	for f in awake_list:
		if not f.body.is_valid() or f.still:
			continue
		if refresh or not f.has("cur"):
			var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
			f["prev"] = f.get("cur", t)
			f["cur"] = t
		var tt: Transform3D = (f.prev as Transform3D).interpolate_with(f.cur, frac)
		var mm: MultiMesh = mms[f.key]
		var q: float = roundi(f.scale * 20) / 20.0
		mm.set_instance_transform(f.slot, Transform3D(tt.basis.scaled_local(f.stretch * q), tt.origin))
		if rebar_mms.has(f.key):
			rebar_mms[f.key].set_instance_transform(f.slot, Transform3D(tt.basis.scaled_local(Vector3.ONE * q), tt.origin))
	# Chunks that went still since the last frame are drawn once more where they came to rest.
	for f in _just_still:
		_draw_one(f)
	_just_still.clear()


var _just_still: Array = []

func _draw_one(f: Dictionary) -> void:
	if not f.body.is_valid():
		return
	var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var mm: MultiMesh = mms[f.key]
	var q: float = roundi(f.scale * 20) / 20.0
	mm.set_instance_transform(f.slot, Transform3D(t.basis.scaled_local(f.stretch * q), t.origin))
	if rebar_mms.has(f.key):
		rebar_mms[f.key].set_instance_transform(f.slot, Transform3D(t.basis.scaled_local(Vector3.ONE * q), t.origin))


## A blast wakes the still chunks near it so they are thrown again.
func blast(at: Vector3, power := 1.0) -> void:
	for f in live:
		var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var d := t.origin.distance_to(at)
		if d < 5.0 * power:
			if f.still:
				PhysicsServer3D.body_set_mode(f.body, PhysicsServer3D.BODY_MODE_RIGID)
				f.still = false
				f.calm = 0.0
				f.age = 0.0
				f.erase("cur")
				awake_list.append(f)
			var dir := (t.origin - at).normalized() + Vector3(0, 0.4, 0)
			PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, dir * (12.0 * (1.0 - d / (5.0 * power))))


func _exit_tree() -> void:
	for f in live:
		PhysicsServer3D.free_rid(f.body)
	for f in panels:
		PhysicsServer3D.free_rid(f.body)
	for r in shape_cache.values():
		PhysicsServer3D.free_rid(r)
	for t in bricks:
		for sh in t.shapes:
			PhysicsServer3D.free_rid(sh[0])
