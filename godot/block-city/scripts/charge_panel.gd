class_name ChargePanel
extends PanelContainer
## The charge panel (Tab shows and hides it): which kind of charge a click places and which group it goes in, and for
## each group how long after firing it goes off and how far apart its charges go off. Fire sets the plan going.

var rig: Charges
var kind_pick: OptionButton
var group_buttons: Array[Button] = []
var delay_boxes: Array[SpinBox] = []
var stagger_boxes: Array[SpinBox] = []
var summary: Label
var fire_button: Button
var group_hint: ButtonGroup


func setup(r: Charges) -> void:
	rig = r
	position = Vector2(16, 44)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.07, 0.82)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var title := Label.new()
	title.text = "Charges   (click: place · Ctrl+click: remove · B: fire · Tab: hide)"
	box.add_child(title)

	var kind_row := HBoxContainer.new()
	box.add_child(kind_row)
	var kl := Label.new()
	kl.text = "Kind"
	kl.custom_minimum_size.x = 60
	kind_row.add_child(kl)
	kind_pick = OptionButton.new()
	for k in Charges.KINDS:
		kind_pick.add_item(Charges.KINDS[k].label)
		kind_pick.set_item_metadata(kind_pick.item_count - 1, k)
	kind_pick.item_selected.connect(func(idx): rig.kind = kind_pick.get_item_metadata(idx))
	kind_row.add_child(kind_pick)

	var head := HBoxContainer.new()
	box.add_child(head)
	for t in [["Group", 150], ["Delay s", 90], ["Apart s", 90], ["", 60]]:
		var l := Label.new()
		l.text = t[0]
		l.custom_minimum_size.x = t[1]
		l.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
		head.add_child(l)

	group_hint = ButtonGroup.new()
	for g in Charges.GROUPS:
		var row := HBoxContainer.new()
		box.add_child(row)
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group_hint
		b.custom_minimum_size.x = 150
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_color_override("font_color", Charges.GROUP_COLORS[g])
		b.add_theme_color_override("font_pressed_color", Charges.GROUP_COLORS[g].lightened(0.3))
		b.pressed.connect(func(): rig.group = g)
		row.add_child(b)
		group_buttons.append(b)
		var d := _spin(rig.delay[g], 0.0, 30.0)
		d.value_changed.connect(func(v):
			rig.delay[g] = v
			_refresh())
		row.add_child(d)
		delay_boxes.append(d)
		var s := _spin(rig.stagger[g], 0.0, 5.0)
		s.value_changed.connect(func(v):
			rig.stagger[g] = v
			_refresh())
		row.add_child(s)
		stagger_boxes.append(s)
		var c := Button.new()
		c.text = "Clear"
		c.pressed.connect(func(): rig.clear(g))
		row.add_child(c)
	group_buttons[0].button_pressed = true

	var foot := HBoxContainer.new()
	box.add_child(foot)
	fire_button = Button.new()
	fire_button.text = "Fire"
	fire_button.pressed.connect(func(): rig.fire())
	foot.add_child(fire_button)
	var clear_all := Button.new()
	clear_all.text = "Clear all"
	clear_all.pressed.connect(func(): rig.clear())
	foot.add_child(clear_all)
	summary = Label.new()
	foot.add_child(summary)
	rig.changed.connect(_refresh)
	_refresh()


func _spin(v: float, lo: float, hi: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.05
	s.value = v
	s.custom_minimum_size.x = 90
	s.select_all_on_focus = true
	return s


func _refresh() -> void:
	if rig == null:
		return
	for g in Charges.GROUPS:
		group_buttons[g].text = "Group %d  (%d)" % [g + 1, rig.count(g)]
	if rig.counting():
		summary.text = "  firing… %.1f s" % rig.clock
	else:
		summary.text = "  %d placed, last goes off at %.2f s" % [rig.count(), rig.length()]
	fire_button.disabled = rig.counting() or rig.count() == 0


func _process(_dt: float) -> void:
	if visible and rig and rig.counting():
		_refresh()
