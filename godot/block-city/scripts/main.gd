extends Node3D
## Block City: Lathe's demolition stress test, in Godot 4. A city block late on a hazy afternoon, every building made of
## pieces that Jolt physics can knock down.
##
## Controls: hold the right mouse button and use WASD (Q/E down/up, Shift faster) to fly; left click puts a charge where
## the cross-hair points (up to 8); B sets them all off; R builds the block again; G turns the settings beyond the web
## version (bounced light and volumetric dust) on and off; F1 hides the help.
##
## Screenshots without a window: godot --path godot/block-city -- --capture <folder> [--shot hotel] [--classic]

const MAX_CHARGES := 8

var world: World
var pieces: PieceWorld
var fx: Fx
var fragments: Fragments
var cables: Cables
var cam: Camera3D
var grade: ColorRect
var help: Label
var charges: Array = []      # [position, marker]
var detail := 1
var beyond := true
var yaw := 0.0
var pitch := 0.0
var capture_dir := ""
var shot := "hotel"
var frame := 0
var detonated_at := -1
var schedule := {}           # frame -> file name


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		match args[i]:
			"--capture": capture_dir = args[i + 1]
			"--shot": shot = args[i + 1]
			"--classic": beyond = false
			"--detail": detail = int(args[i + 1])
	world = World.new()
	add_child(world)
	fx = Fx.new()
	add_child(fx)
	fx.setup(world)
	fragments = Fragments.new()
	add_child(fragments)
	fragments.setup(world)
	build()
	cam = Camera3D.new()
	cam.fov = 55
	cam.near = 0.3
	cam.far = 900
	add_child(cam)
	_make_overlay()
	set_beyond(beyond)
	place_camera(shot)
	if capture_dir != "":
		DirAccess.make_dir_recursive_absolute(capture_dir)
		Engine.max_fps = 0
		schedule = {40: "before", 40 + 36: "blast-06s", 40 + 72: "collapse-12s", 40 + 150: "collapse-25s", 40 + 300: "settled-5s"}
		help.visible = false


func build() -> void:
	if pieces:
		pieces.queue_free()
	if cables:
		cables.queue_free()
	for c in charges:
		c[1].queue_free()
	charges.clear()
	pieces = PieceWorld.new()
	add_child(pieces)
	pieces.build(world, Buildings.layout(detail))
	pieces.threaded = capture_dir == ""
	pieces.piece_destroyed.connect(func(_i, pos, size, mat, vel, debris):
		fx.burst(pos, size, mat, vel, debris)
		fragments.smash(pos, size, mat, vel, debris))
	pieces.hinge_torn.connect(func(pos): fx.impact(pos, "concrete", 3.0))
	cables = Cables.new()
	add_child(cables)
	cables.build(pieces)


func set_beyond(on: bool) -> void:
	beyond = on
	world.set_beyond(on)
	fx.volumes = on


func place_camera(which: String) -> void:
	var H: Vector2 = Buildings.SITES.hotel
	var at := Vector3(H.x + 15, 13.0, H.y + 38)
	var look := Vector3(H.x - 1, 9.0, H.y)
	if which == "street":
		at = Vector3(H.x + 16, 1.7, H.y + 30)
		look = Vector3(H.x, 6, H.y)
	elif which == "orbit":
		var yw := atan2(14.0, 30.0)
		at = Vector3(H.x + sin(yw) * cos(0.3) * 48, 8 + sin(0.3) * 48, H.y + cos(yw) * cos(0.3) * 48)
		look = Vector3(H.x, 8, H.y)
	cam.position = at
	cam.look_at(look)
	yaw = cam.rotation.y
	pitch = cam.rotation.x


func _make_overlay() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	grade = ColorRect.new()
	grade.set_anchors_preset(Control.PRESET_FULL_RECT)
	grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gm := ShaderMaterial.new()
	gm.shader = load("res://shaders/grade.gdshader")
	grade.material = gm
	layer.add_child(grade)
	help = Label.new()
	help.position = Vector2(16, 12)
	help.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	help.text = "Right mouse + WASD fly · click: charge · B: blast · R: rebuild · G: beyond-web settings · F1: hide"
	layer.add_child(help)


## The scripted hotel demolition: charges at the foot of the front and middle columns.
func script_hotel() -> void:
	var H: Vector2 = Buildings.SITES.hotel
	# The five columns along the front and the three in the middle of the building, as a demolition crew would.
	var cols := pieces.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 5)
	cols += pieces.ground_columns("hotel", func(p): return absf(p.pos.z - H.y) < 1 and absf(p.pos.x - H.x) < 5, 3)
	for i in cols:
		var p: Structure.Piece = pieces.pieces[i]
		var out := 1.0 if p.pos.z > H.y else -1.0
		add_charge(Vector3(p.pos.x, p.pos.y, p.pos.z + out * (p.size.z / 2 + 0.3)))


func add_charge(at: Vector3) -> void:
	if charges.size() >= MAX_CHARGES:
		return
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.35, 0.25, 0.2)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.12, 0.08)
	mat.emission_enabled = true
	mat.emission = Color(1, 0.15, 0.1)
	mat.emission_energy_multiplier = 1.5
	b.material = mat
	m.mesh = b
	m.position = at
	add_child(m)
	charges.append([at, m])


func detonate() -> void:
	for c in charges:
		fx.charge(c[0])
		c[1].queue_free()
	for c in charges:
		pieces.blast(c[0])
		fragments.blast(c[0])
	charges.clear()
	detonated_at = frame


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		yaw -= e.relative.x * 0.003
		pitch = clampf(pitch - e.relative.y * 0.003, -1.5, 1.5)
		cam.rotation = Vector3(pitch, yaw, 0)
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var from := cam.project_ray_origin(e.position)
		var to := from + cam.project_ray_normal(e.position) * 300
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
		if hit:
			add_charge(hit.position + hit.normal * 0.15)
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_B: detonate()
			KEY_R: build()
			KEY_G: set_beyond(not beyond)
			KEY_F1: help.visible = not help.visible


func _process(dt: float) -> void:
	frame += 1
	if capture_dir != "":
		_capture_step()
		return
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		var v := Vector3(
			float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
			float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q)),
			float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
		var speed := 30.0 if Input.is_key_pressed(KEY_SHIFT) else 9.0
		cam.position += cam.global_basis * v * speed * dt


func _capture_step() -> void:
	if frame == 30:
		script_hotel()
	if frame == 40 + 2:
		detonate()
	if schedule.has(frame):
		_save(schedule[frame])
	if frame > schedule.keys().max() + 2:
		get_tree().quit()


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s-%s%s.png" % [capture_dir, shot, name, "" if beyond else "-classic"]
	img.save_png(path)
	print("saved ", path, " frame ", frame, " freed ", pieces.stats.freed, " destroyed ", pieces.stats.destroyed)
