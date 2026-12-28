class_name GameUi
extends Control
## Every piece of the game's UI under one root that carries the shared theme (UiTheme): the HUD, the charge panel, the
## main menu, the map picker and the pause menu. It decides which of them is showing and tells main.gd what the player
## picked through its signals; main.gd builds the maps and runs the game.
##
## It keeps running while the game is paused (the pause menu and the picker opened from it need to), so it also takes
## Esc and Tab itself: Esc opens the pause menu, or closes whatever menu is on top; Tab shows and hides the charge
## panel. A key pressed while typing in a text field goes to the field, never to the game.

signal load_map(map_seed: int)   # build this seed's map (0: the classic block)
signal new_map               # build a map from a new random seed
signal rebuild               # build the map in use again
signal quit_game

var hud: Hud
var panel: ChargePanel
var menu: MainMenu
var picker: MapPicker
var pause: PauseMenu
var _picker_from := ""       # what the picker goes back to: "menu", "pause" or "" (the game)


func _init() -> void:
	name = "GameUi"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiTheme.get_theme()


func setup(rig: Charges, detail: int) -> void:
	hud = Hud.new()
	add_child(hud)
	hud.setup(rig)
	panel = ChargePanel.new()
	# The charge panel stops with the game, like the charges it sets.
	panel.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(panel)
	panel.setup(rig)
	panel.visible = false
	menu = MainMenu.new()
	add_child(menu)
	menu.visible = false
	picker = MapPicker.new()
	picker.detail = detail
	add_child(picker)
	pause = PauseMenu.new()
	add_child(pause)

	menu.play_classic.connect(func():
		menu.close()
		load_map.emit(0))
	menu.new_random.connect(func():
		menu.close()
		new_map.emit())
	menu.choose_map.connect(func(): open_picker("menu"))
	menu.quit_game.connect(func(): quit_game.emit())
	picker.build_requested.connect(func(s):
		_picker_from = ""
		menu.close()
		get_tree().paused = false
		load_map.emit(s))
	picker.closed.connect(func():
		var back := _picker_from
		_picker_from = ""
		if back == "menu":
			menu.open()
		elif back == "pause":
			pause.open())
	pause.rebuild.connect(func(): rebuild.emit())
	pause.change_map.connect(func():
		# The game stays paused behind the picker; Back returns to the pause menu.
		pause.visible = false
		open_picker("pause"))
	pause.main_menu.connect(show_menu)
	pause.quit_game.connect(func(): quit_game.emit())


## The main menu over a dimmed, live view of the map.
func show_menu() -> void:
	panel.visible = false
	hud.set_panel_open(false)
	menu.open()


func open_picker(from: String) -> void:
	_picker_from = from
	menu.close()
	picker.open(picker.selected if picker.selected >= 0 else 0)


func set_current_seed(s: int) -> void:
	picker.set_seed(s)


## Opens the pause menu (and pauses the game).
func open_pause() -> void:
	pause.open()


func toggle_panel() -> void:
	panel.visible = not panel.visible
	hud.set_panel_open(panel.visible)


## A menu covers the game: game keys and clicks are off until it closes.
func blocking() -> bool:
	return menu.visible or picker.visible or pause.visible


## The player is typing in a text field (a seed, or a delay in the charge panel).
func typing() -> bool:
	if not is_inside_tree():
		return false
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


func _input(e: InputEvent) -> void:
	if not visible or not (e is InputEventKey) or not e.pressed or e.echo:
		return
	if e.keycode == KEY_ESCAPE:
		if picker.visible:
			picker.close()
		elif pause.visible:
			pause.resume()
		elif typing():
			get_viewport().gui_get_focus_owner().release_focus()
		elif not menu.visible:
			open_pause()
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_TAB and not blocking() and not typing():
		# Taken here rather than in main.gd: with a button focused, Tab would otherwise move the focus instead.
		toggle_panel()
		get_viewport().set_input_as_handled()
