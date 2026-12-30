extends SceneTree
## Checks that a big demolition never lands in one long frame, and that what the dust and the rubble can put on screen
## stays within its caps.
##
## Builds a map of the twin diagrid towers (the heaviest frame so far: every charge's blast and the collapse that
## followed came in a single frame of 70 to 80 ms), wires the chunks and the broken insides as main.gd does, puts a
## charge at the foot of every bearing piece on the ground (as --bench does) and sets them all off in one frame. Then,
## for SECONDS of game time, it times each physics step's blast work (Perf "pieces.blasts") and counts what is out:
##   - no frame's blast work may run past BLAST_FRAME_MS (at least PieceWorld.BLASTS_MIN_PER_FRAME charges a frame, then
##     the PieceWorld.BLAST_BUDGET_MS budget; on a 4-core cloud machine a frame of them is 15 to 30 ms, against 70 to
##     80 ms when every charge went off in one frame, so the limit sits between with room for a slow machine);
##   - every charge must have gone off within CHARGES_WITHIN seconds of the first;
##   - chunks awake may never pass Fragments.MAX_ALIVE;
##   - the dust shader must still fade the puffs right in front of the camera and stop at each puff's edge (the two
##     things that keep a screen full of dust cheap to draw).
## Prints the worst frames, and exits with an error code if any of these fails.
##   godot --headless --path godot/block-city --script res://tests/check_perf.gd

const SECONDS := 4.0
const BLAST_FRAME_MS := 45.0
const CHARGES_WITHIN := 0.6

var f := 0
var holder: Node3D
var world: World
var pw: PieceWorld
var frags: Fragments
var debris: Node3D
var charges := 0
var first_step := -1
var last_blast_step := -1
var worst_blast := 0.0
var worst_awake := 0
var fails: Array = []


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
		debris = InteriorDebris.new()
		holder.add_child(debris)
		debris.setup(world)
		pw = PieceWorld.new()
		holder.add_child(pw)
		var map: Dictionary = Generator.map(1, 1, ["diagrid"])
		pw.build(world, map.structures)
		pw.piece_destroyed.connect(func(_i, pos, size, mat, vel, dbr): frags.smash(pos, size, mat, vel, dbr))
		pw.interior_broken.connect(func(_i, xf, size, mat, color, vel): debris.smash(xf, size, mat, color, vel))
		pw.support_gone.connect(func(boxes):
			frags.wake_boxes(boxes)
			debris.wake_boxes(boxes))
		frags.pw = pw
		frags.local_breaks = true
		pw.crush_locally = true
		return false
	if f == 4:
		for s in pw.structures:
			for i in pw.ground_columns(s.name, func(_p): return true, 100000):
				var p: Structure.Piece = pw.pieces[i]
				var at := Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3)
				pw.queue_blast(at)
				frags.blast(at)
				debris.blast(at)
				charges += 1
		first_step = Engine.get_physics_frames()
		Perf.reset()
		return false
	if f < 4:
		return false
	var d := Perf.take()
	var b: float = d.get("pieces.blasts", 0.0)
	worst_blast = maxf(worst_blast, b)
	if not pw.blast_queue.is_empty() or b > 0.5:
		last_blast_step = Engine.get_physics_frames()
	worst_awake = maxi(worst_awake, frags.stats.awake)
	if Engine.get_physics_frames() - first_step < int(SECONDS * 60):
		return false
	var within := (last_blast_step - first_step) / 60.0
	print("check_perf: %d charges on %d pieces; worst frame of blast work %.1f ms (limit %.0f); all gone off within %.2f s (limit %.1f); chunks awake at most %d (cap %d)" % [
		charges, pw.pieces.size(), worst_blast, BLAST_FRAME_MS, within, CHARGES_WITHIN, worst_awake, Fragments.MAX_ALIVE])
	if charges < 10:
		fails.append("only %d charges placed" % charges)
	if worst_blast > BLAST_FRAME_MS:
		fails.append("a frame spent %.1f ms on blasts" % worst_blast)
	if not pw.blast_queue.is_empty() or within > CHARGES_WITHIN:
		fails.append("charges still going off %.2f s after the first" % within)
	if worst_awake > Fragments.MAX_ALIVE:
		fails.append("%d chunks awake, over the cap" % worst_awake)
	var dust := FileAccess.get_file_as_string("res://shaders/dust.gdshader")
	if not dust.contains("near_fade_from") or not dust.contains("discard"):
		fails.append("the dust shader no longer fades puffs at the camera or stops at their edge")
	for m in fails:
		push_error("check_perf: " + m)
	print("check_perf: ", "FAIL" if not fails.is_empty() else "ok")
	quit(1 if not fails.is_empty() else 0)
	return true
