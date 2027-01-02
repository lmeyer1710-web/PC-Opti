extends SceneTree
## Watches one building after a cut: every half second, how much of it still stands, is moving as sections or
## toppling masses, or has turned to rubble, how far it leans, and (live structures) how its blocks and joints hold.
##   CHECK=frame|classic BLOCK_CITY_LIVE=1 BUILDING="hotel" GH=4.2 CUT=south|half|corner|mid|z ZOFF=-2.5 RUN=8
##   SECOND=1.5 (cut the rest of the ground storey then) TOPPLE_DEBUG=1 LIVE_DEBUG=1
##   godot --headless --path godot/block-city --script res://tools/live_probe.gd

var top: Node3D
var pw: PieceWorld
var f := 0
var t := 0.0
var hr := []
var last_fail := 0
var upper := PackedInt32Array()
var roof := -1
var c0 := Vector3.ZERO
var max_lean := 0.0
var BNAME := OS.get_environment("BUILDING") if OS.get_environment("BUILDING") != "" else "hotel"
var SITE: String = {"hotel": "hotel", "glass tower": "glass", "garage": "garage", "church": "church", "warehouse": "warehouse"}[BNAME]
var GH := float(OS.get_environment("GH")) if OS.get_environment("GH") != "" else 4.2
var second_done := false

func _init() -> void:
	top = Node3D.new()
	get_root().add_child(top)
	top.add_child(World.new())

func _physics_process(dt: float) -> bool:
	f += 1
	if f < 2:
		return false
	var H: Vector2 = Buildings.SITES[SITE]
	var cut := OS.get_environment("CUT")
	if pw == null:
		PieceWorld.check_kind = OS.get_environment("CHECK") if OS.get_environment("CHECK") != "" else "frame"
		pw = PieceWorld.new()
		pw.threaded = false
		top.add_child(pw)
		pw.build(top.get_child(0), Buildings.layout(1))
		print("check: ", pw.check_in_use(), " live: ", pw.live != null)
		if pw.live != null:
			print("live blocks %d joints %d contacts %d" % [pw.live.stats.blocks, pw.live.stats.joints, pw.live.stats.contacts])
		pw.solver.debug_tip = OS.get_environment("TOPPLE_DEBUG") != ""
		var hi := -INF
		var r0 := _range(BNAME)
		for i in range(r0[0], r0[0] + r0[1]):
			var p: Structure.Piece = pw.pieces[i]
			if p.pos.y > GH + 0.5 and not pw.interior[i] and p.mat != "glass":
				upper.append(i)
				if p.pos.y > hi and p.size.y <= 0.6 and minf(p.size.x, p.size.z) >= 0.8:
					hi = p.pos.y
					roof = i
		c0 = _com()
		hr = _range(BNAME)
		for i in range(hr[0], hr[0] + hr[1]):
			var p: Structure.Piece = pw.pieces[i]
			if pw._still(i) and p.pos.y > 0.0 and p.pos.y < GH - 0.3:
				var take := false
				match cut:
					"half": take = p.pos.z > H.y - 2.2 and p.pos.x < H.x
					"corner": take = p.pos.z > H.y - 2.2 and p.pos.x < H.x - 4.0
					"mid": take = p.pos.z > H.y - 6.0
					"z": take = p.pos.z > H.y + float(OS.get_environment("ZOFF"))
					_: take = p.pos.z > H.y - 2.2
				if take:
					pw.destroy(i)
		return false
	t += dt
	if OS.get_environment("SECOND") != "" and not second_done and t >= float(OS.get_environment("SECOND")):
		second_done = true
		for i in range(hr[0], hr[0] + hr[1]):
			var p: Structure.Piece = pw.pieces[i]
			if pw._still(i) and p.pos.y > 0.0 and p.pos.y < GH - 0.3:
				pw.destroy(i)
	if OS.get_environment("OVER") != "" and pw.pending.size() > 50 and not get_meta("shown", false):
		set_meta("shown", true)
		var h := {}
		for i in pw.pending:
			var p: Structure.Piece = pw.pieces[i]
			var sv = pw.solver
			var why := "crush" if sv.crush_r[i] > 1.0 else ("bend" if sv.bend_r[i] > 1.0 else ("shear" if sv.shear_r[i] > 1.0 else ("tension" if sv.tension_r.has(i) else "?")))
			var key := "%s/%s/%s" % [p.role, p.mat, why]
			h[key] = h.get(key, 0) + 1
		print("overloaded: ", h)
	if pw.solver.result.size() != last_fail or int(t / 0.5) != int((t - dt) / 0.5):
		last_fail = pw.solver.result.size()
		var still := 0
		var hard := 0
		var mov := 0
		for i in range(hr[0], hr[0] + hr[1]):
			if not pw.alive[i]: continue
			if pw._still(i): still += 1
			elif pw.hardened[i]: hard += 1
			else: mov += 1
		var lean := pw.transform_of(roof).basis.y.angle_to(Vector3.UP)
		max_lean = maxf(max_lean, lean)
		print("    lean %.0f deg (max %.0f), upper centre moved %s, upper alive %d" % [rad_to_deg(lean), rad_to_deg(max_lean), _com() - c0, _alive_upper()])
		if pw.live != null:
			print("    live: ", pw.live.census(_owner(BNAME)), " awake ", pw.live.stats.awake, " check %.2f ms (peak %.2f) torn %d yielded %d crushed %d hinged %d let go %d handed %d" % [pw.live.stats.check_ms, pw.live.stats.check_ms_peak, pw.live.stats.torn, pw.live.stats.yielded, pw.live.stats.crushed, pw.live.stats.hinged, pw.live.stats.let_go, pw.live.stats.handed])
		print("t %.2f " % t + BNAME + (" still %d moving %d hardened %d | clusters %d toppled %d freed %d destroyed %d pending %d last-fail %d check %.0fms" % [still, mov, hard, pw.active.size(), pw.stats.toppled, pw.stats.freed, pw.stats.destroyed, pw.pending.size(), last_fail, pw._last_check_ms]))
	if t < float(OS.get_environment("RUN") if OS.get_environment("RUN") != "" else "8"):
		return false
	var wr := _range("warehouse")
	var wf := 0
	for i in range(wr[0], wr[0] + wr[1]):
		if not pw._still(i): wf += 1
	print("end: max lean %.0f deg, upper centre moved %s, warehouse pieces off %d" % [rad_to_deg(max_lean), _com() - c0, wf])
	quit(0)
	return true

func _com() -> Vector3:
	var m := 0.0
	var c := Vector3.ZERO
	for i in upper:
		if pw.alive[i]:
			c += pw.transform_of(i).origin * pw.pieces[i].mass
			m += pw.pieces[i].mass
	return c / maxf(m, 1e-6)

func _alive_upper() -> int:
	var n := 0
	for i in upper:
		if pw.alive[i]: n += 1
	return n

func _owner(name: String) -> int:
	for k in pw.structures.size():
		if pw.structures[k].name == name:
			return k
	return -1

func _range(name: String) -> Array:
	var base := 0
	for s in pw.structures:
		if s.name == name:
			return [base, s.pieces.size()]
		base += s.pieces.size()
	return [0, 0]
