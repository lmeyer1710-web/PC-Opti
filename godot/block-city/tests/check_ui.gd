extends SceneTree
## Checks the game's UI without a window: the main menu's buttons, the map picker (what a seed makes, the recent list,
## a field that holds no seed), the pause menu (it pauses the game and lets it run on, and Change map goes to the
## picker and back), the charge panel (kind, group, timing, Fire) and the HUD (charge counts and toasts), plus Esc and
## Tab, and that keys typed into a text field stay there. Exits with an error code if anything fails.

var failed := 0
var done := false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		failed += 1
		push_error("FAIL  " + what)


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	get_root().push_input(e)


## The checks run on the first frame, once the root is in the tree (focus, input and pausing need it).
func _process(_d: float) -> bool:
	if not done:
		done = true
		_run()
	return false


func _run() -> void:
	var rig := Charges.new()
	get_root().add_child(rig)
	var ui := GameUi.new()
	get_root().add_child(ui)
	ui.setup(rig, 1)
	var heard: Array = []
	ui.load_map.connect(func(s): heard.append(["load", s]))
	ui.new_map.connect(func(): heard.append(["new"]))
	ui.rebuild.connect(func(): heard.append(["rebuild"]))
	ui.quit_game.connect(func(): heard.append(["quit"]))

	# The main menu: every button says what it should, and a menu blocks the game's keys.
	ui.show_menu()
	_check(ui.menu.visible and ui.blocking(), "main menu opens and blocks game input")
	ui.menu.random_button.pressed.emit()
	_check(heard.back() == ["new"] and not ui.menu.visible, "New random map asks for a new map and closes the menu")
	ui.show_menu()
	ui.menu.play_button.pressed.emit()
	_check(heard.back() == ["load", 0] and not ui.menu.visible, "Play the classic block asks for seed 0")
	ui.show_menu()
	ui.menu.quit_button.pressed.emit()
	_check(heard.back() == ["quit"], "Quit asks to quit")
	ui.menu.choose_button.pressed.emit()
	_check(ui.picker.visible and not ui.menu.visible, "Choose a map opens the picker")
	ui.picker.back_button.pressed.emit()
	_check(ui.menu.visible and not ui.picker.visible, "Back from the picker returns to the main menu")
	ui.menu.close()

	# The picker shows what a seed makes before it is built.
	var info: Array = Generator.map(42, 1).buildings
	ui.picker.set_seed(42)
	var text := ui.picker.preview_text(42)
	var all_named := true
	for b in info:
		all_named = all_named and text.contains(b.label) and text.contains("%d storeys" % b.storeys)
	print("preview of seed 42:\n", text)
	_check(text.begins_with("Seed 42") and all_named and ui.picker.preview_title.text.begins_with("Seed 42:"), "picker previews every building of seed 42")
	_check(ui.picker.preview_text(0).begins_with("Classic block"), "picker previews the classic block")
	ui.picker.seed_field.text = "not a seed"
	ui.picker._read_field()
	_check(ui.picker.build_button.disabled and ui.picker.selected == -1, "a field without a seed can't be built")
	ui.picker.seed_field.text = "7"
	ui.picker._read_field()
	_check(not ui.picker.build_button.disabled and ui.picker.selected == 7 and ui.picker.preview_title.text.begins_with("Seed 7:"), "typing a seed previews it")
	ui.picker.roll()
	_check(ui.picker.selected >= 1 and ui.picker.preview_title.text.begins_with("Seed %d:" % ui.picker.selected), "Roll picks a random seed and previews it")
	ui.picker.remember(0)
	ui.picker.remember(42)
	ui.picker.remember(7)
	ui.picker.remember(42)
	_check(ui.picker.recent == [42, 7, 0] and ui.picker.recent_box.get_child_count() == 3 and not ui.picker.recent_empty.visible, "recent seeds, newest first, no repeats")
	var first: Button = ui.picker.recent_box.get_child(1)
	first.pressed.emit()
	_check(ui.picker.selected == 7 and first.text == "Seed 7", "a recent seed's button puts it back in the picker")
	ui.open_picker("")
	ui.picker.set_seed(1234)
	ui.picker.build_button.pressed.emit()
	_check(heard.back() == ["load", 1234] and not ui.picker.visible, "Build asks for the picked seed and closes the picker")

	# The pause menu stops the game and lets it carry on.
	ui.open_pause()
	_check(paused and ui.pause.visible and ui.blocking(), "the pause menu pauses the game")
	_check(ui.pause.process_mode == Node.PROCESS_MODE_ALWAYS and ui.can_process() and ui.pause.can_process() and not rig.can_process(), "the menus run while the game is paused, the charges don't")
	ui.pause.resume_button.pressed.emit()
	_check(not paused and not ui.pause.visible, "Resume lets the game run on")
	ui.open_pause()
	var change: Button = ui.pause.resume_button.get_parent().get_child(3)
	change.pressed.emit()
	_check(paused and ui.picker.visible and not ui.pause.visible, "Change map opens the picker with the game still paused")
	ui.picker.close()
	_check(paused and ui.pause.visible, "Back from the picker returns to the pause menu")
	change.pressed.emit()
	ui.picker.set_seed(99)
	ui.picker.build()
	_check(not paused and heard.back() == ["load", 99], "building from the pause menu's picker unpauses")
	ui.open_pause()
	var again: Button = ui.pause.resume_button.get_parent().get_child(2)
	again.pressed.emit()
	_check(not paused and heard.back() == ["rebuild"], "Rebuild this map unpauses and asks for a rebuild")
	ui.open_pause()
	var to_menu: Button = ui.pause.resume_button.get_parent().get_child(4)
	to_menu.pressed.emit()
	_check(not paused and ui.menu.visible and not ui.pause.visible, "Main menu leaves the pause and shows the main menu")
	ui.menu.close()

	# Esc and Tab.
	_key(KEY_ESCAPE)
	_check(paused and ui.pause.visible, "Esc opens the pause menu")
	_key(KEY_ESCAPE)
	_check(not paused and not ui.pause.visible, "Esc again resumes")
	_key(KEY_TAB)
	_check(ui.panel.visible and ui.is_open("charge_setup") and ui.hud.charge_card.visible, "Tab opens the charge setup panel, and the charges summary stays")
	ui.panel.delay_boxes[1].get_line_edit().grab_focus()
	_check(ui.typing(), "a focused delay field counts as typing")
	_key(KEY_TAB)
	_check(ui.panel.visible, "Tab while typing stays in the field")
	_key(KEY_ESCAPE)
	_check(not ui.typing() and not paused, "Esc while typing just leaves the field")
	_key(KEY_TAB)
	_check(not ui.panel.visible and not ui.is_open("charge_setup"), "Tab hides the charge setup panel again")
	ui.open_picker("")
	_key(KEY_ESCAPE)
	_check(not ui.picker.visible and not paused, "Esc closes the picker")

	# The charge panel drives the plan, and the HUD follows it.
	var p := ui.panel
	p.kind_pick.select(1)
	p.kind_pick.item_selected.emit(1)
	_check(rig.kind == p.kind_pick.get_item_metadata(1) and p.kind_about.text != "", "picking a kind sets what a click places")
	p.group_buttons[2].pressed.emit()
	_check(rig.group == 2, "a group button picks the group clicks go in")
	p.delay_boxes[2].value = 1.5
	p.stagger_boxes[2].value = 0.25
	_check(is_equal_approx(rig.delay[2], 1.5) and is_equal_approx(rig.stagger[2], 0.25), "delay and spacing boxes set the group's timing")
	rig.add(Vector3(0, 0, 0))
	rig.add(Vector3(1, 0, 0))
	rig.group = 4
	rig.add(Vector3(2, 0, 0))
	_check(p.count_labels[2].text == "2" and p.count_labels[4].text == "1" and p.group_buttons[4].button_pressed, "the panel counts each group and follows the group in use")
	_check(ui.hud.group_counts[2].text.ends_with("2") and ui.hud.group_counts[4].text.ends_with("1") and ui.hud.group_counts[0].text.ends_with("0"), "the HUD counts charges by group")
	_check(not p.fire_button.disabled and p.summary.text.begins_with("3 placed"), "the panel sums up the plan")
	p.group_buttons[4].pressed.emit()
	var clear4: Button = p.group_buttons[4].get_parent().get_child(p.group_buttons[4].get_index() + 4)
	clear4.pressed.emit()
	_check(rig.count(4) == 0 and rig.count(2) == 2, "a group's Clear takes away only that group")
	p.fire_button.pressed.emit()
	_check(rig.counting() and ui.hud.toast_panel.visible and ui.hud.toast_label.text == "Fired 2 charges", "Fire starts the plan and the HUD says so")
	p.clear_all_button.pressed.emit()
	_check(not rig.counting() and rig.count() == 0 and p.fire_button.disabled, "Clear all stops and empties the plan")

	# The HUD's map card and toasts.
	ui.hud.show_map(42, info)
	_check(ui.hud.map_title.text == "Seed 42" and ui.hud.map_body.text.contains(info[0].label), "the HUD names the seed and its buildings")
	ui.hud.show_map(0, [])
	_check(ui.hud.map_title.text == "Classic block", "the HUD names the classic block")
	ui.hud.toast("Slow motion on")
	_check(ui.hud.toast_panel.visible and ui.hud.toast_label.text == "Slow motion on" and ui.hud.toast_panel.modulate.a == 1.0, "a toast shows")
	ui.hud.toggle_hints()
	_check(ui.menus_hidden and not ui.desk.visible and not ui.menubar.visible and ui.hud.show_button.visible, "F1's toggle hides the menu bar and panels, leaving a Show menus button")
	ui.hud.toggle_hints()
	_check(not ui.menus_hidden and ui.desk.visible and ui.menubar.visible and not ui.hud.show_button.visible, "and shows them again")
	ui.hud.set_preset("medium")
	_check(ui.hud.quality_hint.text == "quality: medium", "the key hints show the quality preset")

	print("ui: ", failed, " failed")
	quit(1 if failed > 0 else 0)
