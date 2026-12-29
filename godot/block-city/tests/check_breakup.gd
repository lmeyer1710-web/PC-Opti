extends SceneTree
## Checks that each material family breaks its own way (Fragments.BREAKUP): one piece of each smashed, its fragments
## measured from their physics shapes. Brick flakes into more and smaller pieces than concrete of the same size; concrete
## leaves a bent loose bar beside its chunks; steel and aluminium stay one or two long parts (bent at a kink when in
## one, at the point where it gave when that is known) with at most a couple of small plates; wood splinters into long thin pieces; glass into thin flat shards;
## plaster into flat sheets. And clear() takes every new kind away and frees every instance. Exits with an error code
## if not.

var f := 0
var holder: Node3D
var world: World
var frags: Fragments
var fails := 0


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _fail(msg: String) -> void:
	push_error(msg)
	fails += 1


## The fragment's extents in its own frame, smallest first, from its body's shapes (boxes and hulls).
func _dims(e: Dictionary) -> Array:
	var bound := AABB()
	for n in PhysicsServer3D.body_get_shape_count(e.body):
		var shape := PhysicsServer3D.body_get_shape(e.body, n)
		var st := PhysicsServer3D.body_get_shape_transform(e.body, n)
		var box := AABB()
		if PhysicsServer3D.shape_get_type(shape) == PhysicsServer3D.SHAPE_BOX:
			var half: Vector3 = PhysicsServer3D.shape_get_data(shape)
			box = st * AABB(-half, half * 2.0)
		else:
			var pts: PackedVector3Array = PhysicsServer3D.shape_get_data(shape)
			box = AABB(st * pts[0], Vector3.ZERO)
			for p in pts:
				box = box.expand(st * p)
		bound = box if n == 0 else bound.merge(box)
	var d := [bound.size.x, bound.size.y, bound.size.z]
	d.sort()
	return d


## The lengths of a member's arms (its box shapes' longest sides) and the angle between the first two, in degrees.
func _arms(e: Dictionary) -> Array:
	var lengths: Array = []
	var dirs: Array = []
	for n in PhysicsServer3D.body_get_shape_count(e.body):
		var shape := PhysicsServer3D.body_get_shape(e.body, n)
		if PhysicsServer3D.shape_get_type(shape) != PhysicsServer3D.SHAPE_BOX:
			continue
		var half: Vector3 = PhysicsServer3D.shape_get_data(shape)
		var st := PhysicsServer3D.body_get_shape_transform(e.body, n)
		var ax := 0
		for a in 3:
			if half[a] > half[ax]:
				ax = a
		lengths.append(half[ax] * 2.0 / 0.97)
		dirs.append(st.basis[ax].normalized())
	var angle := 0.0
	if dirs.size() >= 2:
		angle = rad_to_deg(acos(clampf(absf((dirs[0] as Vector3).dot(dirs[1])), 0.0, 1.0)))
	return [lengths, angle]


func _smash(pos: Vector3, size: Vector3, mat: String, vel := Vector3.ZERO, debris := 1.0) -> Array:
	var before := frags.live.size()
	frags.smash(pos, size, mat, vel, debris)
	return frags.live.slice(before)


func _mean_size(made: Array) -> float:
	var sum := 0.0
	for e in made:
		var d := _dims(e)
		sum += pow(d[0] * d[1] * d[2], 1.0 / 3.0)
	return sum / maxf(made.size(), 1.0)


func _process(_d: float) -> bool:
	f += 1
	if f < 2:
		return false
	frags = Fragments.new()
	holder.add_child(frags)
	frags.setup(world)
	var size := Vector3(1.0, 0.8, 0.5)
	# Brick against concrete, the same piece.
	var brick := _smash(Vector3(0, 3, 0), size, "brick")
	var concrete := _smash(Vector3(10, 3, 0), size, "concrete")
	var concrete_chunks := concrete.filter(func(e): return not e.has("rod"))
	var brick_small := brick.filter(func(e): return e.has("crumb"))
	print("breakup: brick %d fragments (%d crumbs), mean %.3f m; concrete %d chunks, mean %.3f m" % [brick.size(), brick_small.size(), _mean_size(brick), concrete_chunks.size(), _mean_size(concrete_chunks)])
	if brick.size() <= concrete_chunks.size():
		_fail("brick made %d fragments, no more than concrete's %d" % [brick.size(), concrete_chunks.size()])
	if _mean_size(brick) >= _mean_size(concrete_chunks) * 0.8:
		_fail("brick fragments (%.3f m) not clearly smaller than concrete's (%.3f m)" % [_mean_size(brick), _mean_size(concrete_chunks)])
	if brick_small.is_empty():
		_fail("brick left no crumbs")
	for e in brick_small:
		var d := _dims(e)
		if d[2] > 0.12:
			_fail("brick crumb %.3f m across" % d[2])
	# A big concrete piece leaves its bars: thin, long and bent.
	var slab := _smash(Vector3(20, 3, 0), Vector3(2.0, 0.4, 2.0), "concrete")
	var rods := slab.filter(func(e): return e.has("rod"))
	if rods.is_empty() or rods.size() > 2:
		_fail("a 2 x 0.4 x 2 m concrete slab left %d loose bars, expected 1 or 2" % rods.size())
	for e in rods:
		var arms := _arms(e)
		if e.key != "rebar:bar" or (arms[0] as Array).size() != 2:
			_fail("a loose bar drawn as %s with %d arms" % [e.key, (arms[0] as Array).size()])
		if arms[1] < 15.0:
			_fail("a loose bar bent only %.0f degrees" % arms[1])
		var thick := 0.0
		for n in PhysicsServer3D.body_get_shape_count(e.body):
			var half: Vector3 = PhysicsServer3D.shape_get_data(PhysicsServer3D.body_get_shape(e.body, n))
			thick = maxf(thick, minf(half.x, minf(half.y, half.z)) * 2.0)
		if (arms[0][0] + arms[0][1]) < 0.4 or thick > 0.05:
			_fail("a loose bar %.2f m long and %.3f m thick" % [arms[0][0] + arms[0][1], thick])
	# Steel and aluminium: one or two long parts, never chips.
	for m in ["steel", "aluminium"]:
		for debris in [0.8, 1.0, 1.6, 1.6, 1.6]:
			var beam := Vector3(6.0, 0.4, 0.25)
			var made := _smash(Vector3(30, 5, 0), beam, m, Vector3(0, 0, 8), debris)
			var long := made.filter(func(e): return e.has("segs"))
			var rest := made.filter(func(e): return not e.has("segs"))
			if long.size() < 1 or long.size() > 2:
				_fail("%s beam (debris %.1f) became %d long parts" % [m, debris, long.size()])
				continue
			var total := 0.0
			for e in long:
				var arms := _arms(e)
				for l in arms[0]:
					total += l
				if long.size() == 1 and arms[1] < 8.0:
					_fail("%s beam stayed whole but bent only %.0f degrees" % [m, arms[1]])
			if absf(total - beam.x) > 0.1:
				_fail("%s beam's parts add up to %.2f m of its %.2f" % [m, total, beam.x])
			if rest.size() > 2:
				_fail("%s beam threw off %d small parts" % [m, rest.size()])
			for e in rest:
				if not e.has("plate") or _dims(e)[2] > 0.2:
					_fail("%s beam threw off something that is not a small plate" % m)
	# Steel kinks where it gave when that is known: near the end that was overloaded (or nearest the charge), not in
	# the middle. A 6 m beam given a point 0.4 m in from either end bends within its outer quarter, on that side.
	for end in [-1.0, 1.0]:
		var beam := Vector3(6.0, 0.4, 0.25)
		var ts: Array = []
		for k in 4:
			frags.smash(Vector3(30, 5, 0), beam, "steel", Vector3(0, 0, 8), 0.8, Vector3(end * 2.6, 0, 0))
			ts.append(frags.last_kink_t)
		var near := ts.all(func(t): return (t < 0.25) if end < 0 else (t > 0.75))
		print("breakup: steel given its overloaded point %.1f m from the middle kinks at %s of its length" % [end * 2.6, ts])
		if not near:
			_fail("steel given a point near one end kinked at %s, not near that end" % [ts])
	# Wood: long thin splinters.
	var wood := _smash(Vector3(40, 3, 0), Vector3(0.2, 0.2, 3.0), "wood")
	if wood.size() < 2:
		_fail("a wooden post made %d splinters" % wood.size())
	for e in wood:
		var d := _dims(e)
		if d[2] < 3.0 * d[1]:
			_fail("a wood splinter %.2f x %.2f x %.2f m is not long and thin" % [d[0], d[1], d[2]])
	# Glass: thin flat shards.
	var glass := _smash(Vector3(50, 3, 0), Vector3(1.2, 1.5, 0.02), "glass")
	if glass.size() < 2 or glass.size() > 6:
		_fail("a pane made %d shards" % glass.size())
	for e in glass:
		var d := _dims(e)
		if d[0] > 0.04 or d[1] < 0.04 or d[1] < 4.0 * d[0]:
			_fail("a glass shard %.3f x %.3f x %.3f m is not thin and flat" % [d[0], d[1], d[2]])
	# Plaster: flat sheets (and crumbs).
	var plaster := _smash(Vector3(60, 3, 0), Vector3(1.2, 1.0, 0.6), "plaster")
	for e in plaster.filter(func(e): return not e.has("crumb")):
		var d := _dims(e)
		if d[0] > 0.5 * d[2]:
			_fail("a plaster sheet %.2f x %.2f x %.2f m is not flat" % [d[0], d[1], d[2]])
	print("breakup: steel parts ok, wood %d splinters, glass %d shards, plaster %d, slab bars %d" % [wood.size(), glass.size(), plaster.size(), rods.size()])
	# Cleared: nothing left, every instance free again.
	frags.clear()
	if not frags.live.is_empty() or not frags.awake_list.is_empty():
		_fail("clear left %d fragments" % frags.live.size())
	for key in frags.mms:
		var mm: MultiMesh = frags.mms[key]
		if (frags.free_slots[key] as PackedInt32Array).size() != mm.instance_count:
			_fail("after clear %s has %d of %d instances free" % [key, (frags.free_slots[key] as PackedInt32Array).size(), mm.instance_count])
	if fails > 0:
		push_error("%d breakup checks failed" % fails)
		quit(1)
	else:
		print("breakup: each family breaks its own way, and clear takes it all")
		quit(0)
	return true
