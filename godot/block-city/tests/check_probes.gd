extends SceneTree
## Checks the reflection probes over the streets (World.place_probes): the game is started (main.tscn) on the classic
## block, then a seeded map is loaded (N) and the classic block is rebuilt (R). On each map: there is a probe in front
## of every glazed face of every building and no more than the reflection atlas holds; each is box projected, renders
## once (UPDATE_ONCE, or in full every frame for a new map's first few drawn frames, so its facades never show the
## probes' black cubes), casts shadows, is not an interior, and sees from inside its own box, out in the street in front
## of its face at window height; and every pane of glass on the outside of a building lies inside a probe's box, clear
## of the edges where it fades out. After a new map, the probes of the map before are gone and the new ones match it.
## Exits with an error code if any check fails.

const SEED := 4242
const WAIT_FRAMES := 3

var game: Node
var failed := 0
var stage := 0
var wait := WAIT_FRAMES
var old: Array = []


func _init() -> void:
	game = load("res://main.tscn").instantiate()
	get_root().add_child(game)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		failed += 1
		push_error("FAIL  " + what)


## Panes of glass on the outside of the map's buildings: upright, thin through a face of the building's box, within two
## metres of it. Worked out here on its own, not with World's code. Returns [[structure name, pane centre, size]].
func _outer_panes(structures: Array) -> Array:
	var out: Array = []
	for s in structures:
		if s.name == "pole" or s.pieces.is_empty():
			continue
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for q in s.pieces:
			lo = lo.min(q.pos - q.size / 2)
			hi = hi.max(q.pos + q.size / 2)
		for q in s.pieces:
			if q.mat != "glass":
				continue
			var thin := 0 if q.size.x < q.size.z else 2
			if q.size[thin] > q.size.y:
				continue
			if q.pos[thin] - lo[thin] < 2.0 or hi[thin] - q.pos[thin] < 2.0:
				out.append([s.name, q.pos, q.size])
	return out


## The checks on one map.
func _check_map(what: String) -> void:
	var world: World = game.world
	var structures: Array = game.map.structures
	var probes: Array = world.probes
	var panes := _outer_panes(structures)
	var glazed := {}
	for p in panes:
		glazed[p[0]] = true
	print("%s: %d probes, %d outer panes on %d buildings" % [what, probes.size(), panes.size(), glazed.size()])
	_check(probes.size() > 0, "%s: has reflection probes" % what)
	_check(probes.size() <= World.PROBE_MAX, "%s: no more probes than the atlas holds (%d)" % [what, probes.size()])
	var atlas: int = ProjectSettings.get_setting("rendering/reflections/reflection_atlas/reflection_count")
	_check(atlas >= World.PROBE_MAX, "the reflection atlas has a slot for every probe (%d)" % atlas)
	_check(probes.size() == world.probe_faces.size(), "%s: one record per probe" % what)
	# A new map's probes draw in full until a few frames have been drawn (headless draws none), then once.
	var settling: bool = game.world._probe_full_until >= 0
	var mode := ReflectionProbe.UPDATE_ALWAYS if settling else ReflectionProbe.UPDATE_ONCE
	var named := {}
	var settings_ok := true
	var eyes_ok := true
	for k in probes.size():
		var rp: ReflectionProbe = probes[k]
		var f: Dictionary = world.probe_faces[k]
		named[f.name] = true
		if not (is_instance_valid(rp) and rp.is_inside_tree() and rp.box_projection and not rp.interior and rp.enable_shadows
				and rp.update_mode == mode and rp.max_distance >= 100.0):
			settings_ok = false
			push_error("  probe %s is not set up as a street probe" % rp.name)
		var box := AABB(rp.global_position - rp.size / 2, rp.size)
		var eye := rp.global_position + rp.origin_offset
		var facade: AABB = f.facade
		var n: Vector3 = f.normal
		# Out in the street: inside its box, in front of its own face, between the ground floor and the fourth storey.
		var front := (eye - facade.get_center()).dot(n) > 1.0
		if not (box.grow(-0.05).has_point(eye) and front and eye.y >= 2.0 and eye.y <= 9.0):
			eyes_ok = false
			push_error("  probe %s sees from %s, not from the street in front of its face" % [rp.name, eye])
		if box.size.y < facade.end.y:
			eyes_ok = false
			push_error("  probe %s is lower than its face" % rp.name)
	_check(settings_ok, "%s: every probe box projected, rendered once, shadowed, not an interior" % what)
	_check(eyes_ok, "%s: every probe sees from the street in front of its face, and is as tall as it" % what)
	for b in glazed:
		_check(named.has(b), "%s: %s has probes in front of its glass" % [what, b])
	# Every outer pane inside a probe's box, at least the fade distance in from its sides (it may fade in height).
	var uncovered := 0
	for p in panes:
		var inside := false
		for rp in probes:
			var box := AABB(rp.global_position - rp.size / 2, rp.size)
			var m := World.PROBE_BLEND
			var inner := AABB(box.position + Vector3(m, 0, m), box.size - Vector3(2 * m, 0, 2 * m))
			if inner.has_point(p[1]):
				inside = true
				break
		if not inside:
			uncovered += 1
			if uncovered <= 5:
				push_error("  pane of %s at %s is in no probe's box" % [p[0], p[1]])
	_check(uncovered == 0, "%s: every outer pane of glass is inside a probe (%d of %d left out)" % [what, uncovered, panes.size()])


func _process(_dt: float) -> bool:
	if wait > 0:
		wait -= 1
		return false
	wait = WAIT_FRAMES
	match stage:
		0:
			_check_map("classic block")
			_check(game.world.probes.size() >= 6, "classic block: a probe on each glazed side of its glass buildings")
			old = game.world.probes.duplicate()
			game.load_seed(SEED)
			stage = 1
		1:
			var gone := true
			for rp in old:
				if is_instance_valid(rp):
					gone = false
			_check(gone, "seed %d: the classic block's probes are gone" % SEED)
			_check_map("seed %d" % SEED)
			old = game.world.probes.duplicate()
			game.seed = 0
			game.rebuild()
			stage = 2
		2:
			var gone := true
			for rp in old:
				if is_instance_valid(rp):
					gone = false
			_check(gone, "classic block rebuilt: the seed's probes are gone")
			_check_map("classic block rebuilt")
			stage = 3
		3:
			if failed == 0:
				print("all probe checks passed")
			quit(1 if failed > 0 else 0)
	return false
