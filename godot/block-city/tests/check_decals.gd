extends SceneTree
## Checks the decals (scripts/decals.gd): the classic block is built with marks on the street (oil, covers, grates,
## arrows) and on the walls (grime, stains, cracks), within the cap, every one fading with distance and painted from
## the atlas; charges set off under the hotel leave cracks and soot on the faces round them; many blasts never take
## the damage marks past their cap; the map built again (R) has no damage marks and the same marks as built fresh; and
## a seeded map gets its own marks, the same ones each time it is built. Exits with an error code if not.

const SEED := 4242
const WAIT_FRAMES := 3

var game: Node
var failed := 0
var stage := 0
var wait := WAIT_FRAMES
var t := 0.0
var fresh := 0
var seeded := 0


func _init() -> void:
	game = load("res://main.tscn").instantiate()
	get_root().add_child(game)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		failed += 1
		push_error("FAIL  " + what)


func _decal_nodes(d: Decals) -> int:
	return d.get_children().filter(func(c): return c is Decal).size()


func _check_marks(d: Decals, what: String) -> void:
	var street := 0
	var walls := 0
	var faded := true
	var textured := true
	var kinds := {}
	for m in d.placed:
		if m.cull_mask == PieceWorld.STANDING_LAYER:
			walls += 1
		else:
			street += 1
		faded = faded and m.distance_fade_enabled and m.distance_fade_begin > 0.0
		textured = textured and m.texture_albedo != null
		for k in Decals.albedo:
			if Decals.albedo[k] == m.texture_albedo:
				kinds[k] = kinds.get(k, 0) + 1
	print("%s: %d marks (%d street, %d walls), by kind %s" % [what, d.placed.size(), street, walls, kinds])
	_check(d.placed.size() > 0 and d.placed.size() <= Decals.MAX_STATIC, "%s has marks within the cap (%d of %d)" % [what, d.placed.size(), Decals.MAX_STATIC])
	_check(street >= 10, "%s has marks on the street (%d)" % [what, street])
	_check(walls >= 8, "%s has marks on the walls (%d)" % [what, walls])
	_check(faded, "every mark on %s fades out with distance" % what)
	_check(textured, "every mark on %s has a picture from the atlas" % what)
	_check(kinds.has("oil") and kinds.has("grime"), "%s has oil stains and grime streaks" % what)


func _physics_process(dt: float) -> bool:
	if wait > 0:
		wait -= 1
		return false
	var d: Decals = game.decals
	match stage:
		0:
			_check(Decals.atlas != null and Decals.atlas.get_width() == Decals.CELL * 4 and Decals.atlas.get_height() == Decals.CELL * 2,
				"the atlas is painted (%dx%d, %.0f ms)" % [Decals.atlas.get_width(), Decals.atlas.get_height(), Decals.paint_ms])
			_check(Decals.albedo.size() == Decals.KINDS.size(), "every kind has its texture (%d)" % Decals.albedo.size())
			_check_marks(d, "the classic block")
			fresh = d.placed.size()
			_check(d.damage.is_empty(), "no damage marks before anything goes off")
			game.script_hotel()
			game.detonate()
			t = 0.0
			stage = 1
		1:
			t += dt
			if d.damage.is_empty() and t < 6.0:
				return false
			var cracks := 0
			var soot := 0
			for e in d.damage:
				if e[0].texture_albedo == Decals.albedo.crack:
					cracks += 1
				elif e[0].texture_albedo == Decals.albedo.scorch:
					soot += 1
			print("%.1f s after firing: %d damage marks (%d cracks, %d soot)" % [t, d.damage.size(), cracks, soot])
			_check(cracks > 0, "the charges cracked the faces round them")
			_check(soot > 0, "the charges left soot on the faces round them")
			_check(d.damage.size() <= Decals.MAX_DAMAGE, "damage marks within the cap")
			t = 0.0
			stage = 2
		2:
			t += dt
			if t < 2.0:
				return false
			# Many more blasts in one place, and heavy landings on the street: the oldest marks make room.
			for k in 30:
				d.blast(Vector3(-2.0 + k * 0.1, 0.6, 2.0), "push")
				d.landing(Vector3(-30.0 + k * 3.0, 0.2, -20.0), 4000.0, 12.0)
			_check(d.damage.size() <= Decals.MAX_DAMAGE, "after 30 more blasts and landings the damage marks stay within the cap (%d of %d)" % [d.damage.size(), Decals.MAX_DAMAGE])
			_check(_decal_nodes(d) == d.count(), "every decal node is counted (%d nodes, %d counted)" % [_decal_nodes(d), d.count()])
			game.rebuild()
			wait = WAIT_FRAMES
			stage = 3
		3:
			print("rebuilt: %d marks, %d damage, %d decal nodes" % [d.placed.size(), d.damage.size(), _decal_nodes(d)])
			_check(d.damage.is_empty(), "rebuilding clears the damage marks")
			_check(d.placed.size() == fresh, "rebuilding lays the same marks as built fresh (%d, fresh %d)" % [d.placed.size(), fresh])
			_check(_decal_nodes(d) == d.count(), "rebuilding leaves no decal node behind (%d nodes, %d counted)" % [_decal_nodes(d), d.count()])
			var hidden := d.placed.filter(func(m): return not m.visible).size()
			_check(hidden == 0, "every mark shows on the block built again (%d hidden)" % hidden)
			game.load_seed(SEED)
			wait = WAIT_FRAMES
			stage = 4
		4:
			_check_marks(d, "map %d" % SEED)
			seeded = d.placed.size()
			game.load_seed(SEED)
			wait = WAIT_FRAMES
			stage = 5
		5:
			_check(d.placed.size() == seeded, "map %d built again gets the same marks (%d, first %d)" % [SEED, d.placed.size(), seeded])
			_check(_decal_nodes(d) == d.count(), "a new map leaves no decal node behind")
			print("check_decals: ", "FAILED (%d)" % failed if failed else "all ok")
			quit(1 if failed else 0)
			stage = 6
	return false
