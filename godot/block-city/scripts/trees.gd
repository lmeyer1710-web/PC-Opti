class_name Trees
extends RefCounted
## Street trees, grown from a seed: a trunk that leans and tapers, limbs that fork into smaller branches, and leaves in
## clumps at the ends of the branches. Built once as a few shapes (two species, three of each), then every tree on
## the verges is one of them, turned, scaled and tinted, in one MultiMesh per shape and part, so 46 trees cost a
## handful of draw calls.
##
## The leaves are cards (flat squares) with leaf shapes cut out of them in the shader (tree_leaves.gdshader), facing
## every way round the clump, so the crown has a ragged edge, gaps the sky shows through and dappled shade under it.
## Their shading normals point out from the middle of the crown, so a crown lights as one rounded mass (bright on the
## sun's side, dark under) instead of as a scatter of flat cards, and the sun shows through them from behind.
##
## Trees are scenery: they don't take part in the physics. Each has a thin static trunk so rubble lands against it
## instead of passing through.

## The two kinds: a broad, round crown on a mottled trunk (like a plane tree), and a taller, narrower crown with
## upswept limbs (like a lime).
const KINDS := {
	"broad": {"height": [7.0, 9.5], "girth": 0.2, "limbs": [5, 7], "limb_start": 0.42, "limb_len": [2.6, 3.6],
		"limb_up": 0.55, "fork": 2, "clump": 1.3, "leaf": [0.95, 0.12], "cards": 9, "crown_squash": 0.8},
	"narrow": {"height": [8.0, 11.0], "girth": 0.17, "limbs": [6, 9], "limb_start": 0.32, "limb_len": [1.8, 2.8],
		"limb_up": 1.2, "fork": 1, "clump": 1.1, "leaf": [0.8, 0.1], "cards": 12, "crown_squash": 1.25},
}
const VARIANTS := 3

var shapes: Array = []    # [{kind, trunk: ArrayMesh, leaves: ArrayMesh, height, crown: Vector3 (centre), radius}]


func _init(seed := 9071) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for kind in KINDS.keys():
		for v in VARIANTS:
			shapes.append(_grow(kind, rng))


# ------------------------------------------------------------------ growing one tree
var _wood: SurfaceTool
var _leaf: SurfaceTool
var _tips: Array = []     # [position, size] where leaf clumps go


func _grow(kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var k: Dictionary = KINDS[kind]
	_wood = SurfaceTool.new()
	_wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	_leaf = SurfaceTool.new()
	_leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tips.clear()
	var h := rng.randf_range(k.height[0], k.height[1])
	var lean := Vector3(rng.randf_range(-0.12, 0.12), 1.0, rng.randf_range(-0.12, 0.12)).normalized()
	var r0: float = k.girth * rng.randf_range(0.9, 1.15)
	# The trunk: from a little below the ground (so it never shows a gap where the verge is raised) up most of the
	# height, bending a little as it goes.
	var trunk_top := _branch(Vector3(0, -0.15, 0), lean, h * 0.78, r0, r0 * 0.45, 8, 8, rng, 0.06)
	# Limbs from the upper part of the trunk, spread round it, each forking into smaller branches.
	var limbs := rng.randi_range(k.limbs[0], k.limbs[1])
	var turn := rng.randf() * TAU
	for n in limbs:
		var t: float = lerpf(k.limb_start, 0.98, float(n) / maxf(1.0, limbs - 1.0)) + rng.randf_range(-0.03, 0.03)
		var at: Vector3 = trunk_top.points[int(t * (trunk_top.points.size() - 1))]
		turn += TAU * 0.382 + rng.randf_range(-0.3, 0.3)    # the golden angle, so limbs never stack above each other
		var out := Vector3(cos(turn), 0, sin(turn))
		var up: float = k.limb_up * rng.randf_range(0.7, 1.3) * (0.6 + t * 0.6)
		var dir := (out + Vector3.UP * up).normalized()
		var len: float = rng.randf_range(k.limb_len[0], k.limb_len[1]) * (1.15 - t * 0.35)
		var rr: float = r0 * lerpf(0.6, 0.35, t)
		_limb(at, dir, len, rr, int(k.fork), rng, k)
	# One clump on the top of the trunk too.
	_tips.append([trunk_top.points[-1] + Vector3.UP * 0.3, k.clump * 1.2])
	# The crown: where the clumps are, for the leaves' rounded shading.
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for t in _tips:
		lo = lo.min(t[0])
		hi = hi.max(t[0])
	var centre := (lo + hi) * 0.5
	centre.y = lerpf(lo.y, hi.y, 0.45)
	var radius := maxf((hi - lo).length() * 0.5, 1.0)
	for t in _tips:
		_clump(t[0], t[1], centre, radius, k, rng)
	_wood.generate_tangents()
	var trunk := _wood.commit()
	var leaves := _leaf.commit()
	return {"kind": kind, "trunk": trunk, "leaves": leaves, "height": hi.y + k.clump, "crown": centre,
		"radius": radius, "girth": r0}


## A limb and its branches: it bends towards the light as it goes, and forks `fork` times, each fork thinner and
## shorter, the last ones ending in clumps of leaves.
func _limb(at: Vector3, dir: Vector3, len: float, r: float, fork: int, rng: RandomNumberGenerator, k: Dictionary) -> void:
	# Thin branches get fewer sides and rings: they are a few pixels wide on screen, and most of a tree's triangles
	# would otherwise go on twigs.
	var segs := 5 if r > 0.06 else (3 if r > 0.03 else 2)
	var sides := 5 if r > 0.05 else (4 if r > 0.025 else 3)
	var b := _branch(at - dir * r, dir, len, r, r * 0.55, segs, sides, rng, 0.14)
	var pts: Array = b.points
	if fork <= 0 or r < 0.025:
		_tips.append([pts[-1], k.clump * rng.randf_range(0.8, 1.15)])
		# A smaller clump part way along, so the crown fills in towards the trunk.
		_tips.append([pts[pts.size() / 2] + Vector3.UP * 0.2, k.clump * rng.randf_range(0.55, 0.8)])
		return
	var kids := 2 if rng.randf() < 0.7 else 3
	for n in kids:
		var from: Vector3 = pts[clampi(int(lerpf(0.45, 1.0, float(n + 1) / kids) * (pts.size() - 1)), 1, pts.size() - 1)]
		var side := dir.cross(Vector3.UP).normalized()
		if side.length() < 0.1:
			side = Vector3.RIGHT
		var spin := rng.randf() * TAU
		var off := side.rotated(dir, spin)
		var d2 := (dir * 1.0 + off * rng.randf_range(0.5, 0.9) + Vector3.UP * 0.25).normalized()
		_limb(from, d2, len * rng.randf_range(0.5, 0.7), r * 0.6, fork - 1, rng, k)
	_tips.append([pts[-1], k.clump * rng.randf_range(0.7, 1.0)])


## One length of wood: a tube of `sides` sides through `segs` rings, tapering from r0 to r1, wandering a little
## (wobble) and curling up towards the light. Returns the points along its middle.
func _branch(at: Vector3, dir: Vector3, len: float, r0: float, r1: float, segs: int, sides: int,
		rng: RandomNumberGenerator, wobble: float) -> Dictionary:
	var points: Array = []
	var p := at
	var d := dir.normalized()
	var rings: Array = []
	# A frame that turns with the tube, so its faces don't twist.
	var side := d.cross(Vector3.FORWARD if absf(d.y) > 0.9 else Vector3.UP).normalized()
	var v := 0.0
	for s in segs + 1:
		var t := float(s) / segs
		var r := lerpf(r0, r1, pow(t, 0.8))
		# A flare where the trunk meets the ground.
		if s == 0 and wobble < 0.1:
			r *= 1.35
		points.append(p)
		var fwd := d.cross(side).normalized()
		var ring: Array = []
		for a in sides + 1:
			var ang := TAU * a / sides
			var n := (side * cos(ang) + fwd * sin(ang)).normalized()
			ring.append([p + n * r, n, Vector2(float(a) / sides * maxf(1.0, r * TAU / 0.6), v)])
		rings.append(ring)
		var step := len / segs
		v += step / 0.6
		var nd := (d + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.6), rng.randf_range(-1, 1)) * wobble).normalized()
		side = (side - nd * side.dot(nd)).normalized()
		d = nd
		p += d * step
	for s in segs:
		var a: Array = rings[s]
		var b: Array = rings[s + 1]
		for q in sides:
			for t in [[a[q], b[q], b[q + 1]], [a[q], b[q + 1], a[q + 1]]]:
				MeshUtil.tri(_wood, t.map(func(e): return e[0]), t.map(func(e): return e[1]), t.map(func(e): return e[2]))
	return {"points": points}


## A clump of leaves round a point: cards of different sizes facing every way, their shading normals pointing out
## from the crown's middle. COLOR carries how deep in the crown each corner is (dark inside, light at the edge), and
## UV2 a random number per card for the shader's leaf pattern and colour.
func _clump(at: Vector3, size: float, centre: Vector3, radius: float, k: Dictionary, rng: RandomNumberGenerator) -> void:
	var n: int = k.cards
	for c in n:
		var off := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.7, 0.8), rng.randf_range(-1, 1)) * size * 0.75
		off.y *= k.crown_squash
		var p := at + off
		var w: float = k.leaf[0] * size * rng.randf_range(0.75, 1.3)
		# Mostly facing out from the clump and a bit upwards, with some at random, as leaves turn to the light.
		var face := (off.normalized() + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 1.0), rng.randf_range(-1, 1)) * 0.8).normalized()
		var a := face.cross(Vector3.UP if absf(face.y) < 0.95 else Vector3.RIGHT).normalized().rotated(face, rng.randf() * TAU)
		var b := face.cross(a).normalized()
		var seed := rng.randf()
		var corners := [[-1, -1], [1, -1], [1, 1], [-1, 1]]
		var verts: Array = []
		for cr in corners:
			var q: Vector3 = p + (a * cr[0] + b * cr[1]) * w * 0.5
			var out := q - centre
			out.y /= k.crown_squash
			var depth := clampf(out.length() / radius, 0.0, 1.2)
			var nrm := (out.normalized() * 0.8 + face * 0.2).normalized()
			verts.append([q, nrm, Vector2((cr[0] + 1) * 0.5, (cr[1] + 1) * 0.5), depth])
		# Both faces of a card are drawn (the shader turns culling off), so its winding doesn't matter.
		for i in [0, 1, 2, 0, 2, 3]:
			var e: Array = verts[i]
			_leaf.set_normal(e[1])
			_leaf.set_uv(e[2])
			_leaf.set_uv2(Vector2(seed, e[3]))
			_leaf.add_vertex(e[0])


# ------------------------------------------------------------------ planting
## Puts the trees in: `spots` is [[position, kind index hint, scale, yaw]]. Returns the nodes to add.
func plant(spots: Array, bark: Material, leaves: Material) -> Array:
	var by_shape := {}
	for s in spots:
		var shape: int = s[1] % shapes.size()
		if not by_shape.has(shape):
			by_shape[shape] = []
		by_shape[shape].append(s)
	var nodes: Array = []
	for shape in by_shape.keys():
		var list: Array = by_shape[shape]
		for part in ["trunk", "leaves"]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.use_custom_data = true
			mm.mesh = shapes[shape][part]
			mm.instance_count = list.size()
			for i in list.size():
				var e: Array = list[i]
				var sc: float = e[2]
				mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, e[3]).scaled(Vector3.ONE * sc), e[0]))
				# Per tree: a slight change of green (and a touch of autumn on a few), and its own phase in the wind.
				var tint: float = fposmod(e[0].x * 0.137 + e[0].z * 0.291, 1.0)
				mm.set_instance_color(i, Color.WHITE)
				mm.set_instance_custom_data(i, Color(e[0].x, e[0].y, e[0].z, tint))
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = bark if part == "trunk" else leaves
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			# The crown sways in the wind; give it room so it isn't culled at the edge of the screen.
			mi.extra_cull_margin = 1.0
			nodes.append(mi)
	return nodes
