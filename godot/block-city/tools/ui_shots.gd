extends SceneTree
## Saves a picture of each of the game's screens, for checking the UI by eye: the main menu, the map picker, the menu
## bar and its panels with numbered charges on the hotel, a close look at the badges, the charge panel, the demolition
## sequence (a charge picked), the inventory, the Charges and View menus open, the settings, simulation and
## performance panels, the badges with numbers and colours switched off, and the pause menu. Needs a window (run under xvfb-run on a
## machine without a screen):
##
##   xvfb-run -s "-screen 0 1920x1080x24" godot --path godot/block-city --resolution 1600x900 \
##       --script res://tools/ui_shots.gd -- <folder> [name,name,...]
##
## With names, only those screens are saved (the steps before them still run, quickly).

var main: Node3D
var out := "user://ui-shots"
var frame := 0
var steps: Array = []          # [frame, callable] in order
var step_i := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	var only: Array = args[1].split(",") if args.size() > 1 else []
	DirAccess.make_dir_recursive_absolute(out)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	var t := 12
	for s in [
		["main-menu", func(): pass],
		["map-picker", func():
			main.ui.open_picker("menu")
			main.ui.picker.set_seed(42)],
		["hud-toolbar", _play],
		["badges-close", _close_up],
		["pick-tool", _pick_tool],
		["charge-panel", func():
			main.ui.show_sequence(false)
			main.ui.toggle_panel()],
		["sequence", func():
			main.ui.toggle_panel()
			_wide()
			main.ui.show_sequence(true)
			main.ui.sequence.pick([main.rig.numbered(4)])],
		["inventory", func():
			main.ui.show_sequence(false)
			main.ui.show_inventory(true)],
		["menu-charges", func():
			main.ui.show_inventory(false)
			main.ui.menubar.open("Charges")],
		["menu-view", func(): main.ui.menubar.open("View")],
		["panels", func():
			main.ui.menubar.close_menu()
			for w in ["settings", "simulation", "performance"]:
				main.ui.desk.open(w)
			main.ui.desk.window("settings").position = Vector2(470, 120)
			main.ui.desk.window("simulation").position = Vector2(main.ui.get_viewport_rect().size.x - 400, 200)
			main.ui.desk.window("performance").position = Vector2(8, 300)],
		["labels-off", func():
			for w in ["settings", "simulation", "performance"]:
				main.ui.desk.close(w)
			main.rig.set_labels(true, false, false)
			_close_up()],
		["pause-menu", func():
			main.rig.set_labels(true, true, true)
			main.ui.open_pause()],
		]:
		steps.append([t, s[1]])
		if only.is_empty() or only.has(s[0]):
			steps.append([t + 6, func(): _save(s[0])])
			t += 10
		else:
			t += 3


## Into the game on the classic block, with a staged plan on the hotel: the middle columns first with cutters, the
## front a moment later, the ends last with breakers.
func _play() -> void:
	main.ui._picker_from = ""
	main.ui.picker.close()
	main.ui.menu.close()
	main.play_classic()
	_wide()
	var rig: Charges = main.rig
	var H: Vector2 = Buildings.SITES.hotel
	var pw: PieceWorld = main.pieces
	var mid: Array = pw.ground_columns("hotel", func(p): return absf(p.pos.z - H.y) < 1 and absf(p.pos.x - H.x) < 5, 3)
	var front: Array = pw.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 5)
	rig.set_timing(0, 0.0, 0.15)
	rig.set_timing(1, 0.6, 0.2)
	rig.set_timing(2, 1.4, 0.3)
	for i in front.size():
		var p: Structure.Piece = pw.pieces[front[i]]
		var ends: bool = i == 0 or i == front.size() - 1
		rig.select_group(2 if ends else 1)
		rig.select_kind("breaker" if ends else "standard")
		rig.add(Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3))
	rig.select_group(0)
	rig.select_kind("cutter")
	for i in mid:
		var p: Structure.Piece = pw.pieces[i]
		rig.add(Vector3(p.pos.x, p.pos.y + 0.6, p.pos.z + p.size.z / 2 + 0.25))
	rig.select_group(1)
	rig.select_kind("standard")
	main.ui.hud.toast("Fired nothing yet: 8 charges planned")


func _wide() -> void:
	var H: Vector2 = Buildings.SITES.hotel
	main.cam.position = Vector3(H.x + 9, 7.0, H.y + 24)
	main.cam.look_at(Vector3(H.x - 1, 2.5, H.y))


func _close_up() -> void:
	var H: Vector2 = Buildings.SITES.hotel
	main.cam.position = Vector3(H.x + 4, 2.4, H.y + 10)
	main.cam.look_at(Vector3(H.x, 1.6, H.y + 3))


## The Pick tool, and a charge picked from the world with it.
func _pick_tool() -> void:
	_wide()
	main.ui.set_tool("tool_pick")
	main.ui.pick_charge(main.rig.numbered(1))
	main.ui.pick_charge(main.rig.numbered(2), true)


func _save(name: String) -> void:
	var img := root.get_texture().get_image()
	var path := out.path_join("%s.png" % name)
	img.save_png(path)
	print("saved ", path)


func _process(_dt: float) -> bool:
	frame += 1
	while step_i < steps.size() and steps[step_i][0] <= frame:
		steps[step_i][1].call()
		step_i += 1
	return step_i >= steps.size()
