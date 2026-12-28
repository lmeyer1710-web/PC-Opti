class_name Inventory
extends PanelContainer
## The inventory (I, or the button on the HUD): every item the player can place, listed under its category, each with
## its symbol, its name, what it does and its numbers in game terms. Picking one makes it what a click places; the
## HUD shows which. The list is built from Placeables, so new items appear here without changes to this panel.
## It sits on the left of the screen, so the block stays in view and clicks can place the item straight away.

signal picked(id: String)

var rig: Charges
var rows: Array[InventoryRow] = []
var footer: Label


func setup(r: Charges) -> void:
	rig = r
	name = "Inventory"
	mouse_filter = Control.MOUSE_FILTER_STOP
	position = Vector2(12, 12)
	custom_minimum_size.x = 400
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var top := HBoxContainer.new()
	box.add_child(top)
	var title := UiTheme.label("Inventory", "HeaderLabel")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(UiTheme.label("I hides this", "DimLabel"))
	box.add_child(UiTheme.label("Pick what a click places.", "DimLabel"))
	for cat in Placeables.by_category():
		box.add_child(HSeparator.new())
		box.add_child(UiTheme.label(cat[0], "HeaderLabel"))
		for it in cat[1]:
			var row := InventoryRow.new(it)
			row.chosen.connect(choose)
			box.add_child(row)
			rows.append(row)
	box.add_child(HSeparator.new())
	footer = UiTheme.label("", "DimLabel")
	box.add_child(footer)
	rig.changed.connect(refresh)
	refresh()


## Makes an item the one a click places.
func choose(id: String) -> void:
	if Placeables.choose(id, rig):
		picked.emit(id)
	refresh()


func row_for(id: String) -> InventoryRow:
	for r in rows:
		if r.item.id == id:
			return r
	return null


func refresh() -> void:
	if rig == null:
		return
	var active := Placeables.active(rig)
	for r in rows:
		var n := 0
		if r.item.source == "charge":
			for c in rig.list:
				if c.kind == r.item.key:
					n += 1
		r.set_state(r.item.id == active, n)
	var it := Placeables.find(active)
	footer.text = "Click the block to place: %s, in group %d." % [it.get("name", "nothing"), rig.group + 1]


## One item in the list: its symbol, name, line and numbers. Clicking it (or pressing Enter or Space on it) picks it.
class InventoryRow extends PanelContainer:
	signal chosen(id: String)

	var item: Dictionary
	var icon: PlaceableIcon
	var title: Label
	var count_label: Label
	var selected := false
	var _hover := false
	var _normal: StyleBoxFlat
	var _hovered: StyleBoxFlat
	var _picked: StyleBoxFlat

	func _init(it: Dictionary) -> void:
		item = it
		name = "Row_" + str(it.key)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Pick %s: clicks place it" % it.name
		_normal = UiTheme.box(UiTheme.CONTROL * Color(1, 1, 1, 0.6), UiTheme.RADIUS, Vector4(10, 8, 10, 8))
		_hovered = UiTheme.box(UiTheme.HOVER, UiTheme.RADIUS, Vector4(10, 8, 10, 8), UiTheme.ACCENT * Color(1, 1, 1, 0.55))
		_picked = UiTheme.box(UiTheme.PRESSED, UiTheme.RADIUS, Vector4(10, 8, 10, 8), UiTheme.ACCENT)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(h)
		icon = PlaceableIcon.new(it.icon, 40)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(icon)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 1)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(v)
		var head := HBoxContainer.new()
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(head)
		title = UiTheme.label(it.name)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(title)
		count_label = UiTheme.label("", "DimLabel")
		head.add_child(count_label)
		for line in [it.about, it.facts]:
			var l := UiTheme.label(line, "DimLabel")
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size.x = 300
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(l)
		for l in [title, count_label]:
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mouse_entered.connect(func():
			_hover = true
			_restyle())
		mouse_exited.connect(func():
			_hover = false
			_restyle())
		_restyle()

	func set_state(on: bool, placed: int) -> void:
		selected = on
		count_label.text = "%d placed" % placed if placed > 0 else ""
		_restyle()

	func _restyle() -> void:
		add_theme_stylebox_override("panel", _picked if selected else (_hovered if _hover else _normal))
		icon.color = UiTheme.ACCENT if selected else UiTheme.TEXT
		title.add_theme_color_override("font_color", UiTheme.ACCENT.lightened(0.25) if selected else UiTheme.TEXT)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			chosen.emit(item.id)
			accept_event()
		elif e is InputEventKey and e.pressed and (e.keycode == KEY_ENTER or e.keycode == KEY_SPACE or e.keycode == KEY_KP_ENTER):
			chosen.emit(item.id)
			accept_event()
