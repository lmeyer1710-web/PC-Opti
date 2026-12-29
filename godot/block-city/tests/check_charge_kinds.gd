extends SceneTree
## Checks that every charge kind does what its card says, each on a freshly built classic block, one charge on the
## outer face of the hotel's first front ground column:
##   push kinds (standard, cutter, breaker, shove)  break or free something right by the charge
##   ram       what it frees flies one way, away from the charge, through the column; little behind it moves
##   pull      what it frees flies in towards the charge, not out
##   crack     nothing but glass is broken or knocked loose by the charge itself, and pieces round it are cracked
##   weaken    nothing breaks at first; the piece it sits on is worn through before WEAKEN_TIME + 1 s
##   repeater  goes off three times, ECHO_GAP apart, from one placed charge, and is listed once in history
## Also prints how long each kind's blast() took, for the frame cost. Exits with an error code if any check fails.

const KINDS := ["standard", "cutter", "breaker", "shove", "ram", "pull", "crack", "weaken", "repeater"]

var holder: Node3D
var world: World
var pw: PieceWorld
var rig: Charges
var fails := 0
var k := -1              # which kind is being checked
var phase := 0
var wait := 0
var at := Vector3.ZERO
var into := Vector3.ZERO   # from the charge to the column it sits on, flat
var target := -1           # the solid piece nearest the charge
var hit: Array = []        # pieces the blast broke or freed
var broke := 0
var freed := 0
var timings := {}
var repeat_batches: Array = []
var repeat_broken: Array = []
var repeat_t := 0.0
var until_physics := 0     # physics step to wait for before the next phase (the weakener works in physics time)


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _fail(msg: String) -> void:
	push_error(msg)
	fails += 1


func _build() -> void:
	if pw:
		pw.queue_free()
	pw = PieceWorld.new()
	holder.add_child(pw)
	pw.build(world, Buildings.layout(1))
	var H: Vector2 = Buildings.SITES.hotel
	var i: int = pw.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 1)[0]
	var p: Structure.Piece = pw.pieces[i]
	at = Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3)
	# A first blast far from everything builds the blast grid, so the timings below are what a charge costs in play.
	pw.blast(Vector3(0, -60, 0))
	into = Vector3(0, 0, -1)
	target = i


## Fires one charge of the current kind straight into the pieces (as main.gd's _set_off does for each charge due),
## and notes what it broke and what it freed.
func _blast(kind: String) -> void:
	var was_alive := pw.alive.duplicate()
	var was_moving := pw.moving.duplicate()
	var t0 := Time.get_ticks_usec()
	pw.blast(at, 1.0, kind)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	timings[kind] = maxf(timings.get(kind, 0.0), ms)
	for i in pw.pieces.size():
		if was_alive[i] and not pw.alive[i]:
			broke += 1
			hit.append(i)
		elif was_alive[i] and pw.alive[i] and pw.moving[i] and not was_moving[i]:
			freed += 1
			hit.append(i)


func _solid(list: Array) -> Array:
	return list.filter(func(i): return pw.pieces[i].mat != "glass")


func _process(_d: float) -> bool:
	if k < 0 or phase == 0:
		k += 1
		if k >= KINDS.size():
			return _finish()
		_build()
		hit.clear()
		broke = 0
		freed = 0
		phase = 1
		wait = 2
		return false
	if wait > 0:
		wait -= 1
		return false
	if Engine.get_physics_frames() < until_physics:
		return false
	var kind: String = KINDS[k]
	match phase:
		1:
			if kind == "repeater":
				_start_repeater()
				phase = 10
				return false
			_blast(kind)
			phase = 2
			wait = 3
			return false
		2:
			_check(kind)
			if kind == "weaken":
				phase = 3
				until_physics = Engine.get_physics_frames() + int((Charges.WEAKEN_TIME + 1.0) * 60.0)
			else:
				phase = 0
			return false
		3:
			# Worn through: broken up, or (reinforced concrete, whose bars hold it until they yield, then let it go all
			# at once) given way under its load and fallen.
			if pw.alive[target] and pw._still(target):
				_fail("weaken: the piece it sat on was still standing %.1f s later (damage %.2f)" % [Charges.WEAKEN_TIME + 1.0, pw.damage[target]])
			else:
				print("weaken: piece worn through within %.1f s" % (Charges.WEAKEN_TIME + 1.0))
			phase = 0
			return false
		10:
			_step_repeater()
			return false
	return false


func _check(kind: String) -> void:
	var solid := _solid(hit)
	print("%s: %d broken, %d freed (%d solid), blast %.2f ms" % [kind, broke, freed, solid.size(), timings.get(kind, 0.0)])
	match Charges.mode_of(kind):
		"push":
			if solid.is_empty():
				_fail("%s broke and freed nothing solid by the column" % kind)
		"ram":
			_check_direction(kind, solid, into, "away from the charge")
			var behind := 0
			for i in solid:
				if (pw.transform_of(i).origin - at).dot(into) < -0.5:
					behind += 1
			if behind > solid.size() / 4:
				_fail("ram: %d of %d pieces it moved were behind the charge" % [behind, solid.size()])
		"pull":
			_check_direction(kind, solid, Vector3.ZERO, "in towards the charge")
		"crack":
			if not solid.is_empty():
				_fail("crack: broke or freed %d solid pieces itself" % solid.size())
			var cracked := 0
			for i in pw.pieces.size():
				if pw.alive[i] and pw.damage[i] > 0.05 and pw.pieces[i].pos.distance_to(at) < 6.0:
					cracked += 1
			print("crack: %d pieces cracked within 6 m" % cracked)
			if cracked < 6:
				_fail("crack: only %d pieces cracked round it" % cracked)
		"weaken":
			if broke > 0 or freed > 0:
				_fail("weaken: broke or freed %d pieces at once instead of working slowly" % (broke + freed))
			if pw.weakening.is_empty():
				_fail("weaken: nothing is being worn away")


## The freed pieces' sideways speed must mostly point the expected way: along `dir`, or (dir zero) back towards the
## charge from where each piece is.
func _check_direction(kind: String, solid: Array, dir: Vector3, what: String) -> void:
	var good := 0
	var counted := 0
	for i in solid:
		if not pw.alive[i] or not pw.moving[i]:
			continue
		var v: Vector3 = PhysicsServer3D.body_get_state(pw.bodies[i], PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		v.y = 0.0
		if v.length() < 0.5:
			continue
		counted += 1
		var want := dir if dir != Vector3.ZERO else (at - pw.transform_of(i).origin) * Vector3(1, 0, 1)
		if v.dot(want) > 0.0:
			good += 1
	print("%s: %d of %d thrown pieces go %s" % [kind, good, counted, what])
	if counted == 0:
		_fail("%s threw nothing sideways" % kind)
	elif good < counted * 0.75:
		_fail("%s: only %d of %d thrown pieces go %s" % [kind, good, counted, what])


## The repeater goes through the real charge plan (Charges), so its follow-up pops are checked where they are made.
func _start_repeater() -> void:
	rig = Charges.new()
	holder.add_child(rig)
	rig.select_kind("repeater")
	rig.add(at)
	rig.fire()
	repeat_batches.clear()
	repeat_broken.clear()
	repeat_t = 0.0


func _step_repeater() -> void:
	repeat_t += 1.0 / 60.0
	var due := rig.step(1.0 / 60.0)
	if not due.is_empty():
		repeat_batches.append(snappedf(repeat_t, 0.01))
		for c in due:
			_blast(c.kind)
		repeat_broken.append(broke + freed)
	if rig.counting():
		return
	print("repeater: pops at %s, pieces broken or freed after each %s, history %d" % [repeat_batches, repeat_broken, rig.history.size()])
	if repeat_batches.size() != 1 + Charges.ECHOES:
		_fail("repeater: went off %d times, expected %d" % [repeat_batches.size(), 1 + Charges.ECHOES])
	else:
		for n in range(1, repeat_batches.size()):
			if absf(repeat_batches[n] - repeat_batches[n - 1] - Charges.ECHO_GAP) > 0.03:
				_fail("repeater: pops %.2f s apart, expected %.2f" % [repeat_batches[n] - repeat_batches[n - 1], Charges.ECHO_GAP])
	if rig.history.size() != 1 or rig.fired_list.size() != 1:
		_fail("repeater: listed %d times in history, expected once" % rig.history.size())
	if repeat_broken.is_empty() or repeat_broken[repeat_broken.size() - 1] <= repeat_broken[0]:
		_fail("repeater: the later pops broke nothing more")
	rig.queue_free()
	phase = 0


func _finish() -> bool:
	# Every kind must also be complete for the charge panel, the inventory and the badges.
	for kind in Charges.KINDS:
		var info: Dictionary = Charges.KINDS[kind]
		for field in ["label", "power", "throw", "best", "size", "about", "icon", "mode", "color", "badge"]:
			if not info.has(field):
				_fail("%s has no %s" % [kind, field])
	if fails > 0:
		push_error("%d charge kind checks failed" % fails)
		quit(1)
	else:
		print("charge kinds: all %d behave as described" % KINDS.size())
		quit(0)
	return true
