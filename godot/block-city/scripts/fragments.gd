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
##
## Each family breaks its own way (BREAKUP): brick and stone flake into many small pieces and crumbs as well as their
## chunks, concrete into a few big slabs and lumps with bent reinforcing bars sticking out or lying loose, wood into
## long thin splinters along its grain, glass into thin flat shards and plaster into flat sheets and crumbs. Steel and
## aluminium don't chip at all: an overloaded member bends at a kink and stays one long bent piece, or tears into two
## long parts, with a loose plate or two at most. All of them settle and harden like the rest.
##
## A long piece of concrete, stone, brick or timber breaks only where it gave (local_break, planned by Fracture): the
## rest stays whole as one or two stubs with rough broken ends, and only the part that gave crumbles into small chunks,
## crumbs and grit, with concrete's bars left across the gap and timber's ends splintered.

const SHAPES := 12
const MAX_ALIVE := 1400           # fragments kept at once; the oldest shrink away past this
const SETTLE_SPEED := 0.22
const SETTLE_TIME := 0.7
const MAX_AGE := 10.0             # a chunk still rocking after this long is made still where it is
## The most chunks made in one physics step. A hundred charges at once smash a thousand pieces; past this the rest
## turn to dust and chips only, which costs nothing on the processor.
const SPAWN_PER_STEP := 90
const MATS := ["concrete", "brick", "stone", "wood", "brick_buff", "brick_dark", "sandstone", "granite", "precast", "plaster", "roof_tile", "shingle"]
## Wood breaks across the grain into long splinters: the same chunk shapes stretched along one axis.
const SPLINTER := Vector3(0.38, 0.38, 2.4)
## Plaster board snaps into flat slabs: the same shapes flattened and spread.
const SLABBY := Vector3(1.3, 0.3, 1.1)
## Wood splinters: thin and long, laid along the grain (the piece's longest side).
const SPLINTERS := [Vector3(0.24, 0.24, 3.2), Vector3(0.3, 0.18, 2.6), SPLINTER]
## The splinters of a timber member's broken part (local_break): shorter and stouter, to fit in the break.
const ZONE_SPLINTERS := [Vector3(0.3, 0.24, 2.2), Vector3(0.36, 0.22, 1.8), Vector3(0.28, 0.28, 2.0)]
## How each family breaks up. per_m3: chunks per cubic metre of the broken piece (times its debris), between min and
## max. crumbs_per_m3 / crumbs_max: small flakes and crumbs besides (0.05 to 0.1 m), drawn with the first CRUMB_SHAPES
## hulls. Brick's chunks are its whole-brick clusters (_smash_bricks); steel's are its bent members (_smash_steel);
## glass counts by the pane's area, not its volume.
const BREAKUP := {
	"brick": {"per_m3": 14.0, "min": 2, "max": 8, "crumbs_per_m3": 24.0, "crumbs_max": 6},
	"stone": {"per_m3": 8.0, "min": 2, "max": 5, "crumbs_per_m3": 10.0, "crumbs_max": 3},
	"concrete": {"per_m3": 6.0, "min": 2, "max": 4, "crumbs_per_m3": 0.0, "crumbs_max": 0},
	"wood": {"per_m3": 10.0, "min": 2, "max": 6, "crumbs_per_m3": 0.0, "crumbs_max": 0},
	"plaster": {"per_m3": 8.0, "min": 2, "max": 5, "crumbs_per_m3": 12.0, "crumbs_max": 4},
	"glass": {"per_m2": 2.5, "min": 2, "max": 6},
}
const CRUMB_SHAPES := 3
const GLASS_SHAPES := 4
const GLASS_T := 0.022            # a shard's thickness, about a pane's
## Glass has its own budget per step (a blast breaks a whole street's windows), so it never takes the slots of chunks.
const GLASS_PER_STEP := 30
var glass_this_step := 0
## Members (steel, aluminium) and loose bars are drawn as one or two boxes each, from a unit-box multimesh per material.
const BAR_POOL := {"steel": 260, "aluminium": 140, "corrugated": 80, "rebar": 180}
const REBAR_R := 0.016            # a reinforcing bar's half thickness
var rebar_mat: StandardMaterial3D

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
	rebar_mat = _rebar_material()
	# Crumbs for the families that flake, thin shards for glass, plates for metal, and the unit boxes that members and
	# loose bars are drawn with.
	for m in MATS:
		if Structure.family(m) in ["brick", "stone", "plaster", "concrete"]:
			for k in CRUMB_SHAPES:
				_pool("%s:c%d" % [m, k], hulls[k][1], world.mats[m], 90)
		# The whole parts of a piece broken locally (local_break): a unit box drawn at each stub's size, textured as
		# the piece was where it stood.
		if Structure.family(m) in Fracture.FAMILIES:
			_pool("%s:stub" % m, unit_box(), world.mats[m], STUB_POOL)
	cage_mat = StandardMaterial3D.new()
	cage_mat.albedo_color = Color(0.25, 0.16, 0.11)    # rusty bar, a little brighter than the loose ones so it reads
	cage_mat.metallic = 0.55
	cage_mat.roughness = 0.6
	cage_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for k in GLASS_SHAPES:
		_pool("glass:%d" % k, hulls[k][1], world.mats["glass"], 80)
	var unit := unit_box()
	# Every steel-family material bends its own members (corrugated sheet folds like the rest).
	for m in ["steel", "aluminium", "corrugated"]:
		_pool("%s:p0" % m, hulls[0][1], world.mats[m], 60)
		_pool("%s:bar" % m, unit, world.mats[m], BAR_POOL[m])
	_pool("rebar:bar", unit, rebar_mat, BAR_POOL.rebar)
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
				ri.material_override = rebar_mat
				add_child(ri)
				rebar_mms["%s:%d" % [m, k]] = rm


var _unit: BoxMesh
func unit_box() -> BoxMesh:
	if _unit == null:
		_unit = BoxMesh.new()
		_unit.size = Vector3.ONE
	return _unit


## One multimesh of `count` instances, all parked out of sight and free.
func _pool(key: String, mesh: Mesh, mat: Material, count: int) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	var slots := PackedInt32Array()
	for i in count:
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
		slots.append(count - 1 - i)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	add_child(mi)
	mms[key] = mm
	free_slots[key] = slots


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
## `gave`: where it gave, as an offset from its centre (PieceWorld.fail_point); by default what the block reports for the
## piece it is breaking up right now (PieceWorld.smash_at). Steel bends there.
func smash(pos: Vector3, size: Vector3, mat: String, vel: Vector3, debris := 1.0, gave: Variant = null) -> void:
	if gave == null and pw and is_instance_valid(pw):
		gave = pw.smash_at
	# The materials added later borrow the broken pieces of the old material nearest them (MaterialLib.debris), so
	# the pools here stay as they were.
	mat = MaterialLib.debris(mat)
	var fam := Structure.family(mat)
	if debris < 0.3 or not (mat in MATS or fam in ["steel", "glass"]):
		return
	var step := Engine.get_physics_frames()
	if step != spawned_step:
		spawned_step = step
		spawned_this_step = 0
		glass_this_step = 0
		local_this_step = 0
		made_this_step = 0
	# The insides break into boards, studs and panels instead (interior_debris.gd).
	if pw and is_instance_valid(pw) and pw.breaking_interior:
		return
	if fam == "glass":
		_smash_glass(pos, size, vel, debris)
		return
	var volume := size.x * size.y * size.z
	if volume < 0.02 or spawned_this_step >= SPAWN_PER_STEP:
		return
	# A long piece of the building breaks only where it gave; the rest stays whole (local_break). PieceWorld says which
	# piece this is and how it stood while it emits piece_destroyed.
	if local_breaks and pw and is_instance_valid(pw) and pw.breaking >= 0 and Fracture.suits(size, fam) \
			and local_this_step < Fracture.PER_STEP:
		if local_break(pw.breaking_xform, pw.pieces[pw.breaking].pos, size, mat, vel, debris, gave, pw.breaking):
			pw.broke_locally = true
			return
	if fam == "steel":
		_smash_steel(pos, size, mat, vel, debris, gave)
		return
	if fam == "brick":
		_smash_bricks(pos, size, mat, vel, debris)
		_crumbs(pos, size, mat, vel, debris)
		_grit(pos, size, mat, vel, debris)
		return
	var prof: Dictionary = BREAKUP.get(fam, BREAKUP.stone)
	var n := clampi(int(volume * prof.per_m3 * debris), 1 if debris < 1.0 else int(prof.min), int(prof.max))
	spawned_this_step += n
	var s0 := clampf(pow(volume / n, 1.0 / 3.0) * 1.15, 0.12, 0.9)
	# The grain of wood runs along the piece's longest side.
	var grain := 0
	for a in 3:
		if size[a] > size[grain]:
			grain = a
	for c in n:
		var s := s0
		var stretch := SLABBY if fam == "plaster" else Vector3.ONE
		var k := rng.randi_range(0, SHAPES - 1)
		var basis := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU)
		if fam == "wood":
			# Long thin splinters along the grain, as long as the piece allows, a little askew.
			stretch = SPLINTERS[rng.randi_range(0, SPLINTERS.size() - 1)]
			s = clampf(minf(pow(volume / n / (stretch.x * stretch.y * stretch.z * 0.6), 1.0 / 3.0), size[grain] * 0.7 / stretch.z), 0.08, 0.6)
			var along := Vector3.ZERO
			along[grain] = 1.0
			basis = Basis.looking_at(along.rotated(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf_range(-0.25, 0.25)), Vector3.UP if grain != 1 else Vector3.RIGHT)
			basis = basis.rotated(basis.z, rng.randf() * TAU)
		elif fam == "concrete":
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
		# Weight from the material: a hull fills about 0.6 of its box. Tonnes, kept in a range the solver handles.
		var heft := clampf(Structure.MATERIALS[mat].density * 0.6 * s * s * s * stretch.x * stretch.y * stretch.z, 0.08, 6.0)
		var shapes := [[_shape(k, s, stretch), Transform3D.IDENTITY]]
		_spawn("%s:%d" % [mat, k], shapes, Transform3D(basis, at), at, heft, s, stretch, vel, rng.randf_range(0.45, 0.8), s < 0.3)
	if fam == "concrete":
		_loose_bars(pos, size, vel, debris)
	_crumbs(pos, size, mat, vel, debris)
	_grit(pos, size, mat, vel, debris)


## Grit (slivers for timber) from a piece broken up whole: fewer than from a local break, the piece mostly going to its
## chunks, but enough that a smashed wall pours a little fine stuff too.
func _grit(pos: Vector3, size: Vector3, mat: String, vel: Vector3, debris: float) -> void:
	if not Structure.family(mat) in ["concrete", "brick", "stone", "wood"]:
		return
	var n := clampi(int(size.x * size.y * size.z * 240.0 * debris), 12, 90)
	crumbled.emit(pos, size, mat, vel, n)
	local_stats.grit += n



## Local breaks (see Fracture): on unless turned off (the old whole-piece breakup, for comparison and the benchmarks).
var local_breaks := true
var local_this_step := 0
const STUB_POOL := 48
## The most broken ends and bar cages drawn at once (each its own small mesh); the oldest go back to a plain end.
const MAX_DECOS := 140
var decos: Array = []             # MeshInstance3D, oldest first
var cage_mat: StandardMaterial3D
## A small chunk of the broken zone (m): from this to three times it, most of them near the small end.
const ZONE_CHUNK := 0.055
## Grit and slivers too small to be bodies: thrown by the effects (fx.gd's grit), count per break.
signal crumbled(pos: Vector3, size: Vector3, mat: String, vel: Vector3, count: int)
var local_stats := {"breaks": 0, "stubs": 0, "zone_chunks": 0, "crumbs": 0, "grit": 0, "bars": 0, "last_ms": 0.0, "total_ms": 0.0}


## Breaks a piece only where it gave: `xform` is how it stands (its centre and turn), `rest` where its centre stood as
## built (for laying the texture on what is left), `size` its box, `gave` where it gave as an offset from its centre in its
## own frame (or null). The parts either side of the break stay whole as stubs: a stub that something still standing holds
## up (a column's foot on its floor, a beam's end in its column) stays where it is; the rest fall with the blow. Between
## them the zone crumbles: small chunks and crumbs as bodies, grit and slivers as particles, concrete's bars bowed across
## the gap, timber's ends splintered. Returns false (and does nothing) if the piece is better broken up whole.
func local_break(xform: Transform3D, rest: Vector3, size: Vector3, mat: String, vel: Vector3, debris: float, gave: Variant, piece := -1) -> bool:
	var fam := Structure.family(mat)
	var dmg := 0.0
	if piece >= 0 and pw and is_instance_valid(pw):
		dmg = pw.damage[piece]
	var pl: Dictionary = Fracture.plan(size, rest, fam, gave, dmg, rng)
	if pl.is_empty():
		return false
	var stub_key := "%s:stub" % mat
	if not mms.has(stub_key) or (free_slots[stub_key] as PackedInt32Array).size() < (pl.stubs as Array).size():
		return false
	local_this_step += 1
	local_stats.breaks += 1
	# Making a break's bodies and meshes costs a millisecond or two; a charge breaking ten members at once would put
	# them all in one frame. The first few of a step are made at once, the rest a few a step after (a frame or two
	# under the flash and the dust, which nobody sees).
	var job := [pl, xform, rest, size, mat, fam, vel, debris, piece, dmg]
	if made_this_step < LOCAL_NOW:
		made_this_step += 1
		_make_local(job)
	else:
		local_queue.append(job)
	return true


## Local breaks made at once in a physics step; the rest wait for the next steps (local_queue), LOCAL_NOW a step.
const LOCAL_NOW := 3
var made_this_step := 0
var local_queue: Array = []


func _make_local(job: Array) -> void:
	var t0 := Time.get_ticks_usec()
	var pl: Dictionary = job[0]
	var xform: Transform3D = job[1]
	var rest: Vector3 = job[2]
	var size: Vector3 = job[3]
	var mat: String = job[4]
	var fam: String = job[5]
	var vel: Vector3 = job[6]
	var debris: float = job[7]
	var piece: int = job[8]
	var dmg: float = job[9]
	var stub_key := "%s:stub" % mat
	var basis := xform.basis.orthonormalized()
	var at_rest := xform.basis.is_equal_approx(Basis.IDENTITY)
	var zone: AABB = pl.zone
	var zone_world := Transform3D(basis, xform * zone.get_center())
	# The stubs.
	var made: Array = []
	for n in (pl.stubs as Array).size():
		var sb: AABB = pl.stubs[n]
		var c := sb.get_center()
		var held_by := _stub_held(piece, xform * c, sb.size) if at_rest and piece >= 0 else PackedInt32Array()
		var held := not held_by.is_empty()
		# What isn't held falls: with part of the blow (the zone took most of it) and a slight turn away from the break.
		var away := (c - zone.get_center()).normalized()
		var v := Vector3.ZERO if held else vel * 0.25 + basis * away * 0.4
		# Its cracks gather at its broken end (piece.gdshader's hot spot): where on its longest side that end is.
		var hot := -1.0
		var la := 0
		for k in 3:
			if sb.size[k] > sb.size[la]:
				la = k
		for e in pl.ends:
			if e[0] == n and absf((e[1] as Vector3)[la]) > 0.5:
				hot = 1.0 if (e[1] as Vector3)[la] > 0.0 else 0.0
		var f := _spawn_stub(stub_key, mat, Transform3D(basis, xform * c), rest + c, sb.size, v, held, 0.4 + 0.35 * dmg, hot)
		if held and not f.is_empty():
			f["held_by"] = held_by
			held_stubs.append(f)
		made.append(f)
		local_stats.stubs += 1
	# The broken ends, each drawn on the stub it belongs to.
	# How far the broken ends stand out into the gap: concrete's crushed core and spalls well out, timber's ragged face
	# less (its splinters go further), brick by whole courses (Fracture._brick_end).
	var depth: float = minf({"concrete": 0.4, "stone": 0.3, "brick": 0.0, "wood": 0.25}[fam] * zone.size[pl.axis], 0.16)
	var per_stub := {}
	for e in pl.ends:
		var n: int = e[0]
		if made[n].is_empty():
			continue
		if not per_stub.has(n):
			per_stub[n] = SurfaceTool.new()
			(per_stub[n] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
		Fracture.end_mesh(per_stub[n], fam, e[1], e[2], depth * rng.randf_range(0.7, 1.3), rng)
	for n in per_stub:
		var sb: AABB = pl.stubs[n]
		var c := sb.get_center()
		var mi := _make_deco(_with_rest((per_stub[n] as SurfaceTool), rest), world.mats[mat])
		# The mesh is in the piece's frame; the stub's body is at the stub's centre.
		_attach(made[n], mi, Transform3D(Basis.IDENTITY, -c))
	# Concrete's bars, across the zone, hung on the stub that stays (or the first).
	if fam == "concrete" and _reinforced(piece):
		var push := Vector3.ZERO
		if vel.length() > 3.0:
			push = basis.inverse() * vel.normalized()
		var down := basis.inverse() * Vector3.DOWN
		var host := 0
		for n in made.size():
			if not made[n].is_empty() and made[n].still:
				host = n
				break
		if not made[host].is_empty():
			var cm: ArrayMesh = Fracture.cage_mesh(pl, size, push, down, rng)
			var mi := _make_deco(cm, cage_mat)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			_attach(made[host], mi, Transform3D(Basis.IDENTITY, -(pl.stubs[host] as AABB).get_center()))
			local_stats.bars += 1
	# The zone itself.
	_crumble(zone_world, zone.size, rest + zone.get_center(), mat, fam, vel, debris, pl.axis)
	local_stats.last_ms = (Time.get_ticks_usec() - t0) / 1000.0
	local_stats.total_ms += local_stats.last_ms


## Whether a stub of a still piece at `at` (its centre) of `size` is held up by something of the building still standing
## that it touches: under it, or beside it (a beam's end sitting in its column, a pier's foot on its wall). What only
## touches it from above doesn't hold it, as in Support.hangs.
## Returns the pieces that hold it ([-1] for the ground), empty if nothing does.
func _stub_held(piece: int, at: Vector3, size: Vector3) -> PackedInt32Array:
	var p: Structure.Piece = pw.pieces[piece]
	var box := AABB(at - size * 0.5 - Vector3.ONE * 0.04, size + Vector3.ONE * 0.08)
	var by := PackedInt32Array()
	if p.anchored and at.y - size.y * 0.5 < p.pos.y - p.size.y * 0.5 + 0.05:
		by.append(-1)
		return by
	for j in p.neighbours:
		if not pw.alive[j] or not pw._still(j) or pw.interior[j]:
			continue
		var q: Structure.Piece = pw.pieces[j]
		if q.mat == "glass" or q.trim:
			continue
		var qb := AABB(q.pos - q.size * 0.5, q.size)
		if not box.intersects(qb):
			continue
		if q.pos.y - q.size.y * 0.5 > at.y + size.y * 0.5 - 0.05:
			continue          # only above it
		by.append(j)
	return by


## A stub is a tonne or more of slab, beam or column: what it comes to rest on of the building's insides (a partition, a
## ceiling, a cupboard) can't hold it, and breaks under it, so it settles on the structure or the rubble instead of
## hanging on a plasterboard wall. True if it broke anything.
func _crush_under(f: Dictionary, t: Transform3D) -> bool:
	if not pw or not is_instance_valid(pw) or f.get("crushed_under", 0) >= 3:
		return false
	f["crushed_under"] = f.get("crushed_under", 0) + 1
	var box := BoxShape3D.new()
	box.size = (f.stretch as Vector3) + Vector3(0.04, 0.04, 0.04)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(t.basis, t.origin - Vector3(0, 0.08, 0))
	q.collision_mask = PieceWorld.INTERIOR_LAYER
	q.exclude = [f.body]
	var broke := false
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 16):
		var j: int = pw.rid_to_piece.get(hit.rid, -1)
		if j >= 0 and pw.alive[j] and pw.interior[j]:
			var q2: Structure.Piece = pw.pieces[j]
			var at := pw.transform_of(j).origin
			pw.destroy(j, Vector3(0, -1, 0), 0.4)
			# What lay on it (parts of the insides already broken, chunks) has lost what it lay on. PieceWorld doesn't
			# track that for the insides themselves, so say so here.
			var e := maxf(q2.size.x, maxf(q2.size.y, q2.size.z))
			pw._lost_boxes.append(AABB(at - Vector3(e * 0.5 + 0.15, 0.0, e * 0.5 + 0.15), Vector3(e + 0.3, e * 0.5 + 0.6, e + 0.3)))
			broke = true
	if broke:
		PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_SLEEPING, false)
		PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3(0, -0.6, 0))
	return broke


## Held stubs whose holders have all gone (fallen, broken) since they were made fall too: a slab's edge or a beam's
## end hung from what has since come down would otherwise stay in the air. Looked at every HELD_EVERY steps.
const HELD_EVERY := 6
var held_stubs: Array = []        # entries of still stubs that something of the building holds

func _check_held() -> void:
	if held_stubs.is_empty() or not pw or not is_instance_valid(pw):
		return
	var keep: Array = []
	for f in held_stubs:
		if not f.body.is_valid() or not f.still:
			continue
		var ok := false
		for j in f.held_by:
			if j < 0 or (pw.alive[j] and pw._still(j)):
				ok = true
				break
		if ok:
			keep.append(f)
		else:
			_wake_chunk(f)
	held_stubs = keep


## Whether broken concrete shows bars: what the structural model says (Piece.rebar, where it gives one), else any
## concrete member of the frame does (columns, beams, slabs, walls; not a footing's mass or a kerb).
func _reinforced(piece: int) -> bool:
	if piece < 0 or not pw or not is_instance_valid(pw):
		return true
	var p: Structure.Piece = pw.pieces[piece]
	if "rebar" in p:
		return float(p.get("rebar")) > 0.0
	return p.role != "footing" and (p.role != "" or p.bearing)


## One stub: a whole part of a broken piece, drawn from its material's unit box at its size, textured from `custom`
## (where its centre stood as built). `held`: it stays where it is, a still body, until what holds it goes.
func _spawn_stub(key: String, mat: String, xform: Transform3D, custom: Vector3, size: Vector3, vel: Vector3, held: bool, damage: float, hot := -1.0) -> Dictionary:
	var got := _take_slots(key, 1)
	if got.is_empty():
		return {}
	var slot := got[0]
	var skey := "stub:%s" % Vector3i((size * 1000).round())
	if not shape_cache.has(skey):
		var rid := PhysicsServer3D.box_shape_create()
		PhysicsServer3D.shape_set_data(rid, (size * 0.5 - Vector3.ONE * 0.004).max(Vector3.ONE * 0.02))
		shape_cache[skey] = rid
	var heft := clampf(Structure.MATERIALS[mat].density * size.x * size.y * size.z, 0.2, 10.0)
	var b := _body([[shape_cache[skey], Transform3D.IDENTITY]], xform, heft, minf(size.x, minf(size.y, size.z)) < 0.25)
	var mm: MultiMesh = mms[key]
	var shade := rng.randf_range(0.9, 1.0)
	mm.set_instance_color(slot, Color(shade, shade, shade, 1.0 - damage))
	# Weathering 0, and the hot spot packed above it as PieceWorld._set_hot packs it.
	var w := 0.0 if hot < 0.0 else 2.0 * (1 + roundi(hot * 31.0))
	mm.set_instance_custom_data(slot, Color(custom.x, custom.y, custom.z, w))
	var f := {"body": b, "key": key, "slot": slot, "scale": 1.0, "stretch": size, "hitting": not held, "mass": heft, "calm": 0.0,
		"still": false, "age": 0.0, "drawn": false, "custom": custom, "stub": true, "fill": 1.0}
	live.append(f)
	stats.spawned += 1
	if held:
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		f.still = true
		_list_still(f, xform.origin)
		_place(f, xform)
	else:
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, vel)
		PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.3, 0.3), rng.randf_range(-0.6, 0.6)))
		awake_list.append(f)
		_place(f, xform)
	return f


## A broken end or a bar cage: its own small mesh, drawn with `mat` (the piece's material, or the bars' own).
func _make_deco(mesh: Mesh, mat: Material) -> MeshInstance3D:
	while decos.size() >= MAX_DECOS:
		_drop_deco(decos[0])
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)
	decos.append(mi)
	return mi


## The mesh in `st`, each vertex carrying where the piece's centre stood as built (CUSTOM0, read by piece.gdshader), so
## a broken end is textured as the piece was there and lines up with its stub.
static func _with_rest(st: SurfaceTool, rest: Vector3) -> ArrayMesh:
	var arr := st.commit_to_arrays()
	var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var c0 := PackedFloat32Array()
	c0.resize(n * 4)
	for k in n:
		c0[k * 4] = rest.x
		c0[k * 4 + 1] = rest.y
		c0[k * 4 + 2] = rest.z
		c0[k * 4 + 3] = 1.0
	arr[Mesh.ARRAY_CUSTOM0] = c0
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh


func _drop_deco(mi: Variant) -> void:
	decos.erase(mi)
	if is_instance_valid(mi):
		(mi as Node).queue_free()


func _attach(f: Dictionary, mi: MeshInstance3D, local: Transform3D) -> void:
	if not f.has("deco"):
		f["deco"] = []
	f.deco.append([mi, local])
	_place(f, PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM))


## The part of a piece that gave, broken small: `xf` is the zone's centre and turn, `zsize` its box, `rest` where its
## centre stood. Concrete and stone go to small jagged chunks (a few big enough to tumble, most a hand's width or less),
## flakes and crumbs; brick to whole bricks along its mortar, half bricks and crumbs; timber to long thin splinters
## along its grain (`axis`, in the piece's frame). All of them throw grit (fx).
func _crumble(xf: Transform3D, zsize: Vector3, rest: Vector3, mat: String, fam: String, vel: Vector3, debris: float, axis: int) -> void:
	var volume := zsize.x * zsize.y * zsize.z
	var pos := xf.origin
	var room := SPAWN_PER_STEP + 30 - spawned_this_step
	if fam == "brick":
		_smash_bricks(pos, _world_size(xf.basis, zsize), mat, vel, maxf(debris, 1.0) * 1.6)
		_crumbs(pos, _world_size(xf.basis, zsize), mat, vel, 1.0, clampi(int(volume * 60), 3, 10))
		crumbled.emit(pos, _world_size(xf.basis, zsize), mat, vel, clampi(int(volume * 900), 30, 220))
		local_stats.grit += clampi(int(volume * 900), 30, 220)
		return
	if fam == "wood":
		var along := xf.basis * Vector3(1 if axis == 0 else 0, 1 if axis == 1 else 0, 1 if axis == 2 else 0)
		var n := mini(clampi(int(volume * 140 * debris), 5, 14), room)
		for c in n:
			var stretch: Vector3 = ZONE_SPLINTERS[rng.randi_range(0, ZONE_SPLINTERS.size() - 1)]
			# As long as the break allows, kept inside it (a splinter poking into a stub would be shoved out hard), and
			# never thinner than about 2 cm: thinner bodies stick in the ground and never settle. The hair-thin ones are
			# the splintered ends' and the effects' slivers.
			var s := clampf(zsize[axis] * rng.randf_range(0.5, 0.85) / stretch.z, 0.085, 0.2)
			var dir := along.rotated(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf_range(-0.12, 0.12))
			var b := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT)
			b = b.rotated(b.z, rng.randf() * TAU)
			var room_v := (zsize * 0.5 - Vector3.ONE * s * stretch.x * 0.5).max(Vector3.ZERO)
			room_v[axis] = maxf(zsize[axis] * 0.5 - s * stretch.z * 0.5, 0.0)
			var at := xf * Vector3(rng.randf_range(-1, 1) * room_v.x, rng.randf_range(-1, 1) * room_v.y, rng.randf_range(-1, 1) * room_v.z)
			var k := rng.randi_range(0, SHAPES - 1)
			var heft := clampf(0.6 * 0.6 * s * s * s * stretch.x * stretch.y * stretch.z, 0.03, 1.0)
			var f := _spawn("%s:%d" % [mat, k], [[_shape(k, s, stretch), Transform3D.IDENTITY]], Transform3D(b, at), rest + (at - pos), heft, s, stretch, vel * 0.8, rng.randf_range(0.3, 0.6), true)
			if not f.is_empty():
				spawned_this_step += 1
				local_stats.zone_chunks += 1
		crumbled.emit(pos, _world_size(xf.basis, zsize), mat, vel, clampi(int(volume * 700), 30, 160))
		local_stats.grit += clampi(int(volume * 700), 30, 160)
		return
	# Concrete and stone: small chunks, sizes spread as broken concrete's are (many small, few large).
	# While a big collapse keeps many chunks awake, each break makes fewer (its grit makes up the look).
	var busy := 0.5 if stats.awake > 500 else 1.0
	var n := mini(clampi(int(volume * 200 * debris * busy), 6, 20), room)
	for c in n:
		var s := ZONE_CHUNK * pow(3.0, rng.randf() * rng.randf())
		s = minf(s, minf(zsize.x, minf(zsize.y, zsize.z)) * 0.9)
		s = maxf(s, 0.05)
		var k := rng.randi_range(0, SHAPES - 1)
		var stretch := Vector3.ONE
		if rng.randf() < 0.3:
			stretch = Vector3(1.2, 0.4, 1.0)     # a flake off the face
		var b := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU)
		var room_v := (zsize * 0.5 - Vector3.ONE * s * 0.5).max(Vector3.ZERO)
		var at := xf * Vector3(rng.randf_range(-1, 1) * room_v.x, rng.randf_range(-1, 1) * room_v.y, rng.randf_range(-1, 1) * room_v.z)
		var heft := clampf(Structure.MATERIALS[mat].density * 0.6 * s * s * s * stretch.x * stretch.y * stretch.z, 0.03, 2.0)
		var f := _spawn("%s:%d" % [mat, k], [[_shape(k, s, stretch), Transform3D.IDENTITY]], Transform3D(b, at), rest + (at - pos), heft, s, stretch, vel * rng.randf_range(0.5, 1.1), rng.randf_range(0.5, 0.85), true, s > 0.12)
		if not f.is_empty():
			spawned_this_step += 1
			local_stats.zone_chunks += 1
			# Crushed concrete mostly spills out and drops round the foot of what broke, rather than flying off: the
			# blow's share and a little outward from the break, not _throw's full scatter.
			var out := (at - pos)
			out.y = 0.0
			var v := vel * rng.randf_range(0.3, 0.8) + out.normalized() * rng.randf_range(0.3, 1.4) + Vector3(0, rng.randf_range(-0.5, 0.8), 0)
			PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v)
	var before := spawned_this_step
	_crumbs(pos, _world_size(xf.basis, zsize), mat, vel, 1.0, clampi(int(volume * 90), 3, 8))
	local_stats.crumbs += spawned_this_step - before
	var g := clampi(int(volume * 3000 * debris), 80, 320)
	crumbled.emit(pos, _world_size(xf.basis, zsize), mat, vel, g)
	local_stats.grit += g


## The world-axis box round a box of `size` turned by `b`.
static func _world_size(b: Basis, size: Vector3) -> Vector3:
	return Basis(b.x.abs(), b.y.abs(), b.z.abs()) * size

## Small flakes and crumbs off a brick, stone or plaster piece (BREAKUP's crumbs), besides its chunks: 5 to 10 cm, some
## flat. They only take what is left of the step's budget, report no hits and are too light to hurt anything.
func _crumbs(pos: Vector3, size: Vector3, mat: String, vel: Vector3, debris: float, count := 0) -> void:
	var prof: Dictionary = BREAKUP.get(Structure.family(mat), {})
	if count <= 0 and (prof.is_empty() or prof.crumbs_max == 0):
		return
	if not mms.has("%s:c0" % mat):
		return
	var n := count if count > 0 else clampi(int(size.x * size.y * size.z * prof.crumbs_per_m3 * debris), 1, int(prof.crumbs_max))
	n = mini(n, SPAWN_PER_STEP + 20 - spawned_this_step)
	for c in n:
		var k := rng.randi_range(0, CRUMB_SHAPES - 1)
		var s := 0.05 if rng.randf() < 0.55 else 0.1
		var stretch := Vector3.ONE if rng.randf() < 0.6 else Vector3(1.2, 0.4, 1.0)
		var at := pos + Vector3(rng.randf_range(-0.45, 0.45) * size.x, rng.randf_range(-0.45, 0.45) * size.y, rng.randf_range(-0.45, 0.45) * size.z)
		var basis := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU)
		var heft := clampf(Structure.MATERIALS[mat].density * 0.6 * s * s * s * stretch.x * stretch.y * stretch.z, 0.02, 0.2)
		var f := _spawn("%s:c%d" % [mat, k], [[_shape(k, s, stretch), Transform3D.IDENTITY]], Transform3D(basis, at), at, heft, s, stretch, vel * 1.2, rng.randf_range(0.5, 0.9), true, false)
		if not f.is_empty():
			f["crumb"] = true
			spawned_this_step += 1


## A pane bursting: a few thin flat shards as well as the glittering particles the effects throw (fx.gd). Counted by the
## pane's area, on glass's own budget.
func _smash_glass(pos: Vector3, size: Vector3, vel: Vector3, debris: float) -> void:
	var dims := [size.x, size.y, size.z]
	dims.sort()
	var area: float = dims[1] * dims[2]
	if area < 0.05 or glass_this_step >= GLASS_PER_STEP:
		return
	var prof: Dictionary = BREAKUP.glass
	var n := mini(clampi(int(area * prof.per_m2 * debris), int(prof.min), int(prof.max)), GLASS_PER_STEP - glass_this_step)
	glass_this_step += n
	var thin := 0
	for a in 3:
		if size[a] < size[thin]:
			thin = a
	for c in n:
		var k := rng.randi_range(0, GLASS_SHAPES - 1)
		var s: float = roundi(clampf(sqrt(area / n) * rng.randf_range(0.5, 0.9), 0.1, 0.45) * 20) / 20.0
		var stretch := Vector3(1.0, GLASS_T / s, rng.randf_range(0.5, 1.0))
		stretch.z = roundf(stretch.z * 4.0) / 4.0
		var at := pos + Vector3(rng.randf_range(-0.4, 0.4) * size.x, rng.randf_range(-0.4, 0.4) * size.y, rng.randf_range(-0.4, 0.4) * size.z)
		# Lying in the pane's plane as it broke, turned a little.
		var nrm := Vector3.ZERO
		nrm[thin] = 1.0
		var basis := Basis.looking_at(nrm.cross(Vector3.UP if thin != 1 else Vector3.RIGHT), nrm).rotated(nrm, rng.randf() * TAU)
		basis = basis.rotated(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf_range(-0.3, 0.3))
		var heft := clampf(2.5 * 0.6 * s * s * s * stretch.x * stretch.y * stretch.z, 0.01, 0.2)
		var f := _spawn("glass:%d" % k, [[_shape(k, s, stretch), Transform3D.IDENTITY]], Transform3D(basis, at), at, heft, s, stretch, vel, 0.0, true, false)
		if not f.is_empty():
			f["shard"] = true


## Steel and aluminium bend rather than break: the member kinks where it was overloaded (where the blast or the knock
## pushed it, `vel`'s side) and stays one long piece, its two arms trailing back from the kink. A hard blow (debris over
## 1) can tear it in two at the kink, two long straight parts, and throw off a plate or two. Never chips.
## The kink is where it gave when that is known (`gave`, offset from its centre: the charge's nearest point, or the
## overloaded joint), a little in from the end so both arms stay long enough to read as a bend; else along its middle.
const KINK_END := 0.12
func _smash_steel(pos: Vector3, size: Vector3, mat: String, vel: Vector3, debris: float, gave: Variant = null) -> void:
	var ax := 0
	for a in 3:
		if size[a] > size[ax]:
			ax = a
	var u := Vector3.ZERO
	u[ax] = 1.0
	var length := size[ax]
	if length < 0.4:
		return
	# The side it was pushed to: the blow's direction square to the member, or any side if it came along it.
	var push := vel - u * vel.dot(u)
	if push.length() < 0.5:
		push = u.cross(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))).normalized()
	var pn := push.normalized()
	var hinge := u.cross(pn).normalized()
	var t := rng.randf_range(0.3, 0.7)
	if gave is Vector3:
		t = clampf(0.5 + (gave as Vector3).dot(u) / length + rng.randf_range(-0.04, 0.04), KINK_END, 1.0 - KINK_END)
	last_kink_t = t
	var kink := pos + u * (t - 0.5) * length
	var a_len := t * length
	var b_len := (1.0 - t) * length
	# The cross-section, measured across the push and along the hinge.
	var c1 := maxf(absf(pn.x) * size.x + absf(pn.y) * size.y + absf(pn.z) * size.z, 0.04)
	var c2 := maxf(absf(hinge.x) * size.x + absf(hinge.y) * size.y + absf(hinge.z) * size.z, 0.04)
	var dens: float = Structure.MATERIALS[mat].density
	var key := "%s:bar" % mat
	if debris > 1.0 and rng.randf() < 0.35:
		# Torn in two: each part straight, thrown its own way.
		for side in [-1.0, 1.0]:
			var l: float = a_len if side < 0 else b_len
			var mid: Vector3 = kink + u * side * l * 0.5
			var seg := [Transform3D(Basis(u, pn, hinge), Vector3.ZERO), Vector3(l, c1, c2)]
			_spawn_member(key, mat, [seg], mid, clampf(dens * l * c1 * c2 * 0.35, 0.1, 6.0), vel + u * side * 1.5)
		spawned_this_step += 2
	else:
		var bend := clampf(rng.randf_range(0.3, 0.75) * debris, 0.2, 1.3)
		var segs: Array = []
		for side in [-1.0, 1.0]:
			var l: float = a_len if side < 0 else b_len
			var d: Vector3 = (u * side * cos(bend * 0.5) - pn * sin(bend * 0.5)).normalized()
			var basis := Basis(d, hinge.cross(d), hinge)
			segs.append([Transform3D(basis, d * l * 0.5), Vector3(l, c1, c2)])
		# Hollow sections and I-beams weigh about a third of a solid bar their size.
		_spawn_member(key, mat, segs, kink, clampf(dens * length * c1 * c2 * 0.35, 0.1, 6.0), vel)
		spawned_this_step += 1
	if debris >= 1.0:
		for p in rng.randi_range(0, 2):
			var at := kink + Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.2, 0.2), rng.randf_range(-0.2, 0.2))
			var stretch := Vector3(1.0, 0.2, 0.8)
			var f := _spawn("%s:p0" % mat, [[_shape(0, 0.15, stretch), Transform3D.IDENTITY]], Transform3D(Basis.IDENTITY, at), at, 0.02, 0.15, stretch, vel, 0.2, true, false)
			if not f.is_empty():
				f["plate"] = true


## Where along its length (0 to 1, from its low end) the last steel member bent (for the tests).
var last_kink_t := 0.5

## The bars of a broken concrete piece: one bent bar lying loose for a sizeable piece, sometimes two, as long as the
## piece allows, kinked where the concrete broke off it.
func _loose_bars(pos: Vector3, size: Vector3, vel: Vector3, debris: float) -> void:
	if size.x * size.y * size.z < 0.3 or debris < 1.0:
		return
	var longest := maxf(size.x, maxf(size.y, size.z))
	for n in (2 if rng.randf() < 0.3 else 1):
		var length := clampf(longest * rng.randf_range(0.5, 0.8), 0.4, 2.0)
		var t := rng.randf_range(0.3, 0.7)
		var bend := rng.randf_range(0.5, 1.4)
		var u := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)).normalized()
		var pn := u.cross(Vector3.UP).normalized()
		var hinge := u.cross(pn).normalized()
		var segs: Array = []
		for side in [-1.0, 1.0]:
			var l: float = length * (t if side < 0 else 1.0 - t)
			var d: Vector3 = (u * side * cos(bend * 0.5) - pn * sin(bend * 0.5)).normalized()
			segs.append([Transform3D(Basis(d, hinge.cross(d), hinge), d * l * 0.5), Vector3(l, REBAR_R * 2.0, REBAR_R * 2.0)])
		var at := pos + Vector3(rng.randf_range(-0.3, 0.3) * size.x, rng.randf_range(-0.3, 0.3) * size.y, rng.randf_range(-0.3, 0.3) * size.z)
		var f := _spawn_member("rebar:bar", "", segs, at, 0.03, vel)
		if not f.is_empty():
			f["rod"] = true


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
		var f := _spawn("%s:%d" % [mat, k], tb.shapes, Transform3D(basis, at), custom, heft, 1.0, Vector3.ONE, vel, rng.randf_range(0.12, 0.35), true)
		if not f.is_empty():
			f["bricks"] = {"along": along, "course": c0, "start": h0, "rows": tb.rows}
			made += 1


## One chunk: takes a free slot in the multimesh `key` (retiring the oldest chunk if the pool is full),
## makes its body from `shapes` ([shape RID, local transform]) at `xform`, throws it off with about `vel`, and draws
## it with the texture laid as if it still stood at `custom`. `damage` is how cracked its faces look; `ccd` turns on
## continuous collision for chunks small enough to pass through a floor in one step. Returns the chunk's entry, or an
## empty one if no slot could be had. `hits`: whether it reports what it strikes (crumbs and shards are too light to).
func _spawn(key: String, shapes: Array, xform: Transform3D, custom: Vector3, heft: float, s: float, stretch: Vector3, vel: Vector3, damage: float, ccd: bool, hits := true) -> Dictionary:
	var got := _take_slots(key, 1)
	if got.is_empty():
		return {}
	var slot := got[0]
	var b := _body(shapes, xform, heft, ccd)
	var v0 := _throw(b, vel)
	var mm: MultiMesh = mms[key]
	var shade := rng.randf_range(0.8, 1.0)
	# Broken surfaces: cracked and spalled (the piece shader draws damage from the colour's alpha).
	mm.set_instance_color(slot, Color(shade, shade, shade, 1.0 - damage))
	# -1 in w marks a loose chunk, so the shader draws its cut faces as the material's broken inside (break_style).
	mm.set_instance_custom_data(slot, Color(custom.x, custom.y, custom.z, -1.0))
	var f := {"body": b, "key": key, "slot": slot, "scale": s, "stretch": stretch, "hitting": hits, "mass": heft, "calm": 0.0, "still": false, "age": 0.0, "drawn": false, "custom": custom}
	if not hits:
		PhysicsServer3D.body_set_max_contacts_reported(b, 0)
	live.append(f)
	awake_list.append(f)
	stats.spawned += 1
	if v0.length() > FLING_SPEED and hits:
		flung.emit(f, key.get_slice(":", 0))
	return f


## A bent or straight member (steel, aluminium, a loose bar): one body of a box per arm, `segs` being [local
## transform, size] each, the body at `at` square to the world. Each arm is drawn as one instance of the unit box in
## `key`'s multimesh. Its entry's stretch is the box round it, for the checks that it isn't left hanging.
func _spawn_member(key: String, mat: String, segs: Array, at: Vector3, heft: float, vel: Vector3) -> Dictionary:
	var got := _take_slots(key, segs.size())
	if got.is_empty():
		return {}
	var shapes: Array = []
	var bound := AABB()
	for n in segs.size():
		var lt: Transform3D = segs[n][0]
		var sz: Vector3 = segs[n][1]
		shapes.append([_box(sz * 0.5), lt])
		var corners := AABB(-sz * 0.5, sz)
		var wb: AABB = lt * corners
		bound = wb if n == 0 else bound.merge(wb)
	var b := _body(shapes, Transform3D(Basis.IDENTITY, at), heft, true)
	var v0 := _throw(b, vel * 0.7)
	var mm: MultiMesh = mms[key]
	var draw: Array = []
	for n in segs.size():
		mm.set_instance_color(got[n], Color(1, 1, 1, 0.75))
		mm.set_instance_custom_data(got[n], Color(at.x, at.y, at.z, 0.0))
		draw.append([got[n], segs[n][0], segs[n][1]])
	var f := {"body": b, "key": key, "slot": got[0], "segs": draw, "scale": 1.0, "stretch": bound.size, "hitting": mat != "", "mass": heft, "calm": 0.0, "still": false, "age": 0.0, "drawn": false, "custom": at}
	if mat == "":
		PhysicsServer3D.body_set_max_contacts_reported(b, 0)
	live.append(f)
	awake_list.append(f)
	stats.spawned += 1
	if v0.length() > FLING_SPEED and mat != "":
		flung.emit(f, mat)
	return f


## `count` free instances of `key`'s multimesh, retiring the oldest chunks to make room; empty if there aren't enough.
func _take_slots(key: String, count: int) -> PackedInt32Array:
	var slots: PackedInt32Array = free_slots[key]
	var tries := 0
	while (slots.size() < count or live.size() >= MAX_ALIVE) and tries < 8 and not live.is_empty():
		_retire_oldest()
		slots = free_slots[key]
		tries += 1
	if slots.size() < count:
		return PackedInt32Array()
	var got := slots.slice(slots.size() - count)
	slots.resize(slots.size() - count)
	free_slots[key] = slots
	return got


## A box shape of these half extents (to the centimetre, at least 2 cm), made once.
func _box(half: Vector3) -> RID:
	var h := Vector3(maxf(snappedf(half.x, 0.01), 0.02), maxf(snappedf(half.y, 0.01), 0.02), maxf(snappedf(half.z, 0.01), 0.02))
	var key := "box:%s" % h
	if shape_cache.has(key):
		return shape_cache[key]
	var rid := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(rid, h * 0.97)
	shape_cache[key] = rid
	return rid


func _body(shapes: Array, xform: Transform3D, heft: float, ccd: bool) -> RID:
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
	return b


## Throws a new body off with about `vel`, spinning; returns the speed it was given.
func _throw(b: RID, vel: Vector3) -> Vector3:
	var v0 := vel * rng.randf_range(0.4, 1.0) + Vector3(rng.randf_range(-2, 2), rng.randf_range(0, 3), rng.randf_range(-2, 2))
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, v0)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), rng.randf_range(-6, 6)))
	return v0


## A chunk thrown fast (by a charge, mostly): the effects may draw a streak of dust behind it.
signal flung(f: Dictionary, mat: String)
const FLING_SPEED := 9.0


func _retire_oldest() -> void:
	if live.is_empty():
		return
	# Stubs (the whole parts of a locally broken piece) are big and in plain view: the oldest small chunk goes first.
	for n in mini(live.size(), 64):
		if not live[n].has("stub"):
			var f: Dictionary = live[n]
			live.remove_at(n)
			_retire(f, false)
			return
	_retire(live.pop_front(), false)


## Takes a chunk away: its body goes and its drawing is parked out of sight (and it comes off live, unless the caller
## has already taken it off).
func _retire(f: Dictionary, on_live := true) -> void:
	if not f.body.is_valid():
		return
	if on_live:
		live.erase(f)
	# Something big enough to lie on, taken away while still: what lay on it has lost what it lay on (as when a piece
	# goes). Small chunks and crumbs hold nothing up worth waking.
	var sz: Vector3 = (f.stretch as Vector3) * (roundi(f.scale * 20) / 20.0)
	if f.still and pw and is_instance_valid(pw) and maxf(sz.x, sz.z) > 0.25:
		var at: Vector3 = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM).origin
		var e := maxf(sz.x, maxf(sz.y, sz.z))
		pw._lost_boxes.append(AABB(at - Vector3(e * 0.5 + 0.15, 0.0, e * 0.5 + 0.15), Vector3(e + 0.3, e * 0.5 + 0.6, e + 0.3)))
	_unlist(f)
	PhysicsServer3D.free_rid(f.body)
	f.still = true
	f.body = RID()
	var mm: MultiMesh = mms[f.key]
	var parked := Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0))
	var slots: PackedInt32Array = free_slots[f.key]
	if f.has("segs"):
		for sg in f.segs:
			mm.set_instance_transform(sg[0], parked)
			slots.append(sg[0])
	else:
		mm.set_instance_transform(f.slot, parked)
		slots.append(f.slot)
	if rebar_mms.has(f.key):
		rebar_mms[f.key].set_instance_transform(f.slot, parked)
	free_slots[f.key] = slots
	if f.has("deco"):
		for d in f.deco:
			_drop_deco(d[0])
		f.erase("deco")


func _physics_process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_phys(dt)
	Perf.add("chunks.phys", Time.get_ticks_usec() - t0)


func _frame_phys(dt: float) -> void:
	if Engine.get_physics_frames() % HELD_EVERY == 0:
		_check_held()
	if not local_queue.is_empty():
		var step := Engine.get_physics_frames()
		if step != spawned_step:
			spawned_step = step
			spawned_this_step = 0
			glass_this_step = 0
			local_this_step = 0
			made_this_step = 0
		while not local_queue.is_empty() and made_this_step < LOCAL_NOW:
			made_this_step += 1
			_make_local(local_queue.pop_front())
	if not _audit.is_empty():
		_run_audit()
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
		var t := st.transform
		# Wedged: a small chunk caught in the ground or between still things can report a fall it never makes (the
		# engine stops it every step). Barely moved since the last look while going fast counts as at rest.
		var moved: float = t.origin.distance_to(f.get("last_at", t.origin + Vector3.ONE))
		f["last_at"] = t.origin
		if st.sleeping or speed + st.angular_velocity.length() * 0.2 < SETTLE_SPEED or (speed > 4.0 and moved < 0.01 and f.age > 1.5):
			f.calm += step
		else:
			f.calm = 0.0
		if t.origin.y < -10:
			f.calm = 99.0
		# Settle and harden, as the pieces do: a chunk lying still becomes a still body and costs nothing more.
		if f.has("stub") and f.calm > SETTLE_TIME and _crush_under(f, t):
			f.calm = 0.0
			continue
		if f.calm > SETTLE_TIME or f.age > MAX_AGE:
			PhysicsServer3D.body_set_mode(f.body, PhysicsServer3D.BODY_MODE_STATIC)
			PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM, t)
			f.still = true
			_just_still.append(f)
			_list_still(f, t.origin)
	awake_list = keep
	var awake := 0
	for f in awake_list:
		if not f.still:
			awake += 1
	stats.awake = awake


var _step := -1

func _process(_dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_draw(_dt)
	Perf.add("chunks.draw", Time.get_ticks_usec() - t0)


func _frame_draw(_dt: float) -> void:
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
		_place(f, (f.prev as Transform3D).interpolate_with(f.cur, frac))
	# Chunks that went still since the last frame are drawn once more where they came to rest.
	for f in _just_still:
		_draw_one(f)
	_just_still.clear()


var _just_still: Array = []

func _draw_one(f: Dictionary) -> void:
	if not f.body.is_valid():
		return
	_place(f, PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM))


## Draws a chunk where its body is (`t`): one instance scaled to its shape, or one unit box per arm of a member.
func _place(f: Dictionary, t: Transform3D) -> void:
	var mm: MultiMesh = mms[f.key]
	if f.has("segs"):
		for sg in f.segs:
			var lt: Transform3D = t * (sg[1] as Transform3D)
			mm.set_instance_transform(sg[0], Transform3D(lt.basis.scaled_local(sg[2]), lt.origin))
		return
	var q: float = roundi(f.scale * 20) / 20.0
	mm.set_instance_transform(f.slot, Transform3D(t.basis.scaled_local(f.stretch * q), t.origin))
	if f.has("deco"):
		for d in f.deco:
			if is_instance_valid(d[0]):
				(d[0] as MeshInstance3D).transform = t * (d[1] as Transform3D)
	if rebar_mms.has(f.key):
		rebar_mms[f.key].set_instance_transform(f.slot, Transform3D(t.basis.scaled_local(Vector3.ONE * q), t.origin))


## Still chunks are looked up in a coarse grid of where they came to rest, so that when what one lies on goes it can
## be woken (wake_boxes): a still body stays where it is whatever happens round it, and would hang in the air.
const CELL := 2.0
var grid := {}                    # Vector2i -> Array of still chunks


## And each chunk that goes still is looked at a few times over the next two seconds, in case what it came to rest on
## was itself still moving (see Support).
var _audit: Array = []            # [chunk, step due, looks left]


func _run_audit() -> void:
	var now := Engine.get_physics_frames()
	var space := get_world_3d().direct_space_state
	var n := 0
	var later: Array = []
	while not _audit.is_empty() and n < 16:
		var e: Array = _audit[0]
		if e[1] > now:
			break
		_audit.pop_front()
		var f: Dictionary = e[0]
		if not f.still or not f.body.is_valid():
			continue
		n += 1
		var s: float = roundi(f.scale * 20) / 20.0
		var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		# A hull fills about 0.6 of the box round it; a stub is the whole box.
		if Support.hangs(space, t, f.stretch * s * f.get("fill", 0.6), [f.body]):
			f.audit_woken = f.get("audit_woken", 0) + 1
			_wake_chunk(f)
		elif e[2] > 1:
			later.append([f, now + 20, e[2] - 1])
		elif PieceWorld._audit_more(e, space, t, f.stretch * s * f.get("fill", 0.6), [f.body]):
			# Lying on something still moving: looked at for as long as it moves (as PieceWorld does for rubble).
			later.append([f, now + 20, 1, e[3] - 1 if e.size() > 3 else PieceWorld.AUDIT_RIDE])
	_audit.append_array(later)


func _wake_chunk(f: Dictionary) -> void:
	_unlist(f)
	PhysicsServer3D.body_set_mode(f.body, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_SLEEPING, false)
	# A nudge down, so it starts to fall at once rather than resting a moment where it was and settling again in the
	# air.
	PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3(0, -0.6, 0))
	f.still = false
	f.calm = 0.0
	f.age = MAX_AGE - 4.0
	f.erase("cur")
	awake_list.append(f)
	# A stub is big enough for rubble to lie on: what hardened on it has lost what it lay on (PieceWorld wakes it and
	# tells the chunks and the insides, as when a piece goes).
	if f.has("stub") and pw and is_instance_valid(pw):
		var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var sz: Vector3 = Basis(t.basis.x.abs(), t.basis.y.abs(), t.basis.z.abs()) * (f.stretch as Vector3)
		var half := Vector3(sz.x * 0.5 + 0.15, 0.0, sz.z * 0.5 + 0.15)
		pw._lost_boxes.append(AABB(Vector3(t.origin.x - half.x, t.origin.y, t.origin.z - half.z), Vector3(half.x * 2, sz.y * 0.5 + 0.6, half.z * 2)))


func _list_still(f: Dictionary, at: Vector3) -> void:
	# Looked at each time it comes to rest, unless the looks have woken it twice already (as PieceWorld does).
	if f.get("audit_woken", 0) < 2:
		_audit.append([f, Engine.get_physics_frames() + 20, 3])
	var c := Vector2i(floori(at.x / CELL), floori(at.z / CELL))
	if not grid.has(c):
		grid[c] = []
	grid[c].append(f)
	f.cell = c
	f.at = at


func _unlist(f: Dictionary) -> void:
	var c = f.get("cell")
	if c != null and grid.has(c):
		(grid[c] as Array).erase(f)
	f.cell = null


## What these places lay on has gone (PieceWorld.support_gone): the still chunks inside the boxes fall again.
func wake_boxes(boxes: Array) -> void:
	for box in boxes:
		var a: AABB = box
		var lo := Vector2i(floori(a.position.x / CELL), floori(a.position.z / CELL))
		var hi := Vector2i(floori(a.end.x / CELL), floori(a.end.z / CELL))
		for x in range(lo.x, hi.x + 1):
			for z in range(lo.y, hi.y + 1):
				var c := Vector2i(x, z)
				if not grid.has(c):
					continue
				for f in (grid[c] as Array).duplicate():
					if f.still and f.body.is_valid() and a.has_point(f.at):
						_wake_chunk(f)


## A blast wakes the still chunks near it so they are thrown again.
func blast(at: Vector3, power := 1.0) -> void:
	for f in live:
		var t: Transform3D = PhysicsServer3D.body_get_state(f.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var d := t.origin.distance_to(at)
		if d < 5.0 * power:
			if f.still:
				_unlist(f)
				PhysicsServer3D.body_set_mode(f.body, PhysicsServer3D.BODY_MODE_RIGID)
				f.still = false
				f.calm = 0.0
				f.age = 0.0
				f.erase("cur")
				awake_list.append(f)
			var dir := (t.origin - at).normalized() + Vector3(0, 0.4, 0)
			PhysicsServer3D.body_set_state(f.body, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, dir * (12.0 * (1.0 - d / (5.0 * power))))


## The map built again: every chunk goes, its body freed and its drawing parked, and every instance is free again.
func clear() -> void:
	for f in live:
		_retire(f, false)
	live.clear()
	awake_list.clear()
	_just_still.clear()
	for d in decos.duplicate():
		_drop_deco(d)
	decos.clear()
	local_queue.clear()
	held_stubs.clear()


func _exit_tree() -> void:
	for f in live:
		PhysicsServer3D.free_rid(f.body)
	for r in shape_cache.values():
		PhysicsServer3D.free_rid(r)
	for t in bricks:
		for sh in t.shapes:
			PhysicsServer3D.free_rid(sh[0])
