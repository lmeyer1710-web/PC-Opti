class_name PauseMenu
extends Control
## The pause menu (Esc): the whole game stops while it is open (charges counting down, physics, dust and debris), and
## carries on from the same moment on Resume. It runs while the game is paused so its buttons still work.

signal resumed
signal sequence
signal rebuild
signal change_map
signal main_menu
signal quit_game

var resume_button: Button
var sequence_button: Button
var rebuild_button: Button
var change_button: Button
var menu_button: Button
var quit_button: Button


func _init() -> void:
	name = "PauseMenu"
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	panel.custom_minimum_size = Vector2(320, 0)
	centre.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	col.add_child(UiTheme.label("Paused", "HeaderLabel"))
	resume_button = _item(col, "Resume", resume, "AccentButton")
	rebuild_button = _item(col, "Rebuild this map", func(): _leave(rebuild))
	change_button = _item(col, "Change map", func(): change_map.emit())
	menu_button = _item(col, "Main menu", func(): _leave(main_menu))
	# The sequence is planned with the game running, so this resumes first.
	sequence_button = _item(col, "Demolition sequence", func(): _leave(sequence))
	quit_button = _item(col, "Quit", func(): quit_game.emit())
	visible = false


func _item(col: VBoxContainer, text: String, on_press: Callable, variation := "") -> Button:
	var b := UiTheme.button(text, on_press, variation)
	b.custom_minimum_size = Vector2(0, 40)
	col.add_child(b)
	return b


## Opens the menu and pauses the game.
func open() -> void:
	visible = true
	if is_inside_tree():
		get_tree().paused = true
		resume_button.grab_focus.call_deferred()


## Closes the menu and lets the game run on.
func resume() -> void:
	visible = false
	if is_inside_tree():
		get_tree().paused = false
	resumed.emit()


## Closes the menu, unpauses, then sends the signal for what was picked.
func _leave(what: Signal) -> void:
	resume()
	what.emit()
