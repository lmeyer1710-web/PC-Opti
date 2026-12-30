class_name PerfClock
extends Node
## Times what happens between the scripts' physics steps and the next thing a script runs: the physics engine's own step
## (Jolt), moving the bodies' results back, and the scene tree's bookkeeping. Two of these go in the tree for a timing
## run: one that runs first (in physics and in the frame) and one that runs last in physics.

static var _last_end := 0
var first := true


static func make(first_one: bool) -> PerfClock:
	var c := PerfClock.new()
	c.first = first_one
	c.process_physics_priority = -1000000 if first_one else 1000000
	c.process_priority = -1000000
	c.set_process(first_one)
	return c


func _physics_process(_dt: float) -> void:
	if first:
		_close()
	else:
		_last_end = Time.get_ticks_usec()


func _process(_dt: float) -> void:
	_close()


func _close() -> void:
	if _last_end > 0:
		Perf.add("engine.step", Time.get_ticks_usec() - _last_end)
		_last_end = 0
