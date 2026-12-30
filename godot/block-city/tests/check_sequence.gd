extends SceneTree
## Checks the inventory and the demolition sequence without a window. The inventory lists every charge kind and picking
## one makes it what a click places (and the HUD and the charge panel follow). The sequence view groups charges,
## reorders them, sets delays and spacing by typing and by dragging, and moves whole groups in the firing order, and
## every change shows up in the firing plan in Charges; its preview visits the charges in firing order without setting
## anything off; Fire sets them off in that same order. Also the keys that open both, that a key typed into a text
## field stays there, and that picked charges glow in the world. Exits with an error code if anything fails.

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


func _process(_d: float) -> bool:
	if not done:
		done = true
		_run()
	return false


## The charges' order of going off, by the names given them in the test.
func _names(cs: Array, names: Dictionary) -> Array:
	return cs.map(func(c): return names.get(c, "?"))


func _run() -> void:
	var rig := Charges.new()
	get_root().add_child(rig)
	var ui := GameUi.new()
	get_root().add_child(ui)
	ui.setup(rig, 1)
	var inv := ui.inventory
	var seq := ui.sequence

	# The inventory: every kind is listed, with its symbol, line and numbers.
	var items := Placeables.items()
	_check(items.size() == Charges.KINDS.size() and inv.rows.size() == Charges.KINDS.size(), "the inventory lists one item per charge kind")
	var all_there := true
	for k in Charges.KINDS:
		var row := inv.row_for("charge:" + k)
		all_there = all_there and row != null and row.title.text == Placeables.short_name(k) and row.item.about != "" \
			and row.item.facts.begins_with("Reach") and row.icon.shape == Charges.KINDS[k].icon
	_check(all_there, "every kind has its name, what it does, its numbers and its symbol")
	print("inventory: ", items.map(func(it): return "%s: %s %s" % [it.name, it.about, it.facts]))
	_check(Placeables.by_category().size() == 1 and Placeables.by_category()[0][0] == "Charges", "the items are grouped by category")
	_check(not Placeables.choose("charge:nothing", rig) and rig.kind == "standard", "an unknown item can't be picked")

	# Opening and closing it: I and the HUD's button. It opens in a panel of its own, beside the map card.
	_key(KEY_I)
	_check(inv.visible and ui.is_open("inventory") and ui.hud.map_card.visible, "I opens the inventory in its own panel, the map card stays")
	_key(KEY_I)
	_check(not inv.visible and not ui.is_open("inventory") and ui.hud.map_card.visible, "I again closes it")
	ui.show_inventory(false)
	ui.panel.inventory_button.pressed.emit()
	_check(inv.visible, "the charge panel's Inventory button opens it")
	ui.show_inventory(false)
	ui.hud.inventory_button.pressed.emit()
	_check(inv.visible, "the HUD's Inventory button opens it")
	var keys: Array = Hud.HINTS.map(func(h): return h[0])
	_check(keys.has("I") and keys.has("L") and keys.has("Tab") and keys.has("B"), "the toolbar shows I and L alongside the other shortcuts")

	# Picking an item makes it what a click places, and the HUD and the charge panel follow.
	var row := inv.row_for("charge:breaker")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	row._gui_input(click)
	_check(rig.kind == "breaker" and row.selected and Placeables.active(rig) == "charge:breaker", "clicking an item makes it the kind a click places")
	_check(ui.hud.place_label.text.contains("Breaker") and ui.hud.place_icon.shape == "brick", "the HUD shows what a click places")
	_check(ui.panel.kind_pick.get_item_metadata(ui.panel.kind_pick.selected) == "breaker", "the charge panel follows the inventory")
	var placed := rig.add(Vector3(9, 0, 9))
	_check(placed.kind == "breaker" and row.count_label.text == "1 placed", "the next charge placed is the picked kind, and the inventory counts it")
	rig.remove(placed)
	ui.panel.kind_pick.select(1)
	ui.panel.kind_pick.item_selected.emit(1)
	var k1: String = ui.panel.kind_pick.get_item_metadata(1)
	_check(inv.row_for("charge:" + k1).selected and not row.selected, "the inventory follows the charge panel")
	_key(KEY_ESCAPE)
	_check(not inv.visible and not paused, "Esc closes the inventory before it pauses")
	rig.select_kind("standard")

	# The sequence view opens from L, the HUD, the charge panel and the pause menu.
	_key(KEY_L)
	_check(seq.visible and ui.is_open("sequence") and ui.is_open("toolbar"), "L opens the sequence in its own panel, and the toolbar stays")
	_key(KEY_L)
	_check(not seq.visible and not ui.is_open("sequence") and ui.is_open("toolbar"), "L again closes it")
	ui.hud.sequence_button.pressed.emit()
	_check(seq.visible, "the HUD's Sequence button opens it")
	_key(KEY_ESCAPE)
	_check(not seq.visible and not paused, "Esc closes the sequence before it pauses")
	ui.panel.sequence_button.pressed.emit()
	_check(seq.visible, "the charge panel's Sequence button opens it")
	ui.show_sequence(false)
	ui.open_pause()
	ui.pause.sequence_button.pressed.emit()
	_check(seq.visible and not paused and not ui.pause.visible, "the pause menu's Demolition sequence resumes and opens it")
	var rows_fit := true
	for g in Charges.GROUPS:
		rows_fit = rows_fit and seq.delay_boxes[g].get_parent().get_combined_minimum_size().y <= SequenceView.LANE
	_check(rows_fit, "each group's row of boxes fits its lane on the time axis")

	# A plan: A, B, C in group 1 and D, E in group 2.
	rig.select_group(0)
	var a := rig.add(Vector3(0, 0, 0))
	var b := rig.add(Vector3(1, 0, 0))
	var c := rig.add(Vector3(2, 0, 0))
	rig.select_group(1)
	var d := rig.add(Vector3(3, 0, 0))
	var e := rig.add(Vector3(4, 0, 0))
	var names := {a: "A", b: "B", c: "C", d: "D", e: "E"}
	rig.set_timing(0, 0.0, 0.25)
	rig.set_timing(1, 1.0, 0.0)
	_check(seq.count_labels[0].text == "3" and seq.count_labels[1].text == "2", "the sequence counts each group")

	# Picking charges lights them in the world.
	seq.pick([b])
	_check(b.lit and b.marker.material_override != null and not a.lit and seq.info.text.contains("2nd of 3"), "a picked charge glows in the world and is described")
	seq.pick([d], true)
	_check(seq.selected == [b, d] and b.lit and d.lit, "Shift+click adds to the picked charges")

	# Grouping: the picked charges go to group 3, after anything already there, keeping their order.
	seq.put_in_group(2)
	_check(b.group == 2 and d.group == 2 and _names(rig.members(2), names) == ["B", "D"] and _names(rig.members(0), names) == ["A", "C"], "Put picked in a group moves them there in order")
	_check(rig.band_material(b) == rig._group_material(2), "a moved charge's marker takes its new group's colour")
	rig.set_timing(2, 2.0, 0.5)
	_check(is_equal_approx(rig.time_of(b), 2.0) and is_equal_approx(rig.time_of(d), 2.5), "the firing plan follows the new group")

	# Reordering within a group.
	seq.pick([d])
	seq.move_picked(-1)
	_check(_names(rig.members(2), names) == ["D", "B"] and is_equal_approx(rig.time_of(d), 2.0) and is_equal_approx(rig.time_of(b), 2.5), "Sooner moves a charge ahead in its group and the plan follows")
	seq.later_button.pressed.emit()
	_check(_names(rig.members(2), names) == ["B", "D"], "Later moves it back")

	# Typing a delay and spacing into the boxes.
	seq.delay_boxes[0].value = 0.5
	seq.stagger_boxes[0].value = 0.3
	_check(is_equal_approx(rig.delay[0], 0.5) and is_equal_approx(rig.stagger[0], 0.3) and is_equal_approx(rig.time_of(c), 0.8), "typed delay and spacing set the group's timing")
	_check(is_equal_approx(ui.panel.delay_boxes[0].value, 0.5) and is_equal_approx(ui.panel.stagger_boxes[0].value, 0.3), "the charge panel shows the same timing")
	ui.panel.delay_boxes[0].value = 0.25
	_check(is_equal_approx(seq.delay_boxes[0].value, 0.25), "and the sequence shows the charge panel's")

	# Dragging on the time axis: a bar's body moves its delay, its right end sets its spacing.
	var tr := seq.track
	tr.size = Vector2(816, _track_height())
	var pps := tr.pps()
	# Group 1 holds A and C: press the bar between them, away from both.
	var from := Vector2((tr.spot(a).x + tr.spot(c).x) / 2.0, tr.lane_y(0))
	_check(tr.charge_at(from) == null and tr.bar_at(from) == 0, "the bar between two charges can be pressed on its own")
	tr.press(from, false)
	tr.drag_to(from + Vector2(pps * 0.5, 0))
	tr.release(from + Vector2(pps * 0.5, 0))
	_check(is_equal_approx(rig.delay[0], 0.75) and seq.focus_group == 0, "dragging a group's bar half a second along moves its delay half a second")
	var grip := Vector2(tr.bar(2).end.x - 1.0, tr.lane_y(2))
	_check(tr.charge_at(grip) == null and tr.grip_at(grip) == 2, "a bar's right end is a grip of its own")
	pps = tr.pps()
	tr.press(grip, false)
	tr.drag_to(grip + Vector2(pps * 0.5, 0))
	tr.release(grip + Vector2(pps * 0.5, 0))
	_check(is_equal_approx(rig.stagger[2], 1.0), "dragging a bar's end half a second further spreads its two charges to a second apart")

	# Dragging a charge onto another lane moves it to that group, at the place its time falls.
	pps = tr.pps()
	var from_c := tr.spot(c)
	var to_c := Vector2(tr.x_of(rig.delay[1] - 0.2), tr.lane_y(1))
	tr.press(from_c, false)
	tr.drag_to(to_c)
	tr.release(to_c)
	_check(c.group == 1 and _names(rig.members(1), names) == ["C", "E"], "dragging a charge onto another lane, ahead of its charges, puts it first there")
	rig.set_timing(1, 1.0, 0.5)
	tr.press(tr.spot(c), false)
	tr.release(tr.spot(c) + Vector2(pps * 2.0, 0))
	_check(_names(rig.members(1), names) == ["E", "C"], "dragging it along its lane past its neighbour puts it after")

	# Moving whole groups in the firing order.
	print("groups in firing order: ", rig.group_order(), " delays ", rig.delay)
	var before := rig.group_order()
	seq.focus_group = 2
	seq.refresh()
	seq.group_sooner_button.pressed.emit()
	var after := rig.group_order()
	_check(after.find(2) == before.find(2) - 1 and after.size() == before.size(), "Group sooner moves a group ahead of the one before it")
	seq.group_later_button.pressed.emit()
	_check(rig.group_order() == before, "Group later puts it back")

	# The schedule: what the plan says matches what the view shows.
	var plan := rig.timeline()
	var expected: Array = plan.map(func(p): return p[1])
	print("plan: ", plan.map(func(p): return "%s %.2f" % [names[p[1]], p[0]]))
	var times_ok := true
	for p in plan:
		times_ok = times_ok and is_equal_approx(p[0], rig.time_of(p[1])) and is_equal_approx(tr.spot(p[1]).x, tr.x_of(p[0]))
	_check(times_ok, "every charge sits on the axis at the time it goes off")

	# The preview: the marker visits every charge in firing order, lights each in turn, and fires nothing.
	seq.pick([])
	seq.start_preview()
	var lit_each := true
	var steps := 0
	var seen := 0
	while seq.previewing and steps < 2000:
		seq.preview_step(1.0 / 60.0)
		steps += 1
		if seq.visited.size() > seen:
			lit_each = lit_each and seq.visited[seq.visited.size() - 1].lit
			seen = seq.visited.size()
	print("preview: ", _names(seq.visited, names))
	_check(seq.visited == expected, "the preview visits every charge in firing order")
	_check(lit_each, "each charge glows in the world as the preview reaches it")
	_check(not rig.counting() and rig.count() == 5 and rig.history.is_empty() and rig.fired_list.is_empty(), "the preview sets nothing off")
	_check(not seq.previewing and not a.lit and not e.lit, "the preview stops by itself after the last charge and the glow goes")
	seq.preview_button.pressed.emit()
	seq.preview_step(0.1)
	rig.set_timing(5, 3.0, 0.0)
	_check(seq.previewing, "a change that leaves the order alone doesn't stop the preview")
	seq.move_picked(1)
	rig.move_in_group(e, 1)
	_check(not seq.previewing, "a change to the order stops the preview")
	rig.move_in_group(e, -1)
	plan = rig.timeline()
	expected = plan.map(func(p): return p[1])

	# Removing: the Remove button and Delete take away the picked charges, and nothing else.
	var g_extra := rig.add(Vector3(7, 0, 0))
	seq.pick([g_extra])
	seq.remove_button.pressed.emit()
	_check(rig.count() == 5 and not rig.list.has(g_extra) and seq.selected.is_empty(), "Remove takes away the picked charge")
	g_extra = rig.add(Vector3(7, 0, 0))
	seq.pick([g_extra])
	_key(KEY_DELETE)
	_check(rig.count() == 5 and not rig.list.has(g_extra), "Delete takes away the picked charge")

	# Keys typed into a box stay there.
	seq.delay_boxes[3].get_line_edit().grab_focus()
	_check(ui.typing(), "a focused box in the sequence counts as typing")
	seq.pick([a])
	_key(KEY_L)
	_key(KEY_I)
	_key(KEY_DELETE)
	_check(seq.visible and not inv.visible and rig.list.has(a), "L, I and Delete typed into a box don't reach the game")
	_key(KEY_ESCAPE)
	_check(not ui.typing() and seq.visible, "Esc while typing just leaves the box")
	plan = rig.timeline()
	expected = plan.map(func(p): return p[1])

	# Fire: the charges go off in the order the preview showed, at the times the plan gave.
	seq.fire_button.pressed.emit()
	_check(rig.counting() and seq.fire_button.disabled and seq.preview_button.disabled, "Fire starts the plan")
	var n := 0
	while rig.counting() and n < 2000:
		rig.step(1.0 / 60.0)
		n += 1
	print("fired: ", _names(rig.fired_list, names))
	_check(rig.fired_list == expected, "Fire sets the charges off in the order shown")
	var on_time := true
	for i in rig.history.size():
		on_time = on_time and absf(rig.history[i][0] - plan[i][0]) <= 1.0 / 60.0 + 1e-4
	_check(on_time and rig.history.size() == expected.size(), "each goes off at its planned time")
	_check(rig.count() == 0 and seq.info.text.begins_with("No charges"), "the sequence empties once they have gone off")

	print("sequence: ", failed, " failed")
	quit(1 if failed > 0 else 0)


## The time axis's height: its ruler and a lane per group.
func _track_height() -> float:
	return SequenceView.SequenceTrack.AXIS + SequenceView.LANE * Charges.GROUPS
