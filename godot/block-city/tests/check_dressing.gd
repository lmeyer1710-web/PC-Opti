extends SceneTree
## Checks the dressing (scripts/dressing.gd): the classic block and seeded maps of every kind of building get window
## frames, sills, roof plant and kerbs, every part fixed to a piece of its own building that stands, near that piece,
## and none of it in the physics or the structural check (the piece count is the builder's alone); the verges have
## their grass; the hotel's front, which its builder dressed already, is not dressed twice; parts ride on a piece
## knocked loose and go when it is broken up; and the map built again has the same parts. Exits with an error code if
## not.

const WAIT_FRAMES := 3
## Seeds that between them build every kind (see check_seeds): stepped and shaped, terrace and factory, masonry, house
## and office, car park, and the towers.
const SEEDS := [11, 6, 7, 8, 10, 1234, 12]
## Of those, the ones whose buildings all have pitched or sawtooth roofs, with no flat roof for plant.
const PITCHED := [6]

var game: Node
var failed := 0
var stage := 0
var wait := WAIT_FRAMES
var seed_at := 0
var t := 0.0
var host := -1
var start := Vector3.ZERO
var fresh := 0


func _init() -> void:
	game = load("res://main.tscn").instantiate()
	get_root().add_child(game)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		failed += 1
		push_error("FAIL  " + what)


func _kinds(d: Dressing) -> Dictionary:
	var n := {}
	for b in d.batches:
		n[b[0]] = (b[1] as MultiMesh).instance_count
	return n


func _check_map(d: Dressing, what: String, want_roofs: bool) -> void:
	var pw: PieceWorld = game.pieces
	var n := _kinds(d)
	var frames: int = n.get("box/wood", 0) + n.get("box/aluminium", 0)
	var roof := 0
	for k in n.keys():
		if (k as String).begins_with("model/") and not (k as String).begins_with("model/pipe") and not (k as String).begins_with("model/ac"):
			roof += n[k]
	var on_ground := 0
	var standing := true
	for b in d.batches:
		if (b[0] as String).begins_with("g"):
			on_ground += 1
		else:
			standing = standing and (b[2] as MultiMeshInstance3D).layers == PieceWorld.STANDING_LAYER
	_check(standing, "%s: parts on buildings are on the standing layer, out of the particles' landing map" % what)
	print("%s: %d parts, %d panes, %d roofs, %d names, %d kerbs, %.0f ms; %s" % [what, d.stats.parts, d.stats.panes, d.stats.roofs, d.stats.labels, d.stats.kerbs, d.stats.build_ms, n])
	print("  panes passed over: %s" % d.why)
	# Outside panes are framed here, or were by their builder (an office's own mullions, the hotel's sills and frames).
	var by_builder: int = d.why.get("trim", 0)
	_check(d.stats.panes + by_builder > 0 and (d.stats.panes == 0 or frames > 0), "%s has framed windows (%d here, %d by its builder)" % [what, d.stats.panes, by_builder])
	if want_roofs:
		_check(roof > 0, "%s has plant on its roofs (%d parts)" % [what, roof])
	_check(d.stats.kerbs > 20, "%s has kerbs along its paving (%d)" % [what, d.stats.kerbs])
	# Every part on a host: a standing piece, not glass broken off, with the part near it.
	var bad := 0
	var far := 0
	for e in d.el_host.size():
		var h: int = d.el_host[e]
		if h < 0 or h >= pw.pieces.size() or not pw.alive[h]:
			bad += 1
			continue
		var p: Structure.Piece = pw.pieces[h]
		var at: Vector3 = (d.el_local[e] as Transform3D).origin + p.pos
		var reach := p.size.length() / 2 + 4.5
		if at.distance_to(p.pos) > reach:
			far += 1
	_check(bad == 0, "%s: every part is fixed to a standing piece (%d not)" % [what, bad])
	_check(far == 0, "%s: every part sits near its piece (%d far off)" % [what, far])
	_check(d.stats.build_ms < 4000.0, "%s is dressed quickly (%.0f ms)" % [what, d.stats.build_ms])


func _physics_process(dt: float) -> bool:
	if wait > 0:
		wait -= 1
		return false
	var d: Dressing = game.dressing
	var pw: PieceWorld = game.pieces
	match stage:
		0:
			_check(d != null, "the game has its dressing")
			_check(d.stats.tufts > 5000, "the verges have grass (%d tufts)" % d.stats.tufts)
			_check_map(d, "the classic block", true)
			fresh = d.stats.parts
			# The hotel's upper front windows have sills and frames of their own (buildings.gd hotel_dress): none twice.
			var twice := 0
			for i in pw.pieces.size():
				var p: Structure.Piece = pw.pieces[i]
				if p.mat == "glass" and pw.structures[pw.owner_of[i]].name == "hotel" and p.pos.z > Buildings.SITES.hotel.y + 2 and p.pos.y > 5.0 and d.host_els.has(i):
					twice += 1
			_check(twice == 0, "the hotel's own dressed windows are not dressed again (%d)" % twice)
			# A host with parts, knocked loose: its parts ride with it.
			for h in d.host_els.keys():
				if pw.pieces[h].pos.y > 6.0 and pw.pieces[h].mat != "glass" and not pw.interior[h]:
					host = h
					break
			_check(host >= 0, "a piece up the building carries parts")
			if host >= 0:
				start = pw.transform_of(host).origin
				d.stats.rides = 0
				pw.free_piece(host, Vector3(0, 0, 3))
			t = 0.0
			stage = 1
		1:
			t += dt
			if t < 0.5:
				return false
			if host >= 0:
				# (The headless renderer keeps no instance transforms to read back, so the check counts the moves.)
				if pw.alive[host]:
					var moved := pw.transform_of(host).origin.distance_to(start)
					_check(moved > 0.3 and d.stats.rides > 0 and (d.riding.has(host) or d.parked.has(host)),
						"parts ride on a loose piece (it moved %.2f m, %d part moves)" % [moved, d.stats.rides])
				else:
					_check(not d.host_els.has(host), "a loose piece's parts went with it")
				if pw.alive[host]:
					pw.destroy(host)
			stage = 2
			wait = WAIT_FRAMES
		2:
			if host >= 0 and not pw.alive[host]:
				_check(not d.host_els.has(host), "a broken piece's parts are gone")
			game.rebuild()
			stage = 3
			wait = WAIT_FRAMES
		3:
			_check(d.stats.parts == fresh, "the block built again has the same parts (%d, %d)" % [d.stats.parts, fresh])
			stage = 4
		4:
			if seed_at >= SEEDS.size():
				stage = 5
				return false
			game.load_seed(SEEDS[seed_at])
			stage = 6
			wait = WAIT_FRAMES
		6:
			_check_map(d, "seed %d" % SEEDS[seed_at], not SEEDS[seed_at] in PITCHED)
			seed_at += 1
			stage = 4
		5:
			print("dressing: %s" % ("all passed" if failed == 0 else "%d failed" % failed))
			quit(1 if failed > 0 else 0)
			return true
	return false
