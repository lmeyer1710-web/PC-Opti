extends SceneTree
## Checks that a big demolition never runs away with the number of things moving, and that it all comes to rest:
## the hotel brought down by its scripted charges (front and middle ground columns), with the effects, the chunks and
## the fire running as the game runs them, for 20 s of physics. Each step it counts the physics bodies in play (pieces
## falling, chunks awake, chunks kept at all) and the debris drawn on the graphics card.
##  - chunks kept at once never pass Fragments.MAX_ALIVE;
##  - the debris pools (Fx.DEBRIS_POOL) never grow, however much is thrown;
##  - no more than Fire.MAX_BURNING pieces burn;
##  - by the end, nearly everything has settled and hardened: at most MAX_AWAKE_END pieces and chunks still awake.
## Exits with an error code if not.

const FRAMES := 1200            # physics steps: 20 s
const MAX_AWAKE_END := 40

var f := 0
var holder: Node3D
var world: World
var pw: PieceWorld
var fx: Fx
var frags: Fragments
var ld: OuterLoads
var fire: Fire
var start := 0
var peak_moving := 0
var peak_awake_chunks := 0
var peak_live := 0
var peak_burning := 0
var pools := {}


func _init() -> void:
	holder = Node3D.new()
	get_root().add_child(holder)
	world = World.new()
	holder.add_child(world)


func _process(_d: float) -> bool:
	f += 1
	if f == 2:
		fx = Fx.new()
		holder.add_child(fx)
		fx.setup(world)
		fx.steady = true
		frags = Fragments.new()
		holder.add_child(frags)
		frags.setup(world)
		fx.frags = frags
		pw = PieceWorld.new()
		holder.add_child(pw)
		pw.build(world, Buildings.layout(1))
		frags.pw = pw
		fx.pw = pw
		ld = OuterLoads.new()
		holder.add_child(ld)
		ld.fx = fx
		fire = Fire.new()
		holder.add_child(fire)
		fire.fx = fx
		fire.loads = ld
		fire.setup(fx.billow_tex)
		ld.heat_from = fire.heat_map
		ld.char_from = fire.char_map
		ld.set_world(pw)
		fire.set_world(pw)
		pw.ignited.connect(func(i): fire.ignite(i, 0.2))
		pw.piece_destroyed.connect(func(_i, pos, size, mat, vel, debris):
			fx.burst(pos, size, mat, vel, debris)
			frags.smash(pos, size, mat, vel, debris))
		pw.landed.connect(func(pos, mass, speed): fx.landing(pos, mass, speed))
		for k in fx.debris_by:
			pools[k] = (fx.debris_by[k] as GPUParticles3D).amount
		var H: Vector2 = Buildings.SITES.hotel
		var cols := pw.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 5)
		cols += pw.ground_columns("hotel", func(p): return absf(p.pos.z - H.y) < 1 and absf(p.pos.x - H.x) < 5, 3)
		var hot: Array = []
		var loud: Array = []
		for i in cols:
			var p: Structure.Piece = pw.pieces[i]
			var out := 1.0 if p.pos.z > H.y else -1.0
			var at := Vector3(p.pos.x, p.pos.y, p.pos.z + out * (p.size.z / 2 + 0.3))
			pw.blast(at)
			frags.blast(at)
			loud.append(at)
			hot.append([at, 1.0])
		fx.charges(loud)
		fire.charges(hot)
		start = Engine.get_physics_frames()
		return false
	if f < 3:
		return false
	var moving := 0
	for i in pw.moving_list:
		if pw.alive[i] and pw.moving[i]:
			moving += 1
	peak_moving = maxi(peak_moving, moving)
	peak_awake_chunks = maxi(peak_awake_chunks, frags.awake_list.size())
	peak_live = maxi(peak_live, frags.live.size())
	peak_burning = maxi(peak_burning, fire.burning.size())
	if Engine.get_physics_frames() - start < FRAMES:
		return false
	var awake_chunks := 0
	for c in frags.awake_list:
		if not c.still and (c.body as RID).is_valid():
			awake_chunks += 1
	var grew := false
	for k in fx.debris_by:
		if (fx.debris_by[k] as GPUParticles3D).amount != pools[k]:
			grew = true
	print("hotel demolition, %d s: falling pieces at most %d, awake %d at the end; chunks kept at most %d (cap %d), awake at most %d, %d at the end" % [
		FRAMES / 60, peak_moving, moving, peak_live, Fragments.MAX_ALIVE, peak_awake_chunks, awake_chunks])
	print("solid debris thrown %d into pools %s; burning at most %d (cap %d), %d fireball(s), %d caught" % [fx.debris_thrown, str(pools), peak_burning, Fire.MAX_BURNING, fire.stats.fireballs, fire.stats.ignited])
	var bad := false
	if peak_live > Fragments.MAX_ALIVE:
		push_error("more chunks kept than Fragments.MAX_ALIVE")
		bad = true
	if grew:
		push_error("the debris pools grew")
		bad = true
	if peak_burning > Fire.MAX_BURNING:
		push_error("more pieces burning than Fire.MAX_BURNING")
		bad = true
	if moving + awake_chunks > MAX_AWAKE_END:
		push_error("%d pieces and chunks still moving after %d s: the rubble should have settled" % [moving + awake_chunks, FRAMES / 60])
		bad = true
	if fx.debris_thrown < 50:
		push_error("a demolition should throw solid debris")
		bad = true
	quit(1 if bad else 0)
	return true
