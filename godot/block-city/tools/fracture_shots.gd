extends SceneTree
## Close-up pictures of members breaking where they gave (Fragments.local_break), for checking by eye. A small yard of
## test members stands on the street, away from the city (quick to draw even without a graphics card): a concrete
## frame (two columns on footings, a beam and a slab), a timber frame (two posts and a beam), a brick pier and a concrete
## slab on four posts. Each is pictured standing cracked where it is giving, then just after it breaks there and a few
## seconds on. Needs a window (xvfb-run on a machine without a screen) and a fixed frame rate:
##
##   xvfb-run -s "-screen 0 1920x1080x24" godot --path godot/block-city --resolution 1280x720 --fixed-fps 60 \
##       --script res://tools/fracture_shots.gd -- <folder> [--old] [--dusty] [--only column,timber,brick,slab]
##
## --old breaks them up whole, the way they broke before local breaks, for comparison. The dust clouds a break throws up
## are cleared before each picture (in a close-up they hide everything) unless --dusty is given; grit, chips and
## chunks stay.

var out := "user://fracture-shots"
var old := false
var dusty := false
var only: Array = []
var world: World
var pw: PieceWorld
var frags: Fragments
var fx: Fx
var cam: Camera3D
var frame := 0
var queue: Array = []        # ["do", Callable] | ["steps", n] | ["shot", name]
var wait := 0
var cur := ""
var named := {}              # name -> piece index
## Between pictures the window is drawn this small, so a software renderer spends its time on the pictures.
const SMALL := Vector2i(96, 54)
var full := Vector2i(1280, 720)

const AT := Vector3(60, 0, 60)   # out on the square's far side, clear of the buildings


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and not (args[0] as String).begins_with("--"):
		out = args[0]
	old = args.has("--old")
	dusty = args.has("--dusty")
	var k := args.find("--only")
	if k >= 0 and k + 1 < args.size():
		only = Array((args[k + 1] as String).split(","))
	DirAccess.make_dir_recursive_absolute(out)
	world = World.new()
	root.add_child(world)


## The yard: one structure of test members, every piece of them a real piece with its role.
func _rig() -> Structure:
	var b := Structure.Builder.new(Vector2(AT.x, AT.z), 900000)
	# A: a concrete frame, two 3 m columns (one piece each) on footings, a beam across their heads, a slab on it.
	b.with_mat("concrete", func():
		Members.footing(b, -0.45, -0.45, 0.9, 0.9, 0.6)
		Members.footing(b, 3.55, -0.45, 0.9, 0.9, 0.6)
		Members.column(b, -0.25, 0.0, -0.25, 0.5, 3.0, 0.5, 1)
		Members.column(b, 3.75, 0.0, -0.25, 0.5, 3.0, 0.5, 1)
		Members.beam(b, true, -0.25, 4.25, 0.0, 3.5, 0.5, 0.5, "cast")
		Members.deck(b, -0.5, -1.0, 5.0, 2.0, 3.5, 0.22, 1, 1), true)
	named.column = 2
	# B: a timber frame: two posts and a beam on them.
	b.with_mat("wood", func():
		Members.column(b, 8.0, 0.0, -0.1, 0.2, 2.6, 0.2, 1, "nailed")
		Members.column(b, 11.0, 0.0, -0.1, 0.2, 2.6, 0.2, 1, "nailed")
		Members.beam(b, true, 8.0, 11.2, 0.0, 2.9, 0.3, 0.2, "nailed"), true)
	named.timber = b.pieces.size() - 1
	# C: a brick pier, one piece 2.6 m high.
	b.with_mat("brick", func():
		Members.member(b, "bearing_wall", func(): b.box("block", 14.0, 0.0, -0.25, 0.75, 2.6, 0.5)), true)
	named.brick = b.pieces.size() - 1
	# D: a concrete slab on four posts, to be punched through.
	b.with_mat("concrete", func():
		for p in [Vector2(18.0, -1.5), Vector2(21.6, -1.5), Vector2(18.0, 1.1), Vector2(21.6, 1.1)]:
			Members.column(b, p.x, 0.0, p.y, 0.4, 2.2, 0.4, 1)
		Members.deck(b, 17.9, -1.6, 4.2, 3.2, 2.2, 0.25, 1, 1), true)
	named.slab = b.pieces.size() - 1
	return b.finish("rig", "Test members")


func _setup() -> void:
	pw = PieceWorld.new()
	root.add_child(pw)
	var list: Array[Structure] = [_rig()]
	pw.build(world, list)
	pw.threaded = false
	frags = Fragments.new()
	root.add_child(frags)
	frags.setup(world)
	fx = Fx.new()
	root.add_child(fx)
	fx.setup(world)
	fx.steady = true
	fx.pw = pw
	fx.frags = frags
	frags.pw = pw
	frags.local_breaks = not old
	pw.crush_locally = not old
	pw.piece_destroyed.connect(func(_i, pos, size, mat, vel, debris):
		fx.burst(pos, size, mat, vel, debris)
		frags.smash(pos, size, mat, vel, debris))
	frags.crumbled.connect(fx.grit_burst)
	frags.flung.connect(fx.streak)
	pw.support_gone.connect(func(boxes): frags.wake_boxes(boxes))
	cam = Camera3D.new()
	cam.fov = 48
	cam.near = 0.05
	root.add_child(cam)
	cam.make_current()
	# Column A, broken near its foot by a blow from in front (the bars bow out the way it pushed).
	_member("column", Vector3(-0.2, 1.1, 3.3), Vector3(0.0, 0.8, 0.0), Vector3(0, -0.85, 0), Vector3(0, -1.0, -1.5))
	_member("timber", Vector3(9.6, 1.9, 2.6), Vector3(9.6, 2.7, 0.0), Vector3(0.1, 0, 0), Vector3(0, -2.0, 0))
	_member("brick", Vector3(15.1, 1.5, 2.6), Vector3(14.37, 1.3, 0.0), Vector3(0, 0.1, 0), Vector3(0, 0, -3.0))
	_member("slab", Vector3(19.8, 0.9, 3.0), Vector3(19.9, 2.2, 0.0), Vector3(0.2, 0, 0.1), Vector3(0, -6.0, 0))
	queue.append(["do", func(): quit(0)])


## Pictures of the named member: cracked where it is giving (`gave`, from its centre), then just after and three seconds
## after it breaks there, thrown with `vel`; the camera at `eye` looking at `look` (both from the yard's corner).
func _member(name: String, eye: Vector3, look: Vector3, gave: Vector3, vel: Vector3) -> void:
	if not only.is_empty() and not only.has(name):
		return
	var i: int = named[name]
	queue.append(["do", func():
		cam.global_transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), AT + eye)
		pw.damage[i] = 0.45
		pw._set_hot(i, gave)
		pw._show_damage(i)])
	queue.append(["steps", 20])
	queue.append(["shot", "%s-0-cracked" % name])
	queue.append(["do", func():
		pw.hot_at[i] = gave
		pw.destroy(i, vel, 1.0)])
	queue.append(["steps", 24])
	queue.append(["do", _clear_air])
	queue.append(["shot", "%s-1-break-04s" % name])
	queue.append(["steps", 150])
	queue.append(["do", _clear_air])
	queue.append(["shot", "%s-2-after-3s" % name])


## Takes away the dust clouds and haze a break left (not the grit, the chips or the chunks).
func _clear_air() -> void:
	if dusty:
		return
	for p in fx.pockets:
		(p[0] as Node).queue_free()
	fx.pockets.clear()
	fx.dust.restart()
	fx.roll.restart()
	world.dust_haze = 0.0


func _process(_dt: float) -> bool:
	frame += 1
	if frame == 2:
		full = root.size
		_setup()
		root.size = SMALL
	if frame < 3:
		return false
	if wait > 0:
		wait -= 1
		return false
	if cur != "":
		root.get_texture().get_image().save_png("%s/%s.png" % [out, cur])
		print("saved ", cur)
		cur = ""
		Engine.time_scale = 1.0
		root.size = SMALL
	while not queue.is_empty():
		var q: Array = queue.pop_front()
		match q[0]:
			"do":
				(q[1] as Callable).call()
			"steps":
				wait = q[1]
				return false
			"shot":
				# A few frames with time all but stopped, so the light and the haze settle on the picture.
				cur = q[1]
				root.size = full
				Engine.time_scale = 0.02
				wait = 6
				return false
	return false
