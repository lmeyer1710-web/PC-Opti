extends SceneTree
## Checks that the hotel's insides leave debris you can see when it comes down, instead of turning to dust and
## vanishing. After the scripted demolition (as check_rubble) and 14 s of physics: partitions and ceilings must have
## broken into a good number of sheets and tiles (fragments.gd's interior parts), every one of them still drawn where
## it lies (none parked out of sight) and nearly all of them hardened; some furniture must have fallen whole and lie
## still away from where it stood; and no interior piece that broke may have been left without parts. Prints the
## counts. Exits with an error code if any of that fails.

const FRAMES := 840            # physics steps: 14 s
## The fewest interior parts the hotel's fall must leave. The scripted demolition brings down the front of the hotel,
## which holds a few hundred partitions and ceiling bays; each breaks into two to six parts.
const MIN_PARTS := 150
## The fewest whole interior pieces (furniture, fittings) that must lie still away from where they stood.
const MIN_WHOLE := 40
## The least share of the parts that must have hardened by the end.
const MIN_STILL := 0.9

var f := 0
var holder: Node3D
var world: World
var pw: PieceWorld
var frags: Fragments
var hotel := -1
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
		frags = Fragments.new()
		holder.add_child(frags)
		frags.setup(world)
		frags.pw = pw
		pw.piece_destroyed.connect(func(_i, pos, size, mat, vel, debris): frags.smash(pos, size, mat, vel, debris))
		for k in pw.structures.size():
			if pw.structures[k].name == "hotel":
				hotel = k
		if hotel < 0:
			push_error("no hotel in the classic block")
			quit(1)
			return true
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
	var bad := false
	# The parts: each still has its body and is drawn at a real size somewhere above the ground's underside.
	var parts := frags.panels.size()
	var gone := 0
	var still := 0
	for e in frags.panels:
		var mm: MultiMesh = frags.mms[e.key]
		var t := mm.get_instance_transform(e.slot)
		if not e.body.is_valid() or t.basis.get_scale().length() < 0.01 or t.origin.y < -5.0:
			gone += 1
		if e.still:
			still += 1
	# Whole insides lying still away from where they stood.
	var whole := 0
	var first: int = pw.ranges[hotel][0]
	for i in range(first, first + pw.ranges[hotel][1]):
		if not pw.interior[i] or not pw.alive[i] or not pw.hardened[i]:
			continue
		if pw.transform_of(i).origin.distance_to(pw.pieces[i].pos) > 0.5:
			whole += 1
	print("interior parts left by the hotel's fall: %d (%d hardened, %d not drawn), short of pool room %d" % [parts, still, gone, frags.panel_stats.short])
	print("whole interior pieces lying still away from where they stood: %d; waiting to come loose: %d" % [whole, pw._loose.size()])
	if parts < MIN_PARTS:
		push_error("only %d interior parts, want at least %d" % [parts, MIN_PARTS])
		bad = true
	if gone > 0:
		push_error("%d interior parts vanished" % gone)
		bad = true
	if frags.panel_stats.short > 0:
		push_error("%d interior parts were left out for want of room" % frags.panel_stats.short)
		bad = true
	if parts > 0 and still < parts * MIN_STILL:
		push_error("only %d of %d interior parts hardened" % [still, parts])
		bad = true
	if whole < MIN_WHOLE:
		push_error("only %d whole interior pieces lie still away from where they stood, want at least %d" % [whole, MIN_WHOLE])
		bad = true
	quit(1 if bad else 0)
	return true
