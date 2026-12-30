class_name GameMenuBar
extends Control
## The menu bar along the top of the screen: Game, Map, Charges, Simulation, View, Graphics, Windows and Help, each
## dropping a menu with every option in that part of the game, its keyboard shortcut beside it and a tick or dot on
## what is on. Every option in the game is in one of these menus, so nothing needs a key; the keys still work.
##
## On the right: the frame rate, and Fire.
##
## The menus are drawn fresh each time one opens, from the rows GameUi gives for it (menu_rows), so a tick always
## shows what is on right now. A row is a Dictionary:
##   {"text": "Fire", "id": "fire", "key": "B"}             runs the action id (GameUi._on_action)
##   ... "check": true/false                                  a switch, ticked while on (the menu stays open,
##                                                            except for a panel's row, which shows the panel)
##   ... "radio": true, "check": true/false                   one of a set, dotted while chosen
##   ... "disabled": true, "tip": "..."                       greyed out; tip shows on hover
##   {"section": "Overlays"}                                  a small heading
##   {"sep": true}                                            a line between groups of rows
## Clicking anywhere outside an open menu closes it without the click reaching the game; with a menu open, moving
## over another title opens that one instead.

signal picked(id: String)

const MENUS := ["Game", "Map", "Charges", "Simulation", "View", "Graphics", "Windows", "Help"]
const HEIGHT := 32.0

var rows_for: Callable           # menu name -> Array of rows (see above)
var bar: PanelContainer
var titles := {}                 # menu name -> its Button
var fps_label: Label
var fire_button: Button
var drop: PanelContainer         # the open menu
var drop_rows: VBoxContainer
var catcher: Control             # under the open menu: a click on it closes the menu
var open_menu := ""
var show_fps := true
var _fps_t := 0.0


func _init() -> void:
	name = "GameMenuBar"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	bar = PanelContainer.new()
	bar.theme_type_variation = "MenuBarPanel"
	bar.anchor_right = 1.0
	bar.custom_minimum_size.y = HEIGHT
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	bar.add_child(row)
	var name_label := UiTheme.label("BLOCK CITY", "HeaderLabel")
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.add_theme_constant_override("outline_size", 0)
	row.add_child(name_label)
	var gap := Control.new()
	gap.custom_minimum_size.x = 10
	row.add_child(gap)
	for m in MENUS:
		var b := Button.new()
		b.text = m
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = "MenuTitle"
		b.pressed.connect(func(): _title_pressed(m))
		b.mouse_entered.connect(func(): _title_hovered(m))
		row.add_child(b)
		titles[m] = b
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(fill)
	fps_label = UiTheme.label("", "DimLabel")
	fps_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fps_label.tooltip_text = "Frames per second (View > Show frame rate turns this off)"
	fps_label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(fps_label)
	var gap2 := Control.new()
	gap2.custom_minimum_size.x = 8
	row.add_child(gap2)
	fire_button = UiTheme.button("Fire  B", func(): picked.emit("fire"), "AccentButton")
	fire_button.focus_mode = Control.FOCUS_NONE
	fire_button.add_theme_font_size_override("font_size", 13)
	fire_button.tooltip_text = "Set off every charge placed, in the planned order (B)"
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var s: StyleBoxFlat = (UiTheme.get_theme().get_stylebox(st, "AccentButton") as StyleBoxFlat).duplicate()
		s.content_margin_top = 2
		s.content_margin_bottom = 2
		fire_button.add_theme_stylebox_override(st, s)
	row.add_child(fire_button)

	catcher = Control.new()
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.visible = false
	catcher.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed:
			close_menu()
			catcher.accept_event())
	add_child(catcher)
	move_child(catcher, 0)

	drop = PanelContainer.new()
	drop.theme_type_variation = "DropPanel"
	drop.mouse_filter = Control.MOUSE_FILTER_STOP
	drop.visible = false
	add_child(drop)
	drop_rows = VBoxContainer.new()
	drop_rows.add_theme_constant_override("separation", 0)
	drop.add_child(drop_rows)


func _title_pressed(m: String) -> void:
	if open_menu == m:
		close_menu()
	else:
		open(m)


func _title_hovered(m: String) -> void:
	if open_menu != "" and open_menu != m:
		open(m)


## Opens one menu under its title, filled with its rows as things stand now.
func open(m: String) -> void:
	open_menu = m
	for k in titles:
		(titles[k] as Button).set_pressed_no_signal(k == m)
	fill(m)
	drop.visible = true
	catcher.visible = true
	drop.reset_size()
	var t: Button = titles[m]
	var x := t.global_position.x - global_position.x
	var room := get_viewport_rect().size if is_inside_tree() else Vector2(1280, 720)
	drop.position = Vector2(clampf(x, 4.0, maxf(4.0, room.x - drop.size.x - 4.0)), HEIGHT + 2.0)


func close_menu() -> void:
	open_menu = ""
	for k in titles:
		(titles[k] as Button).set_pressed_no_signal(false)
	drop.visible = false
	catcher.visible = false


func is_menu_open() -> bool:
	return open_menu != ""


## The open menu's rows, made again (after a switch is flipped, so its tick moves).
func refill() -> void:
	if open_menu != "":
		fill(open_menu)
		drop.reset_size()


func rows(m: String) -> Array:
	return rows_for.call(m) if rows_for.is_valid() else []


func fill(m: String) -> void:
	for c in drop_rows.get_children():
		drop_rows.remove_child(c)
		c.queue_free()
	for r in rows(m):
		if r.has("sep"):
			var s := HSeparator.new()
			s.add_theme_constant_override("separation", 6)
			drop_rows.add_child(s)
		elif r.has("section"):
			var l := UiTheme.label(str(r.section).to_upper(), "MenuSection")
			l.add_theme_constant_override("line_spacing", 0)
			var m2 := MarginContainer.new()
			m2.add_theme_constant_override("margin_left", 10)
			m2.add_theme_constant_override("margin_top", 4)
			m2.add_child(l)
			drop_rows.add_child(m2)
		else:
			drop_rows.add_child(_row(r))


## One row: a tick or dot (or nothing), the option's name, and its key on the right.
func _row(r: Dictionary) -> Button:
	var b := Button.new()
	b.theme_type_variation = "MenuRow"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(250, 26)
	b.disabled = bool(r.get("disabled", false))
	b.tooltip_text = str(r.get("tip", ""))
	b.set_meta("id", r.get("id", ""))
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 6
	h.offset_right = -8
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 6)
	b.add_child(h)
	var mark := MenuMark.new()
	mark.kind = "radio" if r.get("radio", false) else ("check" if r.has("check") else "")
	mark.on = bool(r.get("check", false))
	h.add_child(mark)
	var l := UiTheme.label(str(r.get("text", "")))
	l.add_theme_font_size_override("font_size", 14)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if b.disabled:
		l.modulate = Color(1, 1, 1, 0.4)
	h.add_child(l)
	var k := UiTheme.label(str(r.get("key", "")), "DimLabel")
	k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	k.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(k)
	var id := str(r.get("id", ""))
	var stays: bool = r.has("check") and not r.get("radio", false) and not r.get("closes", false) and not id.begins_with("window:")
	b.pressed.connect(func():
		if stays:
			picked.emit(id)
			refill()
		else:
			close_menu()
			picked.emit(id))
	b.custom_minimum_size.x = maxf(250.0, l.get_combined_minimum_size().x + k.get_combined_minimum_size().x + 60.0)
	return b


## The rows of the open menu (for the checks): the Buttons, in order.
func row_buttons() -> Array:
	var out := []
	for c in drop_rows.get_children():
		if c is Button:
			out.append(c)
	return out


## Presses the row with this action id in the open menu, as a click would (for the checks).
func press(id: String) -> bool:
	for b in row_buttons():
		if b.get_meta("id", "") == id and not b.disabled:
			b.pressed.emit()
			return true
	return false


func _process(dt: float) -> void:
	_fps_t += dt
	if _fps_t >= 0.5:
		_fps_t = 0.0
		fps_label.visible = show_fps
		if show_fps:
			fps_label.text = "%d fps" % Engine.get_frames_per_second()


## A tick (a switch that is on) or a dot (the one chosen of a set) in front of a menu row; empty when off.
class MenuMark extends Control:
	var kind := ""
	var on := false

	func _init() -> void:
		custom_minimum_size = Vector2(16, 16)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		if kind == "check":
			draw_rect(Rect2(c - Vector2(6, 6), Vector2(12, 12)), Color(1, 1, 1, 0.25), false, 1.0)
			if on:
				draw_polyline(PackedVector2Array([c + Vector2(-4, 0), c + Vector2(-1, 3), c + Vector2(4, -3.5)]), UiTheme.ACCENT.lightened(0.2), 2.0, true)
		elif kind == "radio":
			draw_arc(c, 6.0, 0.0, TAU, 20, Color(1, 1, 1, 0.25), 1.0, true)
			if on:
				draw_circle(c, 3.5, UiTheme.ACCENT.lightened(0.2))
