class_name MapPicker
extends Control
## The map picker: type a seed or roll a random one, see what that seed makes (each building's name, frame, storeys
## and basement levels) before building it, or go back to the classic block. Seeds built this session are listed so
## you can return to one with a click. Build makes the map; Back (or Esc) closes the picker without changing anything.

signal build_requested(map_seed: int)
signal closed

const MAX_RECENT := 8
const CLASSIC_TEXT := "The hotel, the office tower, the car park, the warehouse and the church round the square."

var detail := 1
var selected := 0            # the seed the preview shows and Build makes; -1 while the field holds no valid seed
var recent: Array[int] = []  # seeds built this session, newest first
var seed_field: LineEdit
var preview_title: Label
var preview_body: Label
var recent_box: HFlowContainer
var recent_empty: Label
var build_button: Button
var back_button: Button
var _cache := {}             # seed -> preview text, since a map takes a moment to lay out
var _typing: Timer


func _init() -> void:
	name = "MapPicker"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.015, 0.02, 0.5)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(580, 0)
	centre.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	col.add_child(UiTheme.label("Choose a map", "HeaderLabel"))
	col.add_child(UiTheme.label("Every seed makes its own one to three buildings, the same ones every time.", "DimLabel"))
	var row := HBoxContainer.new()
	col.add_child(row)
	seed_field = LineEdit.new()
	seed_field.placeholder_text = "Type a seed, like 1234"
	seed_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_field.max_length = 12
	seed_field.text_changed.connect(func(_t): _typing.start())
	seed_field.text_submitted.connect(func(_t):
		_read_field()
		build())
	row.add_child(seed_field)
	row.add_child(UiTheme.button("Roll a random one", roll))
	row.add_child(UiTheme.button("Classic block", func(): set_seed(0)))
	_typing = Timer.new()
	_typing.one_shot = true
	_typing.wait_time = 0.3
	_typing.timeout.connect(_read_field)
	add_child(_typing)

	# What the seed makes.
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.y = 120
	col.add_child(card)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 4)
	card.add_child(inner)
	preview_title = UiTheme.label("")
	inner.add_child(preview_title)
	preview_body = UiTheme.label("", "DimLabel")
	preview_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_body.custom_minimum_size.x = 520
	inner.add_child(preview_body)

	col.add_child(HSeparator.new())
	col.add_child(UiTheme.label("Recent this session", "HeaderLabel"))
	recent_empty = UiTheme.label("Maps you build show up here.", "DimLabel")
	col.add_child(recent_empty)
	recent_box = HFlowContainer.new()
	recent_box.add_theme_constant_override("h_separation", 6)
	recent_box.add_theme_constant_override("v_separation", 6)
	col.add_child(recent_box)

	col.add_child(HSeparator.new())
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(foot)
	back_button = UiTheme.button("Back", close)
	foot.add_child(back_button)
	build_button = UiTheme.button("Build this map", build, "AccentButton")
	foot.add_child(build_button)
	set_seed(0)
	visible = false


## Shows the picker with the seed in use already in the field.
func open(current: int) -> void:
	set_seed(current)
	visible = true
	if is_inside_tree():
		seed_field.grab_focus.call_deferred()
		seed_field.select_all.call_deferred()


func close() -> void:
	_typing.stop()
	seed_field.release_focus()
	visible = false
	closed.emit()


## Puts a seed in the field and shows what it makes.
func set_seed(s: int) -> void:
	_typing.stop()
	seed_field.text = str(s)
	_show(s)


## A random seed (1 to 999999), shown but not built yet.
func roll() -> void:
	set_seed(randi_range(1, 999999))


func build() -> void:
	_typing.stop()
	_read_field()
	if selected < 0:
		return
	seed_field.release_focus()
	visible = false
	build_requested.emit(selected)


## Adds a seed to the top of the recent list (main.gd calls this whenever a map is built).
func remember(s: int) -> void:
	recent.erase(s)
	recent.push_front(s)
	if recent.size() > MAX_RECENT:
		recent.resize(MAX_RECENT)
	for c in recent_box.get_children():
		recent_box.remove_child(c)
		c.queue_free()
	for r in recent:
		var b := UiTheme.button("Classic block" if r == 0 else "Seed %d" % r, set_seed.bind(r), "SmallButton")
		recent_box.add_child(b)
	recent_empty.visible = recent.is_empty()


## What a seed makes, as the preview shows it: a title line, then one line per building.
func preview_text(s: int) -> String:
	if s == 0:
		return "Classic block\n" + CLASSIC_TEXT
	if not _cache.has(s):
		var lines: Array[String] = []
		var info: Array = Generator.map(s, detail).buildings
		lines.append("Seed %d: %s" % [s, "one building" if info.size() == 1 else "%d buildings" % info.size()])
		for b in info:
			lines.append(describe(b))
		_cache[s] = "\n".join(lines)
	return _cache[s]


## One building of a seeded map in a line: its name, storeys, frame and basement.
static func describe(b: Dictionary) -> String:
	var frame: String = b.get("frame", "steel frame" if b.kind == "office" else "concrete frame")
	var under := "no basement"
	if b.basement == 1:
		under = "1 basement level"
	elif b.basement > 1:
		under = "%d basement levels" % b.basement
	return "%s  ·  %d storeys  ·  %s  ·  %s" % [b.label, b.storeys, frame, under]


func _read_field() -> void:
	var t := seed_field.text.strip_edges()
	if t.is_valid_int() and int(t) >= 0:
		_show(int(t))
	else:
		selected = -1
		preview_title.text = "Not a seed yet"
		preview_body.text = "A seed is a whole number: 0 for the classic block, anything above for a map of its own."
		build_button.disabled = true


func _show(s: int) -> void:
	selected = s
	var lines := preview_text(s).split("\n")
	preview_title.text = lines[0]
	preview_body.text = "\n".join(lines.slice(1))
	build_button.disabled = false
