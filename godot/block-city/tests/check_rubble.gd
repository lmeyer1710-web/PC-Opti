extends SceneTree
## Checks where the hotel's rubble ends up: after the scripted demolition (its five front and three middle ground
## columns cut) and 12 s of physics, most of the mass that came down must lie in a compact heap in and just around
## the building's footprint, the way a building that falls into itself leaves its rubble, rather than spread across
## the square. Prints the share of fallen mass within the footprint grown by MARGIN, and how far out the furthest
## pieces went. Exits with an error code if the share is below MIN_SHARE.

const FRAMES := 720            # physics steps: 12 s
const MARGIN := 3.0            # m the footprint is grown by
## The least share of the fallen mass that must lie within the grown footprint. The physics varies a little from run to
## run: before landed rubble was made to keep to a heap, 69% to 86% of it did; since then 94% to 97%. This leaves a
## margin below that.
const MIN_SHARE := 0.88

var f := 0
var holder: Node3D
var world: World
var pw: PieceWorld
var hotel := -1
var foot := Rect2()
var start := 0


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _process(_d: float) -> bool:
	f += 1
	if f == 2:
		pw = PieceWorld.new()
		holder.add_child(pw)
		pw.build(world, Buildings.layout(1))
		for k in pw.structures.size():
			if pw.structures[k].name == "hotel":
				hotel = k
		if hotel < 0:
			push_error("no hotel in the classic block")
			quit(1)
			return true
		# The footprint: the ground plan of everything the hotel was built with, before anything moved.
		var first: int = pw.ranges[hotel][0]
		var p0: Structure.Piece = pw.pieces[first]
		foot = Rect2(p0.pos.x, p0.pos.z, 0, 0)
		for i in range(first, first + pw.ranges[hotel][1]):
			var p: Structure.Piece = pw.pieces[i]
			foot = foot.merge(Rect2(p.pos.x - p.size.x / 2, p.pos.z - p.size.z / 2, p.size.x, p.size.z))
		# The scripted demolition (main.gd script_hotel): the front columns and the middle ones, each charge on the
		# column's outer face.
		var H: Vector2 = Buildings.SITES.hotel
		var cols := pw.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 5)
		cols += pw.ground_columns("hotel", func(p): return absf(p.pos.z - H.y) < 1 and absf(p.pos.x - H.x) < 5, 3)
		for i in cols:
			var p: Structure.Piece = pw.pieces[i]
			var out := 1.0 if p.pos.z > H.y else -1.0
			pw.blast(Vector3(p.pos.x, p.pos.y, p.pos.z + out * (p.size.z / 2 + 0.3)))
		start = Engine.get_physics_frames()
		return false
	if f < 3 or Engine.get_physics_frames() - start < FRAMES:
		return false
	var grown := foot.grow(MARGIN)
	var total := 0.0
	var inside := 0.0
	var count := 0
	var dists: Array = []
	var first: int = pw.ranges[hotel][0]
	for i in range(first, first + pw.ranges[hotel][1]):
		if not pw.alive[i]:
			continue
		if not (pw.moving[i] or pw.hardened[i] or pw.cluster_of[i] >= 0):
			continue
		var at := pw.transform_of(i).origin
		var m: float = pw.pieces[i].mass
		total += m
		count += 1
		var flat := Vector2(at.x, at.z)
		if grown.has_point(flat):
			inside += m
		# How far beyond the footprint's edge it lies (0 inside the footprint).
		var dx := maxf(maxf(foot.position.x - flat.x, flat.x - foot.end.x), 0.0)
		var dz := maxf(maxf(foot.position.y - flat.y, flat.y - foot.end.y), 0.0)
		dists.append(Vector2(dx, dz).length())
	if count == 0:
		push_error("nothing of the hotel came down")
		quit(1)
		return true
	dists.sort()
	var share := inside / total
	var p95: float = dists[mini(int(dists.size() * 0.95), dists.size() - 1)]
	var p99: float = dists[mini(int(dists.size() * 0.99), dists.size() - 1)]
	print("hotel footprint %.1f x %.1f m; fallen pieces after %d s: %d (%.0f t), broken up %d, still awake %d" % [foot.size.x, foot.size.y, FRAMES / 60, count, total, pw.stats.destroyed, pw.awake_count()])
	print("share of fallen mass within %.0f m of the footprint: %.1f%%" % [MARGIN, share * 100.0])
	print("distance beyond the footprint: 95%% within %.1f m, 99%% within %.1f m, furthest %.1f m" % [p95, p99, dists[-1]])
	var bad := share < MIN_SHARE
	if bad:
		push_error("the hotel's rubble spread too far: %.1f%% of the fallen mass within %.0f m of the footprint, want %.0f%%" % [share * 100.0, MARGIN, MIN_SHARE * 100.0])
	quit(1 if bad else 0)
	return true
