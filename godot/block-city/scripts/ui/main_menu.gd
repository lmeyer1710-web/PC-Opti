class_name MainMenu
extends Control
## The main menu, shown when the game starts: the block stays live and dimmed behind it. Play the classic block, a new
## random map, the map picker to choose one by its seed, or quit.

signal play_classic
signal new_random
signal choose_map
signal quit_game

var play_button: Button
var random_button: Button
var choose_button: Button
var quit_button: Button


func _init() -> void:
	name = "MainMenu"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.015, 0.02, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	# The menu sits a little left of centre, so the block shows to its right.
	var holder := MarginContainer.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_theme_constant_override("margin_left", 72)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_theme_constant_override("separation", 10)
	holder.add_child(col)
	col.add_child(UiTheme.label("Block City", "TitleLabel"))
	col.add_child(UiTheme.label("Set the charges, pick the timing and bring the buildings down.", "DimLabel"))
	var gap := Control.new()
	gap.custom_minimum_size.y = 18
	col.add_child(gap)
	play_button = _item(col, "Play the classic block", play_classic.emit, "AccentButton")
	random_button = _item(col, "New random map", new_random.emit)
	choose_button = _item(col, "Choose a map (seed)", choose_map.emit)
	quit_button = _item(col, "Quit", quit_game.emit)


func _item(col: VBoxContainer, text: String, on_press: Callable, variation := "") -> Button:
	var b := UiTheme.button(text, on_press, variation)
	b.custom_minimum_size = Vector2(300, 44)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(b)
	return b


func open() -> void:
	visible = true
	if is_inside_tree():
		play_button.grab_focus.call_deferred()


func close() -> void:
	visible = false
