class_name PayloadEditor
extends VBoxContainer
## The payload controls: what each new charge carries on top of its kind (see Charges.PAYLOAD_DEFAULT). Size is a
## dial from 1 to 10 (5 is the standard), Shape spreads the reach (Round, Cut, Band, Heave), Mix splits the work
## between breaking and shoving, and Pulses sets how many times it goes off at its spot. All of them are game
## settings, worked out by the blast and the structural check: none of them stands for a real device.
##
## A self-contained block: the charge panel holds it today, and any other panel (a movable one, say) can hold it the
## same way, by making one and calling setup(rig). It edits Charges.payload for new charges; "Give to picked" copies
## the whole payload onto the charges picked in the sequence view (picked is a Callable returning them).

var rig: Charges
var picked := Callable()          # returns the charges picked elsewhere (the sequence view), or an empty array
var size_slider: HSlider
var size_value: Label
var shape_buttons := {}           # shape key -> Button
var shape_about: Label
var mix_slider: HSlider
var mix_value: Label
var pulse_pick: OptionButton
var summary: Label
var give_button: Button
var reset_button: Button
var _quiet := false               # set while the controls are being brought in line with the plan


func setup(r: Charges) -> void:
	rig = r
	name = "PayloadEditor"
	add_theme_constant_override("separation", 5)

	var head := HBoxContainer.new()
	add_child(head)
	var title := UiTheme.label("New charges carry", "HeaderLabel")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	reset_button = UiTheme.button("Reset", func(): rig.reset_payload(), "SmallButton")
	reset_button.tooltip_text = "Back to a standard payload: size 5, round, even mix, the kind's own pulses"
	head.add_child(reset_button)
	give_button = UiTheme.button("Give to picked", _give, "SmallButton")
	give_button.tooltip_text = "Give this payload to the charges picked in the sequence view"
	head.add_child(give_button)

	var grid := GridContainer.new()
	grid.columns = 2
	add_child(grid)

	# Size: a dial from 1 to 10.
	grid.add_child(UiTheme.label("Size", "DimLabel"))
	var size_row := HBoxContainer.new()
	size_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(size_row)
	size_slider = HSlider.new()
	size_slider.min_value = Charges.SIZE_MIN
	size_slider.max_value = Charges.SIZE_MAX
	size_slider.step = 1
	size_slider.tick_count = Charges.SIZE_MAX - Charges.SIZE_MIN + 1
	size_slider.ticks_on_borders = true
	size_slider.custom_minimum_size.x = 170
	size_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_slider.tooltip_text = "How much the charge carries: each step reaches about 15% further and hits that much harder"
	size_slider.value_changed.connect(func(v): if not _quiet: rig.set_payload("size", int(v)))
	size_row.add_child(size_slider)
	size_value = UiTheme.label("")
	size_value.custom_minimum_size.x = 96
	size_row.add_child(size_value)

	# Shape: one button each.
	grid.add_child(UiTheme.label("Shape", "DimLabel"))
	var shape_row := HBoxContainer.new()
	grid.add_child(shape_row)
	var group := ButtonGroup.new()
	for k in Charges.SHAPES:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.text = Charges.SHAPES[k].label
		b.tooltip_text = Charges.SHAPES[k].about
		b.theme_type_variation = "SmallButton"
		b.pressed.connect(func(): if not _quiet: rig.set_payload("shape", k))
		shape_row.add_child(b)
		shape_buttons[k] = b
	grid.add_child(Control.new())
	shape_about = UiTheme.label("", "DimLabel")
	shape_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	shape_about.custom_minimum_size.x = 260
	grid.add_child(shape_about)

	# Mix: shatter on the left, shove on the right.
	grid.add_child(UiTheme.label("Mix", "DimLabel"))
	var mix_row := HBoxContainer.new()
	grid.add_child(mix_row)
	mix_row.add_child(UiTheme.label("Shatter", "DimLabel"))
	mix_slider = HSlider.new()
	mix_slider.min_value = -1.0
	mix_slider.max_value = 1.0
	mix_slider.step = 0.25
	mix_slider.tick_count = 9
	mix_slider.custom_minimum_size.x = 120
	mix_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mix_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mix_slider.tooltip_text = "Shatter breaks more right by the charge and cracks harder further out, but throws little.\nShove breaks less and throws what it frees much harder and further."
	mix_slider.value_changed.connect(func(v): if not _quiet: rig.set_payload("mix", v))
	mix_row.add_child(mix_slider)
	mix_row.add_child(UiTheme.label("Shove", "DimLabel"))
	grid.add_child(Control.new())
	mix_value = UiTheme.label("", "DimLabel")
	grid.add_child(mix_value)

	# Pulses: the kind's own number, or 1 to MAX_PULSES.
	grid.add_child(UiTheme.label("Pulses", "DimLabel"))
	pulse_pick = OptionButton.new()
	pulse_pick.add_item("Kind's own")
	pulse_pick.set_item_metadata(0, 0)
	for n in range(1, Charges.MAX_PULSES + 1):
		pulse_pick.add_item("%d" % n if n > 1 else "1 (once)")
		pulse_pick.set_item_metadata(pulse_pick.item_count - 1, n)
	pulse_pick.tooltip_text = "How many times it goes off at its spot, %.2f s apart: each pulse breaks what the last one loosened" % Charges.ECHO_GAP
	pulse_pick.item_selected.connect(func(i): if not _quiet: rig.set_payload("pulses", int(pulse_pick.get_item_metadata(i))))
	grid.add_child(pulse_pick)

	summary = UiTheme.label("", "DimLabel")
	add_child(summary)
	rig.changed.connect(refresh)
	refresh()


func _picked() -> Array:
	return picked.call() if picked.is_valid() else []


func _give() -> void:
	rig.apply_payload(_picked())


## Brings the controls in line with the payload (the panel, the sequence view or a script may have changed it).
func refresh() -> void:
	if rig == null:
		return
	var p: Dictionary = rig.payload
	_quiet = true
	size_slider.set_value_no_signal(p.size)
	mix_slider.set_value_no_signal(p.mix)
	for k in shape_buttons:
		shape_buttons[k].set_pressed_no_signal(k == p.shape)
	for i in pulse_pick.item_count:
		if int(pulse_pick.get_item_metadata(i)) == int(p.pulses) and pulse_pick.selected != i:
			pulse_pick.select(i)
	_quiet = false
	size_value.text = "%d  %s" % [p.size, Charges.size_name(p.size)]
	shape_about.text = str(Charges.SHAPES[p.shape].about)
	var m: float = p.mix
	if absf(m) < 0.01:
		mix_value.text = "Even: breaks and throws as the kind does"
	elif m < 0.0:
		mix_value.text = "Shatter %d%%: breaks %d%% further out, throws %d%% less" % [roundi(-m * 100),
			roundi((Charges.mix_factors(p).x - 1.0) * 100), roundi((1.0 - Charges.mix_factors(p).y) * 100)]
	else:
		mix_value.text = "Shove %d%%: throws %d%% harder, breaks %d%% less far" % [roundi(m * 100),
			roundi((Charges.mix_factors(p).y - 1.0) * 100), roundi((1.0 - Charges.mix_factors(p).x) * 100)]
	var n := Charges.pulses_of(rig.kind, p)
	pulse_pick.set_item_text(0, "Kind's own (%d)" % Charges.pulses_of(rig.kind, {"pulses": 0}))
	pulse_pick.disabled = Charges.mode_of(rig.kind) == "weaken"
	summary.text = "New charges: %s. Reach %d%% of a standard charge%s." % [Charges.describe_payload(rig.kind, p),
		roundi(Charges.power_of(p) * 100), "" if n <= 1 else ", %d pulses" % n]
	var some := not _picked().is_empty()
	give_button.disabled = not some or rig.counting()
	give_button.tooltip_text = "Give this payload to the %d charges picked in the sequence view" % _picked().size() if some else "Pick charges in the sequence view (L) to give them this payload"
	reset_button.disabled = p == Charges.PAYLOAD_DEFAULT
