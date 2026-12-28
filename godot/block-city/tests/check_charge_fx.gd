extends SceneTree
## Checks what two charges going off look like: each one gives a quick pop of light and grey dust puffs at its base,
## with no flame, and the flash lights it makes are gone again within half a second. The fire particles stay for
## wood that catches alight later, so the charges must not use them. Exits with an error code if not.

const SPOTS: Array[Vector3] = [Vector3(0, 0.5, 0), Vector3(3, 0.5, 0)]

var f := 0
var holder: Node3D
var world: World
var fx: Fx
var lights: Array = []
var fire_before := 0
var dust_before := 0
var dust_at_once := 0
var fired_at := 0.0
var bad := false


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)
	fx = Fx.new()
	holder.add_child(fx)
	fx.setup(world)


func _count(p: GPUParticles3D) -> int:
	return fx.emitted.get(p, 0)


func _fail(why: String) -> void:
	push_error(why)
	bad = true


func _process(_d: float) -> bool:
	f += 1
	if f == 2:
		fire_before = _count(fx.fire)
		dust_before = (_count(fx.dust) + _count(fx.roll))
		fx.charges(SPOTS)
		fired_at = fx.clock
		dust_at_once = (_count(fx.dust) + _count(fx.roll)) - dust_before
		for e in fx.flashes:
			lights.append(e[0])
		var pops := _count(fx.pop)
		print("at once: %d flash lights, %d pop dots, %d dust puffs, %d fire particles" % [lights.size(), pops, dust_at_once, _count(fx.fire) - fire_before])
		if lights.is_empty():
			_fail("the charges made no flash of light")
		for l in lights:
			if not (l is OmniLight3D) or not (l as OmniLight3D).is_inside_tree():
				_fail("a flash light is not in the scene")
		if pops < SPOTS.size():
			_fail("the charges made no pop of light")
		if dust_at_once < SPOTS.size() * 20:
			_fail("the charges threw too little dust round their base")
		return false
	if f < 3 or fx.clock - fired_at < 0.55:
		return false
	var dust_later := (_count(fx.dust) + _count(fx.roll)) - dust_before - dust_at_once
	var fire_used := _count(fx.fire) - fire_before
	var left := 0
	for l in lights:
		if is_instance_valid(l) and (l as Node).is_inside_tree():
			left += 1
	print("after %.2f s: %d more dust puffs rolled out, %d fire particles, %d flash lights left, %d still listed" % [fx.clock - fired_at, dust_later, fire_used, left, fx.flashes.size()])
	if fire_used > 0:
		_fail("the charges threw fire particles")
	if dust_later <= 0:
		_fail("no slower grey puffs followed the pop")
	if left > 0 or not fx.flashes.is_empty():
		_fail("a flash light was still there half a second after the charges")
	quit(1 if bad else 0)
	return true
