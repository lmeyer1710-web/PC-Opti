extends SceneTree
## Checks that building the map again leaves nothing behind from the run before. The game itself is started (main.tscn,
## with its threaded structural check on), the classic block is counted as first built, then charges are set off under
## the hotel and the map is built again (R) part way through the collapse, while sections are falling, chunks are
## flying and a structural check may still be running on another core. What is there afterwards must match the first
## count exactly: physics bodies in the world, nodes under the game, chunks and the instances drawing them, dust clouds,
## flashes, scorch marks, dust patches, decals, fires, trails, charges and broken cables. Then the same on seeded maps: one is
## brought down and a second seed is loaded (N) mid-collapse, and that must match the second seed built from clean.
## Exits with an error code if anything is left over.

const SEED_A := 4242
const SEED_B := 777
const COLLAPSE := 4.0          # seconds the charges are given before the map is built again
const WAIT_FRAMES := 3         # frames for what was freed to go (queued frees, then a physics step)

var game: Node
var failed := 0
var stage := 0
var wait := WAIT_FRAMES
var t := 0.0
var fresh := {}
var fresh_b := {}
var fresh_tree := {}
var fresh_b_tree := {}


func _init() -> void:
	game = load("res://main.tscn").instantiate()
	get_root().add_child(game)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		failed += 1
		push_error("FAIL  " + what)


## Every physics body in the world (anything a huge box touches), counted through the physics server so that bodies
## made straight on the server with no node are counted too.
func _bodies() -> int:
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2000, 600, 2000)
	q.shape = box
	q.collide_with_areas = true
	q.collide_with_bodies = true
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	return space.intersect_shape(q, 1000000).size()


## Nodes under a node, itself included. The HUD is left out: its toasts ("Rebuilt the classic block") come and go.
func _nodes(n: Node) -> int:
	if n is GameUi:
		return 0
	var c := 1
	for k in n.get_children():
		c += _nodes(k)
	return c


## Chunk instances in use: every instance of the chunk multimeshes that is not on the free list.
func _in_use(fr: Fragments) -> int:
	var n := 0
	for key in fr.mms:
		n += (fr.mms[key] as MultiMesh).instance_count - (fr.free_slots[key] as PackedInt32Array).size()
	return n


## Nodes under each of the game's own children, by name (to say where any left over are).
func _tree() -> Dictionary:
	var out := {}
	for c in game.get_children():
		var script: Script = c.get_script()
		var name: String = c.get_class() if script == null or script.get_global_name() == "" else String(script.get_global_name())
		out[name] = out.get(name, 0) + _nodes(c)
	return out


func _count() -> Dictionary:
	var fx: Fx = game.fx
	var fr: Fragments = game.fragments
	var trails := 0
	for e in fx.trails:
		if e[2] > 0.0 or e[1] != null:
			trails += 1
	return {
		"bodies": _bodies(),
		"nodes": _nodes(game),
		"chunks": fr.live.size(),
		"moving chunks": fr.awake_list.size(),
		"chunk instances": _in_use(fr),
		"dust clouds": fx.clouds.size(),
		"flashes": fx.flashes.size(),
		"dust pockets": fx.pockets.size(),
		"scorch marks": fx.scorches.size(),
		"dust patches": fx.dust_decals.size(),
		"decals": game.decals.count(),
		"decals hidden": game.decals.placed.filter(func(d): return not d.visible).size(),
		"fires": game.loads.burning.size() + game.loads.fire.embers.size(),
		"fireball lights": game.loads.fire._flash.size(),
		"trickles": fx.trickles.size(),
		"late puffs": fx.late_puffs.size(),
		"trails": trails,
		"charges": game.rig.count() + game.rig.queue.size(),
		"counting down": int(game.rig.counting()),
		"broken cables": game.cables.broken_count(),
		"pieces nodes": game.get_children().filter(func(c): return c is PieceWorld).size(),
		"cables nodes": game.get_children().filter(func(c): return c is Cables).size(),
	}


func _compare(now: Dictionary, then: Dictionary, tree: Dictionary, what: String) -> void:
	var off: Array = []
	for k in then:
		if now[k] != then[k]:
			off.append("%s %s (built fresh: %s)" % [k, now[k], then[k]])
	var now_tree := _tree()
	for k in now_tree:
		if now_tree[k] != tree.get(k, 0):
			off.append("nodes under %s %d (built fresh: %d)" % [k, now_tree[k], tree.get(k, 0)])
	_check(off.is_empty(), what + ("" if off.is_empty() else ": " + ", ".join(off)))


func _physics_process(dt: float) -> bool:
	if wait > 0:
		wait -= 1
		return false
	match stage:
		0:
			# The classic block as the game first builds it.
			fresh = _count()
			fresh_tree = _tree()
			print("classic block built fresh: ", fresh)
			game.script_hotel()
			_check(game.rig.count() > 0, "charges placed under the hotel")
			game.detonate()
			t = 0.0
			stage = 1
		1:
			t += dt
			if t < COLLAPSE:
				return false
			var mid := _count()
			print("classic block %.0f s after firing: " % COLLAPSE, mid)
			_check(mid.chunks > 0 and mid["dust clouds"] > 0, "the collapse made chunks and dust to clear")
			game.rebuild()
			wait = WAIT_FRAMES
			stage = 2
		2:
			var again := _count()
			print("classic block rebuilt: ", again)
			_compare(again, fresh, fresh_tree, "rebuilding (R) mid-collapse leaves the classic block as built fresh")
			# Seed B from clean, to compare with later.
			game.load_seed(SEED_B)
			wait = WAIT_FRAMES
			stage = 3
		3:
			fresh_b = _count()
			fresh_b_tree = _tree()
			print("map %d built from clean: " % SEED_B, fresh_b)
			game.load_seed(SEED_A)
			wait = WAIT_FRAMES
			stage = 4
		4:
			game.script_hotel()
			_check(game.rig.count() > 0, "charges placed on map %d" % SEED_A)
			game.detonate()
			t = 0.0
			stage = 5
		5:
			t += dt
			if t < COLLAPSE:
				return false
			var mid := _count()
			print("map %d %.0f s after firing: " % [SEED_A, COLLAPSE], mid)
			game.load_seed(SEED_B)
			wait = WAIT_FRAMES
			stage = 6
		6:
			var b := _count()
			print("map %d after map %d mid-collapse: " % [SEED_B, SEED_A], b)
			_compare(b, fresh_b, fresh_b_tree, "a new seed (N) mid-collapse leaves map %d as built from clean" % SEED_B)
			print("check_reset: ", "FAILED (%d)" % failed if failed else "all ok")
			quit(1 if failed else 0)
			stage = 7
	return false
