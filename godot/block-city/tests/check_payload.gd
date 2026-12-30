extends SceneTree
## Checks that a charge's payload (Charges.PAYLOAD_DEFAULT: size, shape, mix, pulses) changes what it does, each case
## on a freshly built classic block with one charge on the outer face of the hotel's first front ground column:
##   default   an empty payload and the default one blast exactly alike (so old scenes behave as before)
##   size      a size 9 payload breaks, frees and cracks more than a size 2
##   cut       a cut reaches what lies straight ahead of it and leaves the pieces off to the side alone, more than a
##             round charge does
##   band      a band reaches a wider strip sideways than a round charge, and less far above and below
##   mix       shatter breaks more pieces outright than shove; shove throws what it frees faster
##   heave     what a heave frees flies upward faster than what a round charge frees
##   pulses    a standard charge with three pulses goes off three times, ECHO_GAP apart, listed once in history
##   collapse  one front ground column of the hotel cut with a size 2 payload brings down less of it than with size
##             9, under the classic check and, where its extension is built, the frame check (one column, so the
##             hotel doesn't come down whatever the payload: cut its whole front row and it goes either way)
## and the plan's own handling: placed charges keep the payload they were placed with, set_payload keeps values in
## range, apply_payload gives picked charges the current payload, a bigger payload draws a bigger marker.
## Exits with an error code if any check fails.

var holder: Node3D
var world: World
var pw: PieceWorld
var fails := 0
var at := Vector3.ZERO
var into := Vector3(0, 0, -1)    # from the charge into the column it sits on, flat


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _build(check := "classic") -> void:
	if pw:
		pw.queue_free()
		pw = null
		# Its physics bodies go with it at the end of the frame: wait for that before building the next block.
		await process_frame
		await process_frame
	PieceWorld.check_kind = check
	pw = PieceWorld.new()
	holder.add_child(pw)
	pw.threaded = false
	pw.build(world, Buildings.layout(1))
	var H: Vector2 = Buildings.SITES.hotel
	var i: int = pw.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 1)[0]
	var p: Structure.Piece = pw.pieces[i]
	at = Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3)


## Blasts one charge with this payload (as main.gd does: size as power, the payload itself for shape and mix) and
## returns what it did: broken and freed piece lists, the total crack damage it added, and the freed pieces' speeds.
func _blast(payload: Dictionary, kind := "standard") -> Dictionary:
	var was_alive := pw.alive.duplicate()
	var was_moving := pw.moving.duplicate()
	var was_damage := pw.damage.duplicate()
	pw.blast(at, Charges.power_of(payload), kind, payload)
	var broke: Array = []
	var freed: Array = []
	var cracked := 0.0
	var vel: Array = []
	var reached: Array = []      # broken, freed or newly cracked
	for i in pw.pieces.size():
		if was_alive[i] and not pw.alive[i]:
			broke.append(i)
		elif was_alive[i] and pw.alive[i] and pw.moving[i] and not was_moving[i]:
			freed.append(i)
			vel.append(PhysicsServer3D.body_get_state(pw.bodies[i], PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY))
		if pw.alive[i]:
			cracked += maxf(pw.damage[i] - was_damage[i], 0.0)
		if was_alive[i] and (not pw.alive[i] or (pw.moving[i] and not was_moving[i]) or pw.damage[i] > was_damage[i] + 0.01):
			reached.append(i)
	return {"broke": broke, "freed": freed, "cracked": cracked, "vel": vel, "touched": broke + freed, "reached": reached}


## Of the pieces a blast broke or freed, how many lay mostly straight ahead of the charge, how many off to the side
## (beyond 1.5 m sideways), and how many well above or below it (beyond 2 m); and of every piece it reached at all
## (cracked too), how many lie well off to the side on the charge's own storey (beyond 3.5 m, within 1.8 m of its
## height and 3 m of its face).
func _spread(r: Dictionary) -> Dictionary:
	var ahead := 0
	var side := 0
	var vertical := 0
	var level_side := 0
	for i in r.touched:
		var c: Vector3 = pw.pieces[i].pos - at
		var flat := Vector3(c.x, 0, c.z)
		if flat.length() > 0.2 and flat.normalized().dot(into) > 0.8:
			ahead += 1
		if absf(c.x) > 1.5:
			side += 1
		if absf(c.y) > 2.0:
			vertical += 1
	for i in r.reached:
		var c: Vector3 = pw.pieces[i].pos - at
		if absf(c.x) > 3.5 and absf(c.y) < 1.8 and absf(c.z) < 3.0:
			level_side += 1
	return {"ahead": ahead, "side": side, "vertical": vertical, "level_side": level_side}


func _mean(vs: Array, f: Callable) -> float:
	if vs.is_empty():
		return 0.0
	var t := 0.0
	for v in vs:
		t += f.call(v)
	return t / vs.size()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	_plan_checks()
	await _blast_checks()
	_pulse_checks()
	await _collapse_checks("classic")
	if FrameSolver.available():
		await _collapse_checks("frame")
	else:
		print("     (the frame check's extension isn't built here; the collapse check ran on the classic check only)")
	PieceWorld.check_kind = "classic"
	if fails > 0:
		push_error("%d payload checks failed" % fails)
		quit(1)
	else:
		print("all payload checks passed")
		quit(0)


func _plan_checks() -> void:
	var rig := Charges.new()
	holder.add_child(rig)
	_check(rig.payload == Charges.PAYLOAD_DEFAULT, "new charges start with the default payload")
	_check(is_equal_approx(Charges.power_of(Charges.PAYLOAD_DEFAULT), 1.0), "the default size is a standard charge's reach")
	var a := rig.add(Vector3(0, 0, 0))
	rig.set_payload("size", 9)
	rig.set_payload("shape", "cut")
	rig.set_payload("mix", 0.5)
	var b := rig.add(Vector3(2, 0, 0))
	_check(a.payload == Charges.PAYLOAD_DEFAULT, "a charge placed before keeps the payload it was placed with")
	_check(b.payload.size == 9 and b.payload.shape == "cut" and is_equal_approx(b.payload.mix, 0.5), "a charge placed after gets the new payload")
	_check(b.marker.scale.x > a.marker.scale.x * 1.2, "a bigger payload draws a bigger marker (%.2f vs %.2f)" % [b.marker.scale.x, a.marker.scale.x])
	rig.set_payload("size", 40)
	rig.set_payload("mix", -7.0)
	rig.set_payload("shape", "nonsense")
	rig.set_payload("pulses", 99)
	_check(rig.payload.size == Charges.SIZE_MAX and is_equal_approx(rig.payload.mix, -1.0) and rig.payload.shape == "cut" and rig.payload.pulses == Charges.MAX_PULSES,
		"payload values are kept in range, and an unknown shape is refused")
	rig.apply_payload([a])
	_check(a.payload == rig.payload, "Give to picked copies the whole payload onto picked charges")
	rig.set_payload("size", 3, [a])
	_check(a.payload.size == 3 and b.payload.size == 9, "a setting given with picked charges changes only theirs")
	rig.reset_payload()
	_check(rig.payload == Charges.PAYLOAD_DEFAULT, "Reset puts the payload back to the default")
	var parsed := Charges.parse_payload("size=7,shape=band,mix=-0.5,pulses=2")
	_check(parsed.size == 7 and parsed.shape == "band" and is_equal_approx(parsed.mix, -0.5) and parsed.pulses == 2, "the command line's payload is read")
	_check(Charges.describe_payload("standard", parsed) == "size 7, band, shatter 50%, 2 pulses", "a payload is described in a few words: " + Charges.describe_payload("standard", parsed))
	_check(Charges.pulses_of("repeater", {}) == Charges.ECHOES + 1 and Charges.pulses_of("weaken", {"pulses": 3}) == 1, "pulses default to the kind's own, and a weakener works once")
	# A round shape spreads evenly; a cut reaches furthest straight ahead and least behind.
	var cut := {"shape": "cut"}
	_check(is_equal_approx(Charges.shape_reach({}, Vector3(1, 0, 0), into), 1.0), "a round payload reaches alike every way")
	_check(Charges.shape_reach(cut, into, into) > 1.5 and Charges.shape_reach(cut, Vector3(1, 0, 0), into) < 0.6 and Charges.shape_reach(cut, -into, into) < 0.4,
		"a cut reaches far ahead, little to the side, least behind")
	rig.queue_free()


func _blast_checks() -> void:
	# Default: an empty payload and the default one do exactly the same.
	await _build()
	var plain := _blast({})
	await _build()
	var dflt := _blast(Charges.PAYLOAD_DEFAULT.duplicate())
	_check(plain.broke == dflt.broke and plain.freed == dflt.freed and is_equal_approx(plain.cracked, dflt.cracked),
		"the default payload blasts exactly as no payload (%d broken, %d freed)" % [plain.broke.size(), plain.freed.size()])

	# Size.
	await _build()
	var small := _blast({"size": 2})
	await _build()
	var big := _blast({"size": 9})
	print("     size 2: %d broken, %d freed, cracks %.1f; size 9: %d broken, %d freed, cracks %.1f" % [small.broke.size(),
		small.freed.size(), small.cracked, big.broke.size(), big.freed.size(), big.cracked])
	_check(big.touched.size() > small.touched.size() * 2, "a size 9 payload breaks and frees well over twice what a size 2 does")
	_check(big.cracked > small.cracked * 1.5, "a size 9 payload cracks more round it")

	# Shape: cut vs round at the same size.
	await _build()
	var round := _blast({"size": 7})
	await _build()
	var cut := _blast({"size": 7, "shape": "cut"})
	var rs := _spread(round)
	var cs := _spread(cut)
	print("     round size 7: %d touched (%d ahead, %d to the side); cut: %d touched (%d ahead, %d to the side)" % [round.touched.size(),
		rs.ahead, rs.side, cut.touched.size(), cs.ahead, cs.side])
	_check(cs.side < rs.side, "a cut leaves the pieces off to the side alone more than a round charge")
	_check(float(cs.ahead) / maxf(cut.touched.size(), 1) > float(rs.ahead) / maxf(round.touched.size(), 1),
		"more of what a cut takes lies straight ahead of it")

	# Band: wider sideways, thinner up and down.
	await _build()
	var band := _blast({"size": 7, "shape": "band"})
	var bs := _spread(band)
	print("     band size 7: %d touched (reaches %d well off to the side on its storey, %d above or below); round: reaches %d off to the side on its storey, %d above or below" % [
		band.touched.size(), bs.level_side, bs.vertical, rs.level_side, rs.vertical])
	_check(bs.level_side > rs.level_side, "a band takes a wider strip sideways along its storey than a round charge")
	_check(bs.vertical <= rs.vertical, "and no more above and below")

	# Mix: shatter vs shove.
	await _build()
	var shatter := _blast({"size": 6, "mix": -1.0})
	await _build()
	var shove := _blast({"size": 6, "mix": 1.0})
	var speed := func(v): return (v as Vector3).length()
	print("     shatter: %d broken, %d freed at %.1f m/s; shove: %d broken, %d freed at %.1f m/s" % [shatter.broke.size(),
		shatter.freed.size(), _mean(shatter.vel, speed), shove.broke.size(), shove.freed.size(), _mean(shove.vel, speed)])
	_check(shatter.broke.size() > shove.broke.size(), "shatter breaks more pieces outright than shove")
	_check(_mean(shove.vel, speed) > _mean(shatter.vel, speed) * 1.5, "shove throws what it frees much faster than shatter")

	# Heave: upward.
	await _build()
	var flat := _blast({"size": 6})
	await _build()
	var heave := _blast({"size": 6, "shape": "heave"})
	var up := func(v): return (v as Vector3).y
	print("     round: freed pieces rise at %.1f m/s; heave: %.1f m/s" % [_mean(flat.vel, up), _mean(heave.vel, up)])
	_check(_mean(heave.vel, up) > _mean(flat.vel, up) + 1.0, "a heave throws what it frees upward")


func _pulse_checks() -> void:
	var rig := Charges.new()
	holder.add_child(rig)
	rig.set_payload("pulses", 3)
	rig.add(Vector3(0, 0, 0))
	rig.fire()
	var times: Array = []
	var t := 0.0
	for n in 120:
		t += 1.0 / 60.0
		if not rig.step(1.0 / 60.0).is_empty():
			times.append(snappedf(t, 0.01))
	print("     three pulses at ", times)
	var ok := times.size() == 3
	for n in range(1, times.size()):
		ok = ok and absf(times[n] - times[n - 1] - Charges.ECHO_GAP) < 0.03
	_check(ok, "a standard charge with three pulses goes off three times, %.2f s apart" % Charges.ECHO_GAP)
	_check(rig.history.size() == 1, "and is listed once in history")
	rig.queue_free()


## One of the hotel's front ground columns cut with a small and a big payload: what comes down is the building's
## answer to what it lost, so a bigger payload (the column's neighbours broken or cracked too) brings more down.
func _collapse_checks(check: String) -> void:
	var down := {}
	for size in [2, 9]:
		await _build(check)
		var H: Vector2 = Buildings.SITES.hotel
		var hotel_n := 0
		for s in pw.structures:
			if s.name == "hotel":
				hotel_n = s.pieces.size()
		var before: int = pw.stats.freed + pw.stats.destroyed
		for i in pw.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 1):
			var p: Structure.Piece = pw.pieces[i]
			var c := Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3)
			var pl := {"size": size}
			pw.blast(c, Charges.power_of(pl), "standard", pl)
		for round in 6:
			pw.check_support()
			pw.flush_pending()
		down[size] = pw.stats.freed + pw.stats.destroyed - before
		print("     %s check, one front column cut with size %d: %d of %d hotel pieces broken or brought down" % [check, size, down[size], hotel_n])
	_check(down[9] > down[2] * 1.5, "%s check: a size 9 cut brings down well over what a size 2 does" % check)
