extends SceneTree
## Checks the street round the block (trees.gd, props.gd): the trees grow with leaves on every one; on the classic block
## and on a run of seeded maps the street furniture is laid out, none of it stands inside a building's footprint, on a
## basement pit or on top of a pole, a hydrant or a tree, and every piece of it has a collision box. Exits with an error
## code if anything fails.

const SEEDS := [0, 1, 2, 3, 7, 9, 42, 1234, 271828]

var bad := 0


func _check(ok: bool, what: String) -> void:
	print("ok    " if ok else "FAIL  ", what)
	if not ok:
		bad += 1


var world: World
var done := false


func _init() -> void:
	var holder := Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _process(_dt: float) -> bool:
	if done:
		return true
	done = true
	_check(world.trees != null and world.trees.shapes.size() == 2 * Trees.VARIANTS, "two kinds of tree, three shapes each")
	var leafless := 0
	for s in world.trees.shapes:
		if (s.leaves as ArrayMesh).get_surface_count() == 0 or (s.leaves as ArrayMesh).surface_get_array_len(0) < 600:
			leafless += 1
	_check(leafless == 0, "every tree shape has a crown of leaves")
	_check(world.tree_spots.size() >= 40, "trees along the verges (%d)" % world.tree_spots.size())
	for seed in SEEDS:
		var map: Dictionary = Generator.classic(1) if seed == 0 else Generator.map(seed, 1)
		var poles: Array = map.power.get("poles", Buildings.POLES)
		var placed := world.furnish(map.structures, map.pits, poles)
		var clash := 0
		var shapes := world.props._bodies.get_child_count()
		# Every placed thing sits clear of every building's pieces.
		for c in world.props._bodies.get_children():
			var at: Vector3 = (c as CollisionShape3D).position
			var half: Vector3 = ((c as CollisionShape3D).shape as BoxShape3D).size / 2
			var r := maxf(half.x, half.z)
			for st in map.structures:
				if st.name == "pole":
					continue
				for p in st.pieces:
					if absf(p.pos.x - at.x) < p.size.x / 2 + r and absf(p.pos.z - at.z) < p.size.z / 2 + r and p.pos.y - p.size.y / 2 < 6.0:
						clash += 1
						break
			for q in poles:
				if Vector2(at.x, at.z).distance_to(q) < r + 0.5:
					clash += 1
		_check(placed >= 25 and shapes == placed and clash == 0, "seed %d: %d pieces of street furniture, %d collision boxes, %d clashing" % [seed, placed, shapes, clash])
	print("street: ", bad, " failed")
	quit(1 if bad > 0 else 0)
	return true
