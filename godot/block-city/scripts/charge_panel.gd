class_name ChargePanel
extends PanelContainer
## The charge panel (Tab shows and hides it): which kind of charge a click places and which group it goes in, and for
## each group how long after firing it goes off and how far apart its charges go off. Fire sets the plan going, and
## Sequence opens the demolition sequence to plan the order on a time axis (both edit the same plan in Charges).
## It takes its look from the shared UI theme (UiTheme) and sits at the top right of the screen.

signal open_sequence
signal open_inventory
signal open_payload

var rig: Charges
var kind_pick: OptionButton
var kind_about: Label
var group_buttons: Array[Button] = []
var count_labels: Array[Label] = []
var delay_boxes: Array[SpinBox] = []
var stagger_boxes: Array[SpinBox] = []
var summary: Label
var fire_button: Button
var clear_all_button: Button
var sequence_button: Button
var inventory_button: Button
var group_hint: ButtonGroup
var payload_line: Label
var payload_button: Button


func setup(r: Charges) -> void:
	rig = r
	name = "ChargePanel"
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Top right, growing to the left as wide as its contents need.
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -12
	offset_right = -12
	offset_top = 12
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)

	var top := HBoxContainer.new()
	box.add_child(top)
	var title := UiTheme.label("Charges", "HeaderLabel")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(UiTheme.label("Tab hides this", "DimLabel"))
	box.add_child(UiTheme.label("Place, Remove and Pick on the toolbar set what a click does.\nEach charge shows its group's colour and its firing number.", "DimLabel"))

	# The kind a click places.
	box.add_child(HSeparator.new())
	var kind_head := HBoxContainer.new()
	box.add_child(kind_head)
	var kind_title := UiTheme.label("Kind", "HeaderLabel")
	kind_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kind_head.add_child(kind_title)
	inventory_button = UiTheme.button("Inventory  I", func(): open_inventory.emit(), "SmallButton")
	inventory_button.tooltip_text = "Everything you can place, with what each does"
	kind_head.add_child(inventory_button)
	kind_pick = OptionButton.new()
	for k in Charges.KINDS:
		kind_pick.add_item(Placeables.short_name(k))
		kind_pick.set_item_metadata(kind_pick.item_count - 1, k)
		kind_pick.set_item_tooltip(kind_pick.item_count - 1, str(Charges.KINDS[k].get("about", "")))
	kind_pick.item_selected.connect(func(idx):
		rig.select_kind(kind_pick.get_item_metadata(idx))
		_refresh())
	box.add_child(kind_pick)
	kind_about = UiTheme.label("", "DimLabel")
	box.add_child(kind_about)

	# What each new charge carries (size, shape, mix, pulses): a line here, set in the Payload panel.
	var pay_row := HBoxContainer.new()
	box.add_child(pay_row)
	payload_line = UiTheme.label("", "DimLabel")
	payload_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pay_row.add_child(payload_line)
	payload_button = UiTheme.button("Payload  P", func(): open_payload.emit(), "SmallButton")
	payload_button.tooltip_text = "Set the size, shape, mix and pulses of new charges"
	pay_row.add_child(payload_button)

	# The groups: pick the one clicks go into, and set each one's delay and spacing.
	box.add_child(HSeparator.new())
	box.add_child(UiTheme.label("Groups", "HeaderLabel"))
	box.add_child(UiTheme.label("Each group goes off its delay after Fire, its charges\none after another, this far apart.", "DimLabel"))
	var grid := GridContainer.new()
	grid.columns = 5
	box.add_child(grid)
	for t in ["Group", "Placed", "Delay", "Apart", ""]:
		grid.add_child(UiTheme.label(t, "DimLabel"))
	group_hint = ButtonGroup.new()
	for g in Charges.GROUPS:
		var col: Color = Charges.GROUP_COLORS[g]
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group_hint
		b.custom_minimum_size.x = 104
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "●  Group %d" % (g + 1)
		b.tooltip_text = "Clicks place charges in group %d" % (g + 1)
		b.add_theme_color_override("font_color", col)
		b.add_theme_color_override("font_hover_color", col.lightened(0.25))
		b.add_theme_color_override("font_pressed_color", col.lightened(0.3))
		b.add_theme_color_override("font_hover_pressed_color", col.lightened(0.4))
		b.add_theme_color_override("font_focus_color", col)
		b.pressed.connect(func(): rig.select_group(g))
		grid.add_child(b)
		group_buttons.append(b)
		var n := UiTheme.label("0")
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.custom_minimum_size.x = 48
		grid.add_child(n)
		count_labels.append(n)
		var d := _spin(rig.delay[g], 0.0, 30.0)
		d.tooltip_text = "Seconds after Fire before group %d's first charge goes off" % (g + 1)
		d.value_changed.connect(func(v): rig.set_timing(g, v, rig.stagger[g]))
		grid.add_child(d)
		delay_boxes.append(d)
		var s := _spin(rig.stagger[g], 0.0, 5.0)
		s.tooltip_text = "Seconds between one charge of group %d and the next" % (g + 1)
		s.value_changed.connect(func(v): rig.set_timing(g, rig.delay[g], v))
		grid.add_child(s)
		stagger_boxes.append(s)
		var c := UiTheme.button("Clear", func(): rig.clear(g), "SmallButton")
		c.tooltip_text = "Take away group %d's charges" % (g + 1)
		grid.add_child(c)
	group_buttons[0].button_pressed = true

	# What the plan does, and the buttons that act on it.
	box.add_child(HSeparator.new())
	summary = UiTheme.label("", "DimLabel")
	box.add_child(summary)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(foot)
	sequence_button = UiTheme.button("Sequence  L", func(): open_sequence.emit())
	sequence_button.tooltip_text = "Plan the order the charges go off in, on a time axis"
	foot.add_child(sequence_button)
	clear_all_button = UiTheme.button("Clear all", func(): rig.clear())
	foot.add_child(clear_all_button)
	fire_button = UiTheme.button("Fire", func(): rig.fire(), "AccentButton")
	fire_button.custom_minimum_size.x = 110
	foot.add_child(fire_button)
	rig.changed.connect(_refresh)
	_refresh()


func _spin(v: float, lo: float, hi: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.05
	s.value = v
	s.suffix = "s"
	s.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.custom_minimum_size.x = 96
	s.select_all_on_focus = true
	return s


func _refresh() -> void:
	if rig == null:
		return
	# Follow the plan when something other than the panel changes it (the scripted demolitions set groups and kinds).
	for g in Charges.GROUPS:
		count_labels[g].text = str(rig.count(g))
		count_labels[g].modulate.a = 1.0 if rig.count(g) > 0 else 0.45
		if not is_equal_approx(delay_boxes[g].value, rig.delay[g]):
			delay_boxes[g].set_value_no_signal(rig.delay[g])
		if not is_equal_approx(stagger_boxes[g].value, rig.stagger[g]):
			stagger_boxes[g].set_value_no_signal(rig.stagger[g])
	if rig.group >= 0 and rig.group < group_buttons.size() and not group_buttons[rig.group].button_pressed:
		# Setting button_pressed sends toggled, not pressed, so this doesn't feed back into rig.group.
		group_buttons[rig.group].button_pressed = true
	for i in kind_pick.item_count:
		if kind_pick.get_item_metadata(i) == rig.kind and kind_pick.selected != i:
			kind_pick.select(i)
	kind_about.text = str(Charges.KINDS.get(rig.kind, {}).get("about", ""))
	payload_line.text = "Payload: " + Charges.describe_payload(rig.kind, rig.payload)
	if rig.counting():
		summary.text = "Firing… %.1f s" % rig.clock
	elif rig.count() == 0:
		summary.text = "No charges placed yet."
	else:
		summary.text = "%d placed. The last goes off %.2f s after Fire." % [rig.count(), rig.length()]
	fire_button.disabled = rig.counting() or rig.count() == 0
	clear_all_button.disabled = rig.count() == 0 and not rig.counting()


func _process(_dt: float) -> void:
	if visible and rig and rig.counting():
		_refresh()
