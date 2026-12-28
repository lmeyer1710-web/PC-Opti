extends SceneTree
## Checks the overlays (scripts/overlays.gd) on the classic block: every mode builds without errors and draws the
## standing structure; cutting a ground column of the hotel turns a piece beside the cut from green toward red in the
## stress overlay; every load path leads down to a piece standing on the ground; and turning the overlay off leaves
## nothing drawn. Prints how long each mode takes to rebuild (headless, so the drawing itself is not counted) and how
## long following falling pieces takes while the hotel comes down. Exits with an error code if any check fails.

const WATCH := 1.5   # seconds of collapse watched in the supports overlay

var top: Node3D
var pw: PieceWorld
var ov: Overlays
var f := 0
var t := 0.0
var stage := 0
var ok := true
var cut := -1
var before := PackedFloat32Array()
var max_build := 0.0
var max_follow := 0.0


func _init() -> void:
	top = Node3D.new()
	get_root().add_child(top)
	top.add_child(World.new())


func _check(cond: bool, what: String) -> void:
	print(("ok    " if cond else "FAIL  ") + what)
	if not cond:
		ok = false


func _physics_process(dt: float) -> bool:
	f += 1
	if f < 2:
		return false
	if stage == 0:
		pw = PieceWorld.new()
		pw.threaded = false
		top.add_child(pw)
		pw.build(top.get_child(0), Buildings.layout(1))
		for k in pw.structures.size():
			pw.dirty[k] = true
		pw.check_support()
		ov = Overlays.new()
		top.add_child(ov)
		ov.set_world(pw)
		_check(ov.boxes.multimesh.instance_count == 0 and not ov.boxes.visible, "off to begin with, nothing drawn")
		var times := []
		for m in Overlays.MODES:
			if m == "off":
				continue
			ov.set_mode(m)
			times.append("%s %.1f ms" % [m, ov.last_build_ms])
			var count := ov.boxes.multimesh.instance_count
			_check(count > 500 and ov.boxes.visible and ov.drawn.size() == count, "%s draws the standing structure (%d boxes)" % [m, count])
			if m == "paths":
				_check(ov.lines.multimesh.instance_count > 500 and ov.lines.visible, "load paths draw %d lines" % ov.lines.multimesh.instance_count)
			else:
				_check(ov.lines.multimesh.instance_count == 0, "%s draws no lines" % m)
			_check(Overlays.legend(m).size() >= 3, "%s has a legend" % m)
		print("rebuild time per mode on the classic block (%d pieces): %s" % [pw.pieces.size(), ", ".join(times)])
		_paths_reach_ground()
		# Stress before the cut, then a ground column of the hotel taken out.
		ov.set_mode("stress")
		before = (pw.solver.shown().util as PackedFloat32Array).duplicate()
		var H: Vector2 = Buildings.SITES.hotel
		var cols := pw.ground_columns("hotel", func(p): return absf(p.pos.z - H.y) < 3.0 and absf(p.pos.x - H.x) < 4.0, 1)
		_check(cols.size() == 1, "found a ground column in the middle of the hotel")
		if cols.is_empty():
			quit(1)
			return true
		cut = cols[0]
		var colour_before := _colour_near(cut)
		pw.destroy(cut)
		pw.check_support()
		ov.set_mode("stress")
		_stress_rises(colour_before)
		ov.set_mode("joints")
		# A heavier cut, the hotel's whole south side, to watch something come down in the supports overlay.
		var r := _range("hotel")
		for i in range(r[0], r[0] + r[1]):
			var p: Structure.Piece = pw.pieces[i]
			if pw._still(i) and p.bearing and p.pos.y > 0.0 and p.pos.y < 3.9 and p.pos.z > H.y - 2.2:
				pw.destroy(i)
		stage = 1
		return false
	if stage == 1:
		t += dt
		max_build = maxf(max_build, ov.last_build_ms)
		max_follow = maxf(max_follow, ov.last_follow_ms)
		if t < WATCH:
			return false
		print("while the hotel comes down (supports overlay): rebuild up to %.1f ms, following %d falling pieces up to %.1f ms a frame" % [max_build, ov._falling.size(), max_follow])
		_check(ov.boxes.multimesh.instance_count > 0, "the supports overlay still draws during the collapse")
		ov.set_mode("off")
		_check(ov.boxes.multimesh.instance_count == 0 and ov.lines.multimesh.instance_count == 0 and not ov.boxes.visible and not ov.lines.visible, "turned off, nothing is drawn")
		ov._process(0.5)
		_check(ov.boxes.multimesh.instance_count == 0, "and nothing comes back while it is off")
		quit(0 if ok else 1)
		return true
	return false


## The worst colour among the standing pieces near piece c, as [piece -> green channel].
func _colour_near(c: int) -> Dictionary:
	var out := {}
	var at: Vector3 = pw.pieces[c].pos
	for k in ov.drawn.size():
		var i := ov.drawn[k]
		if i == c:
			continue
		var p: Structure.Piece = pw.pieces[i]
		if Vector2(p.pos.x - at.x, p.pos.z - at.z).length() < 7.0 and p.pos.y < 9.0:
			out[i] = ov.colour_at(k)
	return out


## A piece beside the cut that was green (working under half its capacity) has turned toward red.
func _stress_rises(colour_before: Dictionary) -> void:
	var after: PackedFloat32Array = pw.solver.shown().util
	var best := -1
	var rise := 0.0
	for k in ov.drawn.size():
		var i := ov.drawn[k]
		if not colour_before.has(i) or before[i] >= 0.5:
			continue
		var c: Color = ov.colour_at(k)
		var was: Color = colour_before[i]
		# Toward red: more red than green, or at least the green going down and red going up.
		var d := (c.r - c.g) - (was.r - was.g)
		if d > rise:
			rise = d
			best = i
	print("near the cut: %d pieces, best rise %.2f" % [colour_before.size(), rise])
	if best >= 0:
		print("beside the cut: piece %d (%s) went from %.0f%% to %.0f%% of its capacity" % [best, pw.pieces[best].mat, before[best] * 100.0, after[best] * 100.0])
	_check(best >= 0 and rise > 0.3 and after[best] > before[best] + 0.15, "a piece beside the cut column goes from green toward red")


## Every load path, followed piece to piece, ends on a piece that stands on the ground.
func _paths_reach_ground() -> void:
	ov.set_mode("paths")
	var to := {}
	for k in ov.path_from.size():
		to[ov.path_from[k]] = ov.path_to[k]
	var bad := 0
	var longest := 0
	for start in to:
		var i: int = start
		var steps := 0
		while to.has(i) and to[i] >= 0 and steps < 2000:
			i = to[i]
			steps += 1
		longest = maxi(longest, steps)
		var p: Structure.Piece = pw.pieces[i]
		if not to.has(i) or to[i] >= 0 or not (p.anchored or p.bolted):
			bad += 1
	print("load paths: %d pieces, the longest %d steps down to the ground" % [to.size(), longest])
	_check(to.size() > 500 and bad == 0, "every load path leads to the ground (%d that don't)" % bad)
	# The pieces left without a path are few: most of the structure has one.
	_check(to.size() > ov.drawn.size() * 0.8, "most standing pieces have a load path (%d of %d)" % [to.size(), ov.drawn.size()])


func _range(name: String) -> Array:
	var base := 0
	for s in pw.structures:
		if s.name == name:
			return [base, s.pieces.size()]
		base += s.pieces.size()
	return [0, 0]
