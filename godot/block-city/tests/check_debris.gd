extends SceneTree
## Checks the hotel's broken insides and that nothing broken is left hanging in the air.
##
## Runs the scripted hotel demolition (the five front and three middle ground columns cut, as main.gd script_hotel
## does), with the chunks (fragments.gd) and the interior debris (interior_debris.gd) wired up as main.gd wires them,
## and lets it run for SECONDS. Then:
##   - the insides that broke must have left real parts: sheets of plasterboard and the studs behind them from the
##     partitions, and panels or pieces of the furniture (not only dust);
##   - every piece of rubble that has hardened, every chunk lying still and every interior part lying still must have
##     something holding it up (Support.hangs: something just under its middle or its lowest corners, or something
##     touching it from the side or below); one with nothing is hanging.
## Prints the counts, and exits with an error code if too few parts were made or more than MAX_HANGING are hanging.

const SECONDS := 16
const MAX_HANGING := 0.005      # share of resting things allowed to be hanging (before this check: 0.4% to 1.1%; after: 0.2% to 0.3%)
const MIN_PARTS := 40

var f := 0
var holder: Node3D
var world: World
var pw: PieceWorld
var frags: Fragments
var debris: Node3D
var start := 0
var _support = load("res://scripts/support.gd")


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _process(_d: float) -> bool:
	f += 1
	if f == 2:
		frags = Fragments.new()
		holder.add_child(frags)
		frags.setup(world)
		# Loaded by path so this check also runs, without the debris, on a tree from before it existed.
		if ResourceLoader.exists("res://scripts/interior_debris.gd"):
			debris = load("res://scripts/interior_debris.gd").new()
			holder.add_child(debris)
			debris.setup(world)
		pw = PieceWorld.new()
		holder.add_child(pw)
		pw.build(world, Buildings.layout(1))
		pw.piece_destroyed.connect(func(_i, pos, size, mat, vel, dbr): frags.smash(pos, size, mat, vel, dbr))
		frags.pw = pw
		if debris:
			pw.interior_broken.connect(func(_i, xf, size, mat, color, vel): debris.smash(xf, size, mat, color, vel))
			pw.support_gone.connect(func(boxes):
				frags.wake_boxes(boxes)
				debris.wake_boxes(boxes))
		var H: Vector2 = Buildings.SITES.hotel
		var cols := pw.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 5)
		cols += pw.ground_columns("hotel", func(p): return absf(p.pos.z - H.y) < 1 and absf(p.pos.x - H.x) < 5, 3)
		for i in cols:
			var p: Structure.Piece = pw.pieces[i]
			var out := 1.0 if p.pos.z > H.y else -1.0
			var at := Vector3(p.pos.x, p.pos.y, p.pos.z + out * (p.size.z / 2 + 0.3))
			pw.blast(at)
			frags.blast(at)
			if debris:
				debris.blast(at)
		start = Engine.get_physics_frames()
		return false
	if f < 3 or Engine.get_physics_frames() - start < SECONDS * 60:
		return false
	var space := holder.get_world_3d().direct_space_state
	var resting := 0
	var hanging := 0
	var where := {}
	# Hardened rubble.
	for i in pw.pieces.size():
		if not pw.alive[i] or not pw.hardened[i]:
			continue
		resting += 1
		if _hangs(space, pw.transform_of(i), pw.pieces[i].size, [pw.bodies[i]]):
			hanging += 1
			var k := "piece " + ("interior " if pw.interior[i] else "") + pw.pieces[i].mat
			where[k] = where.get(k, 0) + 1
	# Chunks lying still.
	for c in frags.live:
		if not c.still or not c.body.is_valid():
			continue
		resting += 1
		var t: Transform3D = PhysicsServer3D.body_get_state(c.body, PhysicsServer3D.BODY_STATE_TRANSFORM)
		var s: float = roundi(c.scale * 20) / 20.0
		# A hull chunk fills about 0.6 of its box; a stub (the whole part of a locally broken piece) fills it all.
		if _hangs(space, t, c.stretch * s * c.get("fill", 0.6), [c.body]):
			hanging += 1
			where["chunk"] = where.get("chunk", 0) + 1
	# Interior parts lying still.
	var kinds := {}
	if debris:
		for p in debris.parts:
			var sz: Vector3 = p.size
			var thin := minf(sz.x, minf(sz.y, sz.z))
			var long := maxf(sz.x, maxf(sz.y, sz.z))
			var kind := "%s %s" % [p.mat, "sheet" if thin <= 0.03 and long > 0.4 else ("stud" if p.mat == "wood" and thin < 0.06 and long > 1.0 else "part")]
			kinds[kind] = kinds.get(kind, 0) + 1
			if not p.still:
				continue
			resting += 1
			if _hangs(space, p.xf, sz, []):
				hanging += 1
				where["interior part " + p.mat] = where.get("interior part " + p.mat, 0) + 1
	print("after %d s: %d pieces broken up, %d interior parts made, %d awake pieces, %d awake chunks" % [SECONDS, pw.stats.destroyed, debris.stats.made if debris else 0, pw.awake_count(), frags.stats.awake])
	print("interior parts by kind: ", kinds)
	print("resting rubble, chunks and parts: %d, hanging in the air: %d (%.2f%%) %s" % [resting, hanging, 100.0 * hanging / maxf(resting, 1), where])
	var bad := false
	if debris:
		if debris.stats.made < MIN_PARTS:
			push_error("only %d interior parts made, want at least %d" % [debris.stats.made, MIN_PARTS])
			bad = true
		if kinds.get("plaster sheet", 0) == 0 or kinds.get("wood stud", 0) == 0:
			push_error("the partitions broke without leaving plasterboard sheets and studs")
			bad = true
	if hanging > resting * MAX_HANGING:
		push_error("%d resting things hang in the air with nothing under them" % hanging)
		bad = true
	quit(1 if bad else 0)
	return true


## True if nothing holds a resting thing up (Support.hangs where the tree has it; the same probes otherwise).
func _hangs(space: PhysicsDirectSpaceState3D, t: Transform3D, size: Vector3, skip: Array) -> bool:
	return _support.hangs(space, t, size, skip)
