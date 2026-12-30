extends SceneTree
## Checks the clickable charge UI without a window. Every charge carries its group's colour and a number, its place in
## the whole firing order, on a badge in the world; the numbers follow the plan when delays change, charges move or
## go away, and the sequence view and its lines use the same numbers. The HUD's toolbar has a button for every action,
## the UI's own ones work from it, the game's ones reach main.gd as action_requested, the three click tools switch,
## and a group chip on the HUD picks the group new charges go in. Picking a charge from the world opens the sequence
## with it picked. Exits with an error code if anything fails.

var failed := 0
var done := false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		failed += 1
		push_error("FAIL  " + what)


func _process(_d: float) -> bool:
	if not done:
		done = true
		_run()
	return false


## The numbers on the charges, in the order they are listed in the timeline (should be 1, 2, 3...).
func _numbers(rig: Charges) -> Array:
	return rig.timeline().map(func(e): return e[1].number)


func _badges_match(rig: Charges) -> bool:
	for c in rig.list:
		if c.badge == null or c.tag == null or c.tag.text != str(c.number):
			return false
		var mat := c.badge.material_override as StandardMaterial3D
		if mat == null or (not c.lit and not mat.albedo_color.is_equal_approx(Charges.GROUP_COLORS[c.group])):
			return false
		if not (mat.disable_fog and mat.no_depth_test and mat.fixed_size):
			return false
		if not (c.badge.no_depth_test and c.badge.fixed_size and c.tag.no_depth_test):
			return false
	return true


func _run() -> void:
	var rig := Charges.new()
	get_root().add_child(rig)
	var ui := GameUi.new()
	get_root().add_child(ui)
	ui.setup(rig, 1)
	var seq := ui.sequence

	# Numbers: the whole firing order, from 1.
	rig.set_timing(0, 2.0, 0.5)
	rig.set_timing(1, 0.0, 0.25)
	rig.select_group(0)
	var a := rig.add(Vector3(0, 1, 0))
	var b := rig.add(Vector3(1, 1, 0))
	rig.select_group(1)
	var c := rig.add(Vector3(2, 1, 0))
	var d := rig.add(Vector3(3, 1, 0))
	# Group 1 goes off at 0 s (c then d), group 0 at 2 s (a then b).
	_check([c.number, d.number, a.number, b.number] == [1, 2, 3, 4], "each charge is numbered by its place in the whole firing order")
	_check(_numbers(rig) == [1, 2, 3, 4], "the timeline's order and the numbers agree")
	_check(_badges_match(rig), "every charge has a badge in its group's colour showing its number, seen through walls")
	_check(rig.numbered(3) == a and rig.numbered(9) == null, "a charge can be found by its number")

	rig.set_timing(0, 0.0, 0.5)
	# Now group 0 (a at 0, b at 0.5) and group 1 (c at 0, d at 0.25): a and c both at 0, a listed first.
	_check([a.number, c.number, d.number, b.number] == [1, 2, 3, 4], "changing a delay renumbers the charges at once")
	_check(rig.together_with(a) == [c] and rig.together_with(d).is_empty(), "charges due at the same moment are known to go off together")
	_check(_badges_match(rig), "the badges follow the new numbers")

	rig.move_in_group(d, -1)
	_check(d.number == 1 or d.number == 2, "moving a charge sooner in its group gives it a lower number")
	_check(_numbers(rig) == [1, 2, 3, 4] and _badges_match(rig), "after a move the numbers still run 1 to 4 with no gaps")

	rig.regroup([b], 1)
	_check(b.group == 1 and _badges_match(rig), "a charge moved to another group takes that group's colour on its badge")

	rig.remove(c)
	_check(_numbers(rig) == [1, 2, 3] and _badges_match(rig), "taking a charge away closes the gap in the numbers")

	rig.highlight([a])
	_check(a.lit and a.badge.scale.x > 1.0 / a.marker.scale.x + 0.01, "a picked charge's badge grows")
	rig.highlight([])
	_check(_badges_match(rig), "and goes back to its group's colour when let go")

	# The sequence view uses the same numbers.
	ui.show_sequence(true)
	seq.pick([a])
	_check(seq.describe().begins_with("Charge %d:" % a.number), "the sequence view names a picked charge by its number")
	seq.pick([a, d])
	_check(seq.describe().contains(str(a.number)) and seq.describe().contains(str(d.number)), "picking several lists their numbers")
	_check(seq.track._get_tooltip(seq.track.spot(a)).begins_with("Charge %d:" % a.number), "a charge's tooltip on the time axis starts with its number")
	ui.show_sequence(false)

	# Picking from the world opens the sequence with the charge picked; Shift adds to it.
	ui.pick_charge(a)
	_check(seq.visible and seq.selected == [a], "picking a charge in the world opens the sequence with it picked")
	ui.pick_charge(d, true)
	_check(seq.selected.has(a) and seq.selected.has(d), "Shift-picking adds to the picked charges")
	ui.pick_charge(null)
	_check(seq.selected.is_empty(), "a click on nothing with the Pick tool lets go of them")

	# The sequence and the toolbar are panels of their own: both stay open together.
	_check(ui.is_open("sequence") and ui.is_open("toolbar") and ui.hud.hints.visible, "with the sequence open the toolbar stays open")
	ui.show_sequence(false)
	_check(not ui.is_open("sequence") and ui.is_open("toolbar"), "and stays when the sequence closes")

	# The toolbar: one button per action, each shortcut shown.
	var hud := ui.hud
	var all := true
	for h in Hud.HINTS:
		var btn: Button = hud.buttons.get(h[2])
		all = all and btn != null and btn.tooltip_text.contains(h[0]) and btn.focus_mode == Control.FOCUS_NONE
	_check(all and hud.buttons.size() == Hud.HINTS.size(), "the toolbar has a button for every action, its shortcut in the tooltip, none taking key focus")
	var heard: Array = []
	ui.action_requested.connect(func(id): heard.append(id))
	for id in ["fire", "rebuild", "new_map", "classic", "quality"]:
		hud.buttons[id].pressed.emit()
	hud.buttons.slow.button_pressed = true
	hud.buttons.graphics.button_pressed = true
	_check(heard == ["fire", "rebuild", "new_map", "classic", "quality", "slow", "graphics"], "the game's buttons reach main.gd as actions: %s" % [heard])
	hud.set_toggle("slow", false)
	_check(not hud.buttons.slow.button_pressed and heard.size() == 7, "the game sets a toggle's state back without pressing it again")

	hud.buttons.inventory.pressed.emit()
	_check(ui.inventory.visible, "Inventory opens the inventory")
	hud.buttons.inventory.pressed.emit()
	_check(not ui.inventory.visible, "and closes it")
	hud.buttons.panel.pressed.emit()
	_check(ui.panel.visible, "Charges opens the charge panel")
	hud.buttons.panel.pressed.emit()
	hud.buttons.sequence.pressed.emit()
	_check(seq.visible, "Sequence opens the sequence")
	hud.buttons.sequence.pressed.emit()
	_check(not seq.visible, "and closes it")
	hud.buttons.hide.pressed.emit()
	_check(not ui.desk.visible and not ui.menubar.visible and hud.show_button.visible, "Hide menus hides the menu bar and panels, leaving a Show menus button")
	hud.show_button.pressed.emit()
	_check(ui.desk.visible and ui.menubar.visible and not hud.show_button.visible, "the Show menus button brings them back")
	hud.buttons.menu.pressed.emit()
	_check(ui.pause.visible and paused, "Menu opens the pause menu")
	ui.pause.resume()

	# The click tools.
	_check(ui.tool == "tool_place" and hud.buttons.tool_place.button_pressed, "Place is the click tool to begin with")
	hud.buttons.tool_remove.button_pressed = true
	hud.buttons.tool_remove.pressed.emit()
	_check(ui.tool == "tool_remove" and not hud.buttons.tool_place.button_pressed, "Remove becomes the click tool")
	hud.buttons.tool_pick.button_pressed = true
	hud.buttons.tool_pick.pressed.emit()
	_check(ui.tool == "tool_pick", "Pick becomes the click tool")
	ui.set_tool("tool_place")
	_check(hud.buttons.tool_place.button_pressed and not hud.buttons.tool_pick.button_pressed, "setting the tool from code shows on the toolbar")

	# Group chips on the HUD pick the group new charges go in.
	hud.group_counts[3].pressed.emit()
	_check(rig.group == 3 and hud.group_counts[3].text.begins_with("▸") and hud.place_label.text.ends_with("group 4"), "a group chip on the HUD picks the group clicks place into")

	# Fire is greyed out with nothing to fire.
	rig.clear()
	_check(hud.buttons.fire.disabled, "Fire is greyed out with no charges placed")
	hud.set_preset("low")
	_check(hud.buttons.quality.text.begins_with("Quality: low"), "the Quality button names the preset in use")

	print("charge ui: ", failed, " failed")
	quit(1 if failed > 0 else 0)
