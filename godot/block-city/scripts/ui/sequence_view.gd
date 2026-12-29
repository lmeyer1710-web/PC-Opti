class_name SequenceView
extends PanelContainer
## The demolition sequence (L, the HUD's button, the charge panel or the pause menu): every placed charge on a time
## axis, one lane per group, so a staged demolition can be planned and checked before anything goes off.
##
## Each group is a bar on its lane that starts at the group's delay; its charges sit along it as far apart as the
## group's spacing, each a dot in its group's colour with its number: its place in the whole firing order, the same
## number its badge shows in the world. Drag a bar to change the delay, drag its right end to change the
## spacing, or type both in the boxes on the left. Drag a charge along its lane to change its place in the group, or
## onto another lane to move it to that group. Click a charge to pick it (Shift or Ctrl+click picks several): picked
## charges glow in the world, and the buttons below put them in a group, move them sooner or later in their group, or
## take them away (Delete does too). Preview runs a marker along the axis and lights each charge in the world as its
## turn comes, without setting anything off; Fire sets the plan going.
##
## It edits the same plan as the charge panel (Charges), so the two always agree. It sits along the bottom of the
## screen, where the key hints usually are.

const LANE := 32.0

## Sent whenever the view refreshes, so a panel acting on the picked charges (the payload block) can follow.
signal picked_changed

var rig: Charges
var track: SequenceTrack
var selected: Array = []          # the picked charges
var focus_group := 0              # the group the group buttons act on: the last lane or charge clicked
var previewing := false
var preview_t := 0.0
var visited: Array = []           # the charges the preview has reached, in the order it reached them
var _plan: Array = []             # the firing plan the preview runs along ([time, Charge], as Charges.timeline())
var _flash := {}                  # charge -> preview time it was reached, to light it for a moment

var group_buttons: Array[Button] = []
var count_labels: Array[Label] = []
var delay_boxes: Array[SpinBox] = []
var stagger_boxes: Array[SpinBox] = []
var put_buttons: Array[Button] = []
var sooner_button: Button
var later_button: Button
var group_sooner_button: Button
var group_later_button: Button
var remove_button: Button
var preview_button: Button
var fire_button: Button
var info: Label


func setup(r: Charges) -> void:
	rig = r
	name = "SequenceView"
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Along the bottom, the full width less a margin, as tall as its contents.
	anchor_left = 0.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 12
	offset_right = -12
	offset_top = -12
	offset_bottom = -12
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)

	var top := HBoxContainer.new()
	box.add_child(top)
	var title := UiTheme.label("Demolition sequence", "HeaderLabel")
	top.add_child(title)
	var help := UiTheme.label("Drag a bar to change when its group goes off, and its end to change the spacing. Drag a charge to reorder it or move it to another lane. Shift+click picks several.", "DimLabel")
	help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	help.clip_text = true
	top.add_child(help)
	top.add_child(UiTheme.label("L hides this", "DimLabel"))

	# The lanes: a row of controls per group on the left, the time axis on the right, row for row.
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	box.add_child(body)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	body.add_child(left)
	var head := _row()
	head.custom_minimum_size.y = SequenceTrack.AXIS
	for t in [["Group", 104], ["", 40], ["Delay", 92], ["Apart", 92]]:
		var l := UiTheme.label(t[0], "DimLabel")
		l.custom_minimum_size.x = t[1]
		head.add_child(l)
	left.add_child(head)
	for g in Charges.GROUPS:
		var row := _row()
		left.add_child(row)
		var col: Color = Charges.GROUP_COLORS[g]
		var b := UiTheme.button("●  Group %d" % (g + 1), func(): pick_group(g), "SmallButton")
		b.custom_minimum_size.x = 104
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = "Pick every charge in group %d" % (g + 1)
		_tint(b, col)
		row.add_child(b)
		group_buttons.append(b)
		var n := UiTheme.label("0", "DimLabel")
		n.custom_minimum_size.x = 40
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(n)
		count_labels.append(n)
		var d := _spin(rig.delay[g], 30.0)
		d.tooltip_text = "Seconds after Fire before group %d's first charge goes off" % (g + 1)
		d.value_changed.connect(func(v): rig.set_timing(g, v, rig.stagger[g]))
		row.add_child(d)
		delay_boxes.append(d)
		var s := _spin(rig.stagger[g], 5.0)
		s.tooltip_text = "Seconds between one charge of group %d and the next" % (g + 1)
		s.value_changed.connect(func(v): rig.set_timing(g, rig.delay[g], v))
		row.add_child(s)
		stagger_boxes.append(s)
	track = SequenceTrack.new()
	track.view = self
	track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track.custom_minimum_size = Vector2(360, SequenceTrack.AXIS + LANE * Charges.GROUPS)
	body.add_child(track)

	# What can be done with the picked charges and the plan.
	box.add_child(HSeparator.new())
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 6)
	box.add_child(tools)
	tools.add_child(UiTheme.label("Put picked in", "DimLabel"))
	for g in Charges.GROUPS:
		var b := UiTheme.button("● %d" % (g + 1), func(): put_in_group(g), "SmallButton")
		b.tooltip_text = "Move the picked charges to group %d, after the ones already there" % (g + 1)
		_tint(b, Charges.GROUP_COLORS[g])
		tools.add_child(b)
		put_buttons.append(b)
	tools.add_child(VSeparator.new())
	sooner_button = UiTheme.button("◀ Sooner", func(): move_picked(-1), "SmallButton")
	sooner_button.tooltip_text = "Move the picked charges one place sooner in their group"
	tools.add_child(sooner_button)
	later_button = UiTheme.button("Later ▶", func(): move_picked(1), "SmallButton")
	later_button.tooltip_text = "Move the picked charges one place later in their group"
	tools.add_child(later_button)
	remove_button = UiTheme.button("Remove", remove_picked, "SmallButton")
	remove_button.tooltip_text = "Take the picked charges away (Delete)"
	tools.add_child(remove_button)
	tools.add_child(VSeparator.new())
	group_sooner_button = UiTheme.button("◀ Group sooner", func(): rig.shift_group(focus_group, -1), "SmallButton")
	group_sooner_button.tooltip_text = "Have the picked group go off before the group ahead of it"
	tools.add_child(group_sooner_button)
	group_later_button = UiTheme.button("Group later ▶", func(): rig.shift_group(focus_group, 1), "SmallButton")
	group_later_button.tooltip_text = "Have the picked group go off after the group behind it"
	tools.add_child(group_later_button)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.add_child(gap)
	preview_button = UiTheme.button("Preview", toggle_preview)
	preview_button.tooltip_text = "Light each charge in turn, in the order they will go off, without firing"
	tools.add_child(preview_button)
	fire_button = UiTheme.button("Fire", fire, "AccentButton")
	fire_button.custom_minimum_size.x = 110
	tools.add_child(fire_button)
	info = UiTheme.label("", "DimLabel")
	box.add_child(info)

	rig.changed.connect(_on_changed)
	refresh()


func _row() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.custom_minimum_size.y = LANE
	h.add_theme_constant_override("separation", 6)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	return h


func _tint(b: Button, col: Color) -> void:
	b.add_theme_color_override("font_color", col)
	b.add_theme_color_override("font_hover_color", col.lightened(0.25))
	b.add_theme_color_override("font_pressed_color", col.lightened(0.3))
	b.add_theme_color_override("font_focus_color", col)


func _spin(v: float, hi: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = 0.0
	s.max_value = hi
	s.step = 0.05
	s.value = v
	s.suffix = "s"
	s.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.custom_minimum_size.x = 92
	s.select_all_on_focus = true
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return s


## Picks charges: only these, or added to the picked ones (Shift or Ctrl+click).
func pick(cs: Array, add := false) -> void:
	if not add:
		selected.clear()
	for c in cs:
		if add and selected.has(c):
			selected.erase(c)
		elif not selected.has(c):
			selected.append(c)
	if not cs.is_empty():
		focus_group = cs[cs.size() - 1].group
	refresh()


func pick_group(g: int) -> void:
	focus_group = g
	pick(rig.members(g))


func put_in_group(g: int) -> void:
	rig.regroup(selected, g)
	focus_group = g
	refresh()


## Moves every picked charge one place sooner or later in its group, the ones nearest that end first so they keep
## their order among themselves.
func move_picked(step: int) -> void:
	var cs := selected.duplicate()
	cs.sort_custom(func(a, b): return rig.index_in_group(a) < rig.index_in_group(b))
	if step > 0:
		cs.reverse()
	for c in cs:
		rig.move_in_group(c, step)


func remove_picked() -> void:
	var cs := selected.duplicate()
	selected.clear()
	for c in cs:
		rig.remove(c)
	refresh()


func fire() -> void:
	stop_preview()
	selected.clear()
	rig.highlight([])
	rig.fire()


func toggle_preview() -> void:
	if previewing:
		stop_preview()
	else:
		start_preview()


## Runs a marker along the time axis from Fire to the last charge, lighting each charge in the world as its turn comes.
## Nothing goes off: the plan is only read.
func start_preview() -> void:
	if rig.count() == 0 or rig.counting():
		return
	_plan = rig.timeline()
	visited.clear()
	_flash.clear()
	preview_t = 0.0
	previewing = true
	preview_step(0.0)


func stop_preview() -> void:
	if not previewing:
		return
	previewing = false
	_flash.clear()
	refresh()


## Moves the preview on by dt seconds of plan time.
func preview_step(dt: float) -> void:
	if not previewing:
		return
	preview_t += dt
	while visited.size() < _plan.size() and _plan[visited.size()][0] <= preview_t + 1e-6:
		var c: Charges.Charge = _plan[visited.size()][1]
		visited.append(c)
		_flash[c] = preview_t
	if visited.size() >= _plan.size() and preview_t > _plan[_plan.size() - 1][0] + 0.8:
		stop_preview()
		return
	_light()
	preview_button.text = "Stop preview"
	track.queue_redraw()


## The charges glowing in the world: the picked ones, and any the preview reached in the last moment.
func lit() -> Array:
	var out := selected.duplicate()
	for c in _flash:
		if preview_t - _flash[c] < 0.35 and not out.has(c):
			out.append(c)
	return out


func _light() -> void:
	rig.highlight(lit())


func _on_changed() -> void:
	# A change to the plan while the preview runs would leave it showing an old order, so it stops.
	if previewing and (rig.counting() or rig.timeline() != _plan):
		previewing = false
		_flash.clear()
	refresh()


func refresh() -> void:
	if rig == null:
		return
	selected = selected.filter(func(c): return rig.list.has(c))
	for g in Charges.GROUPS:
		var n := rig.count(g)
		count_labels[g].text = str(n)
		count_labels[g].modulate.a = 1.0 if n > 0 else 0.45
		if not is_equal_approx(delay_boxes[g].value, rig.delay[g]):
			delay_boxes[g].set_value_no_signal(rig.delay[g])
		if not is_equal_approx(stagger_boxes[g].value, rig.stagger[g]):
			stagger_boxes[g].set_value_no_signal(rig.stagger[g])
		group_buttons[g].text = ("▸ " if g == focus_group else "●  ") + "Group %d" % (g + 1)
	var none := selected.is_empty()
	var editing := not rig.counting()
	for b in put_buttons:
		b.disabled = none or not editing
	sooner_button.disabled = none or not editing
	later_button.disabled = none or not editing
	remove_button.disabled = none or not editing
	var order := rig.group_order()
	var at := order.find(focus_group)
	group_sooner_button.disabled = at <= 0 or not editing
	group_later_button.disabled = at < 0 or at >= order.size() - 1 or not editing
	group_sooner_button.text = "◀ Group %d sooner" % (focus_group + 1)
	group_later_button.text = "Group %d later ▶" % (focus_group + 1)
	fire_button.disabled = rig.count() == 0 or not editing
	preview_button.disabled = rig.count() == 0 or not editing
	preview_button.text = "Stop preview" if previewing else "Preview"
	info.text = describe()
	_light()
	track.queue_redraw()
	picked_changed.emit()


## A line on what is picked, or on the plan as a whole.
func describe() -> String:
	if rig.counting():
		return "Firing… %.1f s" % rig.clock
	if rig.count() == 0:
		return "No charges placed yet. Click the block to place some, then plan their order here."
	if selected.size() == 1:
		var c: Charges.Charge = selected[0]
		var line := "Charge %d: %s (%s), group %d, %s of %d in its group, goes off %.2f s after Fire" % [c.number,
			Placeables.short_name(c.kind), Charges.describe_payload(c.kind, c.payload), c.group + 1,
			ordinal(rig.index_in_group(c) + 1), rig.count(c.group), rig.time_of(c)]
		var with := rig.together_with(c)
		if not with.is_empty():
			line += ", together with " + ", ".join(with.map(func(o): return str(o.number)))
		return line + "."
	if selected.size() > 1:
		var nums: Array = selected.map(func(c): return c.number)
		nums.sort()
		return "%d charges picked: %s." % [selected.size(), ", ".join(nums.map(func(n): return str(n)))]
	var order := rig.group_order()
	var steps: Array[String] = []
	for g in order:
		steps.append("group %d at %.2f s" % [g + 1, rig.delay[g]])
	return "%d placed. Goes off %s; the last at %.2f s." % [rig.count(), ", then ".join(steps), rig.length()]


static func ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suffix]


func _process(dt: float) -> void:
	if visible and previewing:
		preview_step(dt)
	elif visible and rig and rig.counting():
		info.text = describe()


## The time axis: the lanes, the group bars, the charges on them and the preview marker, drawn in code, and the
## dragging that edits them.
class SequenceTrack extends Control:
	const AXIS := 24.0
	const PAD := 16.0
	const DOT := 8.0
	const GRIP := 7.0

	var view: SequenceView
	var _drag := ""                 # "", "delay", "space" or "item"
	var _drag_group := -1
	var _drag_charge: Charges.Charge
	var _drag_from := Vector2.ZERO
	var _drag_value := 0.0
	var _drag_pos := Vector2.ZERO
	var _frozen_span := -1.0        # the axis keeps its scale while something is dragged along it

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		tooltip_text = " "

	func span() -> float:
		if _frozen_span > 0.0:
			return _frozen_span
		return maxf(view.rig.length() + 1.0, 4.0)

	func pps() -> float:
		return maxf(size.x - PAD * 2.0, 50.0) / span()

	func x_of(t: float) -> float:
		return PAD + t * pps()

	func t_of(x: float) -> float:
		return (x - PAD) / pps()

	func lane_y(g: int) -> float:
		return AXIS + (g + 0.5) * SequenceView.LANE

	func lane_at(y: float) -> int:
		return clampi(int(floor((y - AXIS) / SequenceView.LANE)), 0, Charges.GROUPS - 1)

	func spot(c: Charges.Charge) -> Vector2:
		return Vector2(x_of(view.rig.time_of(c)), lane_y(c.group))

	## A group's bar, from its first charge to a little past its last, leaving room at the right end for the grip.
	func bar(g: int) -> Rect2:
		var ms := view.rig.members(g)
		if ms.is_empty():
			return Rect2()
		var x0 := x_of(view.rig.delay[g]) - DOT - 4.0
		var x1 := x_of(view.rig.time_of(ms[ms.size() - 1])) + DOT + 10.0
		return Rect2(x0, lane_y(g) - SequenceView.LANE * 0.36, x1 - x0, SequenceView.LANE * 0.72)

	func charge_at(p: Vector2) -> Charges.Charge:
		var best: Charges.Charge = null
		var d := DOT + 3.0
		for c in view.rig.list:
			var e := spot(c).distance_to(p)
			if e < d:
				d = e
				best = c
		return best

	func grip_at(p: Vector2) -> int:
		for g in Charges.GROUPS:
			var r := bar(g)
			if r.has_area() and view.rig.count(g) > 1 and absf(p.x - r.end.x) <= GRIP and absf(p.y - lane_y(g)) <= r.size.y / 2:
				return g
		return -1

	func bar_at(p: Vector2) -> int:
		for g in Charges.GROUPS:
			if bar(g).has_point(p):
				return g
		return -1

	func _tick_step() -> float:
		for s in [0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0]:
			if s * pps() >= 56.0:
				return s
		return 10.0

	func _draw() -> void:
		var rig := view.rig
		var font := get_theme_default_font()
		# The lanes, the focused one a little lighter.
		for g in Charges.GROUPS:
			var y := AXIS + g * SequenceView.LANE
			var shade := 0.05 if g == view.focus_group else (0.025 if g % 2 == 0 else 0.0)
			draw_rect(Rect2(0, y, size.x, SequenceView.LANE), Color(1, 1, 1, shade))
		# The axis: a tick and a time every so often, and a faint line down through the lanes.
		var step := _tick_step()
		var t := 0.0
		while x_of(t) < size.x:
			var x := x_of(t)
			draw_line(Vector2(x, AXIS - 6), Vector2(x, size.y), Color(1, 1, 1, 0.07), 1.0)
			if t > 0.0:   # the start of the axis is labelled Fire
				draw_string(font, Vector2(x + 3, AXIS - 8), ("%.2f" % t).rstrip("0").rstrip(".") + " s",
					HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTheme.DIM)
			t += step
		draw_line(Vector2(0, AXIS - 1), Vector2(size.x, AXIS - 1), UiTheme.LINE * Color(1, 1, 1, 2.0), 1.0)
		draw_string(font, Vector2(PAD - 6, AXIS - 8), "Fire", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTheme.ACCENT)
		# The group bars, with a grip at the right end for the spacing.
		for g in Charges.GROUPS:
			var r := bar(g)
			if not r.has_area():
				continue
			var col: Color = Charges.GROUP_COLORS[g]
			draw_style_box(UiTheme.box(col * Color(1, 1, 1, 0.22), 5, Vector4.ZERO, col * Color(1, 1, 1, 0.6)), r)
			if rig.count(g) > 1:
				draw_rect(Rect2(r.end.x - 4, r.position.y + 5, 2, r.size.y - 10), col.lightened(0.3))
		# The charges, each with its number in the whole firing order (the number on its badge in the world).
		var lit := view.lit()
		for c in rig.list:
			if c == _drag_charge and _drag == "item":
				continue
			_draw_charge(c, spot(c), c.number, lit.has(c), view.selected.has(c), font)
		if _drag == "item" and _drag_charge:
			var g := lane_at(_drag_pos.y)
			_draw_charge(_drag_charge, Vector2(_drag_pos.x, lane_y(g)), _drag_charge.number, true, true, font)
		# The preview marker.
		if view.previewing:
			var x := x_of(view.preview_t)
			draw_line(Vector2(x, 0), Vector2(x, size.y), UiTheme.ACCENT, 2.0)
			draw_circle(Vector2(x, AXIS - 3), 4.0, UiTheme.ACCENT)

	func _draw_charge(c: Charges.Charge, at: Vector2, n: int, lit: bool, picked: bool, font: Font) -> void:
		var col: Color = Charges.GROUP_COLORS[c.group]
		var r := DOT * (1.35 if lit else 1.0)
		if lit:
			draw_circle(at, r + 5.0, col * Color(1, 1, 1, 0.35))
		draw_circle(at, r, col.lightened(0.35) if lit else col)
		if picked:
			draw_arc(at, r + 2.5, 0, TAU, 24, Color.WHITE, 2.0, true)
		var label := str(n)
		var fs := 10 if n < 100 else 8
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, at + Vector2(-w / 2, 4), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.05, 0.05, 0.06))

	func _get_tooltip(p: Vector2) -> String:
		var c := charge_at(p)
		if c:
			return "Charge %d: %s (%s), group %d, %s in its group, goes off %.2f s after Fire" % [c.number,
				Placeables.short_name(c.kind), Charges.describe_payload(c.kind, c.payload), c.group + 1,
				SequenceView.ordinal(view.rig.index_in_group(c) + 1), view.rig.time_of(c)]
		if grip_at(p) >= 0:
			return "Drag to change how far apart group %d's charges go off" % (grip_at(p) + 1)
		if bar_at(p) >= 0:
			return "Drag to change when group %d goes off" % (bar_at(p) + 1)
		return ""

	func _gui_input(e: InputEvent) -> void:
		if view.rig.counting():
			return
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				press(e.position, e.shift_pressed or e.ctrl_pressed)
			else:
				release(e.position)
			accept_event()
		elif e is InputEventMouseMotion and _drag != "":
			drag_to(e.position)
			accept_event()

	## Starts what a press here does: picking and dragging a charge, dragging a bar's end (spacing) or its body
	## (delay), or picking a lane.
	func press(p: Vector2, add: bool) -> void:
		_drag_from = p
		_drag_pos = p
		_frozen_span = span()
		var c := charge_at(p)
		if c:
			if add:
				view.pick([c], true)
			elif not view.selected.has(c) or view.selected.size() > 1:
				view.pick([c])
			_drag = "item"
			_drag_charge = c
			return
		var g := grip_at(p)
		if g >= 0:
			_drag = "space"
			_drag_group = g
			_drag_value = view.rig.stagger[g]
			view.focus_group = g
			view.refresh()
			return
		g = bar_at(p)
		if g >= 0:
			_drag = "delay"
			_drag_group = g
			_drag_value = view.rig.delay[g]
			view.focus_group = g
			view.refresh()
			return
		view.focus_group = lane_at(p.y)
		if add:
			view.refresh()
		else:
			view.pick([])
		_frozen_span = -1.0

	func drag_to(p: Vector2) -> void:
		_drag_pos = p
		var rig := view.rig
		match _drag:
			"delay":
				var d := snappedf(_drag_value + (p.x - _drag_from.x) / pps(), 0.05)
				rig.set_timing(_drag_group, d, rig.stagger[_drag_group])
			"space":
				var n := rig.count(_drag_group)
				if n > 1:
					# The last charge follows the mouse: the spacing grows by the distance dragged, shared among the gaps.
					var s := snappedf(_drag_value + (p.x - _drag_from.x) / pps() / (n - 1), 0.01)
					rig.set_timing(_drag_group, rig.delay[_drag_group], s)
		queue_redraw()

	## Ends a drag. A charge let go of somewhere else goes to the lane it is over, at the place in that group's order
	## its time falls.
	func release(p: Vector2) -> void:
		if _drag == "item" and _drag_charge and p.distance_to(_drag_from) > 4.0:
			var rig := view.rig
			var g := lane_at(p.y)
			var t := t_of(p.x)
			var others := rig.members(g)
			others.erase(_drag_charge)
			var at := 0
			for k in others.size():
				if rig.delay[g] + rig.stagger[g] * k < t:
					at = k + 1
			rig.place_in_group(_drag_charge, g, at)
			view.focus_group = g
		_drag = ""
		_drag_charge = null
		_drag_group = -1
		_frozen_span = -1.0
		view.refresh()
