extends SceneTree
## Checks the menu bar and the pop-out panels without a window: every option the game has is in a menu (every
## toolbar action, every panel, every overlay, kind, group and camera viewpoint), menus open, switch on hover, tick
## what is on and close on a click outside or Esc; the panels open, close, fold, resize, snap to the edges and to each
## other, come to the front when clicked and remember their layout; Esc closes the top panel before it pauses; F1
## hides the menus; the settings take effect on the game; the charges' badge, number and colour switches; and the hook
## for a panel added from elsewhere. Exits with an error code if anything fails.

var failed := 0
var done := false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		failed += 1
		push_error("FAIL  " + what)


func _key(code: Key, shift := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	e.shift_pressed = shift
	get_root().push_input(e)


func _process(_d: float) -> bool:
	if not done:
		done = true
		_run()
	return false


## Every action id in every menu.
func _all_ids(ui: GameUi) -> Array:
	var ids := []
	for m in GameMenuBar.MENUS:
		for r in ui.menu_rows(m):
			if r.has("id"):
				ids.append(r.id)
	return ids


## A stand-in for main.gd, just what GameSettings.apply touches.
class FakeWorld extends RefCounted:
	var env := Environment.new()

class FakeFx extends RefCounted:
	var budget := 0
	func set_budget(n: int) -> void:
		budget = n

class FakeMain extends Node:
	var world := FakeWorld.new()
	var fx := FakeFx.new()
	var cam := Camera3D.new()
	var preset := "high"
	var look_speed := 1.0
	var fly_speed := 9.0


func _run() -> void:
	# A screen the size of a small laptop's (headless, the window is 64 pixels square).
	get_root().size = Vector2i(1600, 900)
	var rig := Charges.new()
	get_root().add_child(rig)
	var ui := GameUi.new()
	get_root().add_child(ui)
	ui.setup(rig, 1)
	_check(UiDesk.layout_file == "" and GameSettings.file == "", "run from a script, the game keeps no layout or settings files")
	var heard: Array = []
	ui.action_requested.connect(func(id): heard.append(id))
	var bar := ui.menubar

	# Every option is in a menu.
	var ids := _all_ids(ui)
	var missing := []
	for h in Hud.HINTS:
		var id: String = h[2]
		var as_menu: String = {"inventory": "window:inventory", "panel": "window:charge_setup", "sequence": "window:sequence",
			"overlay": "overlay:off", "quality": "preset:low", "check": "check_kind:frame"}.get(id, id)
		if not ids.has(as_menu):
			missing.append(id)
	_check(missing.is_empty(), "every toolbar action is in a menu (missing: %s)" % [missing])
	for w in GameUi.WINDOWS:
		_check(ids.has("window:" + w[0]), "the %s panel has a menu row" % w[1])
	var all_overlays := Overlays.MODES.all(func(o): return ids.has("overlay:" + o))
	var all_kinds := Charges.KINDS.keys().all(func(k): return ids.has("kind:" + k))
	var all_groups := range(Charges.GROUPS).all(func(g): return ids.has("group:%d" % g))
	var all_views := ToolPanels.CameraPanel.VIEWS.all(func(v): return ids.has("camera:" + v[0]))
	_check(all_overlays and all_kinds and all_groups and all_views, "every overlay, charge kind, group and camera viewpoint is in a menu")
	_check(["labels_badges", "labels_numbers", "labels_colors", "speed:0.25", "preset:high", "reset_layout", "show_fps"].all(func(i): return ids.has(i)),
		"the charge label switches, speeds, presets, layout reset and frame rate are in the menus")
	var keyed := 0
	for m in GameMenuBar.MENUS:
		for r in ui.menu_rows(m):
			if str(r.get("key", "")) != "":
				keyed += 1
	_check(keyed >= 20, "menu rows show their keyboard shortcuts (%d do)" % keyed)

	# Opening, switching and closing menus.
	bar.titles["Charges"].pressed.emit()
	_check(bar.is_menu_open() and bar.open_menu == "Charges" and bar.drop.visible and bar.catcher.visible, "clicking a title opens its menu")
	_check(bar.row_buttons().size() >= 20, "the Charges menu lists its rows (%d)" % bar.row_buttons().size())
	bar._title_hovered("Simulation")
	_check(bar.open_menu == "Simulation" and bar.titles["Simulation"].button_pressed and not bar.titles["Charges"].button_pressed, "with a menu open, moving over another title opens that one")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	bar.catcher.gui_input.emit(click)
	_check(not bar.is_menu_open() and not bar.drop.visible, "a click outside the menu closes it")
	bar.open("Charges")
	_check(bar.press("tool_pick") and ui.tool == "tool_pick" and not bar.is_menu_open(), "a radio row runs its action and closes the menu")
	bar.open("Charges")
	_key(KEY_ESCAPE)
	_check(not bar.is_menu_open() and not paused, "Esc closes an open menu before anything else")
	ui.set_tool("tool_place")

	# The charges' badge, number and colour switches.
	var a := rig.add(Vector3(0, 0, 0))
	rig.group = 2
	var b := rig.add(Vector3(2, 0, 0))
	bar.open("Charges")
	bar.press("labels_numbers")
	_check(bar.is_menu_open() and not rig.show_numbers and not a.tag.visible and a.badge.visible, "Firing number hides the numbers on the badges; the menu stays open for the next switch")
	bar.press("labels_colors")
	var col: Color = (b.badge.material_override as StandardMaterial3D).albedo_color
	_check(not rig.show_colors and col.is_equal_approx(Charges.PLAIN), "Group colours off turns every badge plain grey")
	_check(not (rig.band_material(b) as StandardMaterial3D).emission.is_equal_approx(Charges.GROUP_COLORS[2]), "and the band on the charge too")
	var c := rig.add(Vector3(4, 0, 0))
	_check(not c.tag.visible and (c.badge.material_override as StandardMaterial3D).albedo_color.is_equal_approx(Charges.PLAIN), "a charge placed after follows the switches")
	bar.press("labels_badges")
	_check(not rig.show_badges and not a.badge.visible and not c.badge.visible, "Badge hides the badges altogether")
	var num_row: Dictionary = ui.menu_rows("Charges").filter(func(r): return r.get("id", "") == "labels_numbers")[0]
	_check(num_row.disabled, "with badges off, Firing number is greyed out")
	_check(not ui.hud.label_buttons.badges.button_pressed and not ui.hud.label_buttons.colors.button_pressed, "the charges summary's switches follow the menu")
	ui.hud.label_buttons.badges.button_pressed = true
	_check(rig.show_badges and a.badge.visible, "and switch the charges themselves")
	rig.set_labels(true, true, true)
	_check(a.badge.visible and a.tag.visible and (b.badge.material_override as StandardMaterial3D).albedo_color.is_equal_approx(Charges.GROUP_COLORS[2]), "all three back on: badges, numbers and group colours return")
	bar.close_menu()

	# Group and kind from the menu.
	bar.open("Charges")
	bar.press("group:4")
	_check(rig.group == 4, "a group row picks the group new charges go in")
	var k2: String = Charges.KINDS.keys()[2]
	bar.open("Charges")
	bar.press("kind:" + k2)
	_check(rig.kind == k2 and ui.panel.kind_pick.get_item_metadata(ui.panel.kind_pick.selected) == k2, "a kind row picks the kind, and the charge setup panel follows")

	# The game's actions reach main.gd.
	heard.clear()
	for pair in [["Simulation", "speed:0.5"], ["Simulation", "slow"], ["View", "camera:street"], ["View", "overlay:stress"],
			["Graphics", "preset:low"], ["Graphics", "graphics"], ["Map", "rebuild"], ["Map", "new_map"], ["Charges", "fire"]]:
		bar.open(pair[0])
		bar.press(pair[1])
	_check(heard == ["speed:0.5", "slow", "camera:street", "overlay:stress", "preset:low", "graphics", "rebuild", "new_map", "fire"],
		"the game's menu rows reach main.gd as actions: %s" % [heard])
	bar.close_menu()

	# The panels.
	var desk := ui.desk
	_check(ui.is_open("map") and ui.is_open("charges") and ui.is_open("toolbar") and not ui.is_open("settings"), "the map, charges and toolbar panels start open, the rest closed")
	_check(desk.window("map").position.y >= UiDesk.TOP and desk.window("toolbar").position.y > 300, "panels start below the menu bar, the toolbar at the bottom")
	bar.open("Windows")
	bar.press("window:settings")
	var sw := desk.window("settings")
	_check(sw.visible and ui.settings_panel.visible and desk.get_child(desk.get_child_count() - 1) == sw, "Windows > Settings opens the settings panel on top")
	_check(ui.menu_rows("Windows").filter(func(r): return r.get("id", "") == "window:settings")[0].check, "and its row is ticked")
	_key(KEY_F4)
	var sim := desk.window("simulation")
	_check(sim.visible and desk.get_child(desk.get_child_count() - 1) == sim, "F4 opens the simulation panel on top")
	desk.raise(sw)
	_check(desk.get_child(desk.get_child_count() - 1) == sw, "raising a panel brings it to the front")
	_check(desk.window_at(sw.global_position + Vector2(10, 10)) == sw, "the panel under the mouse is the one on top")

	# Moving, snapping, resizing, folding.
	var room := sw.get_viewport_rect().size
	_check(sw.snapped_position(Vector2(5, 300)).x == UiWindow.EDGE, "dragged near the left edge, a panel snaps to it")
	_check(is_equal_approx(sw.snapped_position(Vector2(room.x - sw.size.x - 3, 300)).x, room.x - UiWindow.EDGE - sw.size.x), "and to the right edge")
	sim.position = Vector2(500, 200)
	var beside := sim.position.x + sim.size.x + 4.0
	_check(is_equal_approx(sw.snapped_position(Vector2(beside + 6, 205)).x, beside) and is_equal_approx(sw.snapped_position(Vector2(beside + 6, 205)).y, 200), "next to another panel it snaps beside it, lined up with its top")
	sw.position = Vector2(-5000, -5000)
	sw.clamp_to_screen()
	_check(sw.position.y >= UiDesk.TOP and sw.position.x >= 0.0, "a panel dragged off the screen is pulled back")
	var tb := desk.window("toolbar")
	tb.position.y = room.y - tb.size.y
	ui.hud.hints.custom_minimum_size.y = tb.size.y + 60.0
	tb.fit()
	_check(tb.position.y + tb.size.y <= room.y + 0.5, "a panel that grows at the bottom of the screen moves up to stay on it")
	ui.hud.hints.custom_minimum_size.y = 0.0
	tb.fit()
	var need := sw.frame.get_combined_minimum_size()
	sw.resize_to(Vector2(10, 10))
	_check(sw.size.x >= need.x - 0.5 and sw.size.y >= need.y - 0.5, "a panel can't be made smaller than its contents")
	sw.resize_to(need + Vector2(120, 80))
	_check(sw.size.x >= need.x + 119 and sw.size.y >= need.y + 79, "dragging the grip makes it bigger")
	sw.set_collapsed(true, true)
	_check(sw.collapsed and not sw.body.visible and sw.size.y < 60.0, "folding a panel leaves just its title bar")
	sw.set_collapsed(false, true)
	_check(sw.body.visible and sw.size.y > 200.0, "unfolding opens it out again")
	sw.close_button.pressed.emit()
	_check(not sw.visible and not ui.is_open("settings"), "the close button closes it")

	# Esc closes the top panel before it pauses; the map, charges and toolbar stay.
	ui.show_inventory(true)
	desk.raise(desk.window("inventory"))
	_key(KEY_ESCAPE)
	_check(not ui.is_open("inventory") and ui.is_open("simulation") and not paused, "Esc closes the panel on top first")
	_key(KEY_ESCAPE)
	_check(not ui.is_open("simulation") and not paused, "then the next")
	_key(KEY_ESCAPE)
	_check(paused and ui.pause.visible and ui.is_open("map"), "with only the map, charges and toolbar left, Esc pauses")
	ui.pause.resume()

	# Reset and close all.
	desk.window("map").position = Vector2(700, 400)
	ui._on_action("reset_layout")
	_check(desk.window("map").position == Vector2(UiWindow.EDGE, UiDesk.TOP) and ui.is_open("toolbar"), "Reset panel layout puts the panels back where they started")
	ui._on_action("close_all")
	_check(desk.windows.keys().all(func(id): return not ui.is_open(id)), "Close every panel closes them all")
	ui._on_action("reset_layout")

	# The layout is remembered between runs.
	UiDesk.layout_file = "user://check_menu_layout.cfg"
	desk.window("camera").open()
	desk.window("camera").position = Vector2(321, 222)
	desk.window("camera").set_collapsed(true)
	desk.save_layout()
	var desk2 := UiDesk.new()
	ui.add_child(desk2)
	desk2.load_layout()
	var cam2 := desk2.add_window("camera", "Camera", Label.new())
	_check(cam2.visible and cam2.position == Vector2(321, 222) and cam2.collapsed, "a panel opens where it was left, folded as it was")
	desk2.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(UiDesk.layout_file))
	UiDesk.layout_file = ""
	desk.window("camera").set_collapsed(false)
	desk.close("camera")

	# F1 hides the menus and panels.
	_key(KEY_F1)
	_check(ui.menus_hidden and not bar.visible and not desk.visible and ui.hud.show_button.visible, "F1 hides the menu bar and panels")
	_key(KEY_F1)
	_check(not ui.menus_hidden and bar.visible and desk.visible, "F1 again brings them back")

	# A panel added from elsewhere (the hook the charge payload panel uses).
	var extra := Label.new()
	extra.text = "Payload"
	ui.add_window("payload", "Payload", extra, "", "right", "Charges")
	_check(ui.menu_rows("Charges").any(func(r): return r.get("id", "") == "window:payload")
		and ui.menu_rows("Windows").any(func(r): return r.get("id", "") == "window:payload"), "a panel added from elsewhere is listed in its menu and in Windows")
	bar.open("Charges")
	bar.press("window:payload")
	_check(ui.is_open("payload") and extra.visible, "and opens from it")
	ui.add_menu_row("Simulation", {"text": "Something new", "id": "something_new"})
	heard.clear()
	bar.open("Simulation")
	bar.press("something_new")
	_check(heard == ["something_new"], "a row added from elsewhere reaches main.gd")

	# Every row of every menu can be pressed without trouble (leaving out the ones that quit or cover the game).
	var skip := ["quit", "menu", "main_menu", "pick_map", "close_all", "hide", "fire"]
	var pressed := 0
	for m in GameMenuBar.MENUS:
		var n: int = ui.menu_rows(m).size()
		for i in n:
			var r: Dictionary = ui.menu_rows(m)[i]
			if not r.has("id") or skip.has(r.id) or r.get("disabled", false):
				continue
			bar.open(m)
			if bar.press(r.id):
				pressed += 1
	bar.close_menu()
	_check(pressed > 50 and not paused and not ui.blocking(), "every menu row can be pressed (%d pressed)" % pressed)
	rig.set_labels(true, true, true)

	# Settings: a change takes effect at once; a preset puts the rest back.
	var settings_heard := []
	ui.settings_changed.connect(func(k): settings_heard.append(k))
	ui.settings_panel.pick("msaa", "8x")
	ui.settings_panel.pick("ssr", "off")
	ui.settings_panel.pick("particles", "12000")
	ui.settings_panel.pick("render_scale", "0.67")
	ui.settings_panel.pick("fov", 70.0)
	_check(ui.settings.get_value("msaa") == "8x" and ui.settings.get_value("ssr") == "off" and settings_heard.has("msaa") and settings_heard.has("fov"), "the Settings panel changes the settings and says so")
	var fake := FakeMain.new()
	get_root().add_child(fake)
	fake.add_child(fake.cam)
	ui.settings.apply(fake)
	var vp := fake.get_viewport()
	_check(vp.msaa_3d == Viewport.MSAA_8X and not fake.world.env.ssr_enabled and fake.world.env.ssao_enabled, "applied: 8x MSAA, reflections off, the rest from the preset")
	_check(fake.fx.budget == 12000 and is_equal_approx(vp.scaling_3d_scale, 0.67) and vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and is_equal_approx(fake.cam.fov, 70.0), "particles, render scale with FSR 2, and field of view")
	ui.settings_panel.pick("preset", "medium")
	_check(ui.settings.get_value("preset") == "medium" and ui.settings.get_value("msaa") == "preset" and ui.settings.get_value("ssr") == "preset" and settings_heard.back() == "preset", "picking a preset puts the graphics settings back to following it")
	fake.preset = "medium"
	ui.settings.apply(fake)
	_check(vp.msaa_3d == Quality.PRESETS.medium.msaa and fake.world.env.ssr_enabled == Quality.PRESETS.medium.ssr and fake.fx.budget == Quality.PRESETS.medium.particles, "and the preset's own values take over")
	_check(ui.settings_panel.pickers.msaa.get_item_metadata(ui.settings_panel.pickers.msaa.selected) == "preset", "the panel shows them back on Preset")
	ui.settings.reset()
	# FSR 2 anti-aliasing: FSR 2 at full resolution, with multisampling and TAA off under it; off again, back as it was.
	ui.settings_panel.pick("msaa", "4x")
	ui.settings_panel.pick("fsr2_aa", "on")
	ui.settings.apply(fake)
	_check(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and is_equal_approx(vp.scaling_3d_scale, 1.0) and vp.msaa_3d == Viewport.MSAA_DISABLED and not vp.use_taa, "FSR 2 anti-aliasing runs FSR 2 at full resolution and turns multisampling and TAA off")
	ui.settings_panel.pick("fsr2_aa", "off")
	ui.settings.apply(fake)
	_check(vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR and vp.msaa_3d == Viewport.MSAA_4X, "and off, full resolution is drawn plainly with the multisampling picked")
	ui.settings.reset()
	vp.scaling_3d_scale = 1.0
	ui.settings_panel.pick("show_fps", false)
	ui._on_action("show_fps")
	_check(bar.show_fps == bool(ui.settings.get_value("show_fps")), "View > Show frame rate switches the frame rate on the menu bar")

	# The simulation panel's buttons.
	heard.clear()
	(ui.sim_panel.speed_row.get_child(2) as Button).pressed.emit()
	(ui.sim_panel.check_row.get_child(0) as Button).pressed.emit()
	(ui.camera_panel.view_buttons["close"] as Button).pressed.emit()
	_check(heard == ["speed:0.25", "check_kind:classic", "camera:close"], "the simulation and camera panels' buttons reach main.gd: %s" % [heard])
	ui.set_current_seed(77)
	_check(ui.camera_panel.view_buttons["tower"].disabled and not ui.camera_panel.view_buttons["street"].disabled, "on a seeded map the classic block's own viewpoints are greyed out")
	_check(ui.controls_panel.find_children("*", "Label", true, false).size() >= GameUi.KEYS.size(), "the controls panel lists every key")

	print("menu: ", failed, " failed")
	quit(1 if failed > 0 else 0)
