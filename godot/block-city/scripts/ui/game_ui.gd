class_name GameUi
extends Control
## Every piece of the game's UI under one root that carries the shared theme (UiTheme): the HUD, the charge panel, the
## inventory, the demolition sequence, the main menu, the map picker and the pause menu. It decides which of them is
## showing and tells main.gd what the player picked through its signals; main.gd builds the maps and runs the game.
##
## It keeps running while the game is paused (the pause menu and the picker opened from it need to), so it also takes
## the UI's own keys itself: Esc opens the pause menu, or closes whatever menu or view is on top; Tab shows and hides
## the charge panel, I the inventory and L the demolition sequence; Delete takes away the charges picked in the
## sequence. A key pressed while typing in a text field goes to the field, never to the game.

signal load_map(map_seed: int)   # build this seed's map (0: the classic block)
signal new_map               # build a map from a new random seed
signal rebuild               # build the map in use again
signal quit_game

var hud: Hud
var panel: ChargePanel
var inventory: Inventory
var sequence: SequenceView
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
	# The panels and views stop with the game, like the charges they set. The HUD draws over them (it takes no clicks)
	# so its toast still shows above the sequence view; the menus draw over everything.
	panel = ChargePanel.new()
	panel.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(panel)
	panel.setup(rig)
	panel.visible = false
	inventory = Inventory.new()
	inventory.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(inventory)
	inventory.setup(rig)
	inventory.visible = false
	sequence = SequenceView.new()
	sequence.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(sequence)
	sequence.setup(rig)
	sequence.visible = false
	hud = Hud.new()
	add_child(hud)
	hud.setup(rig)
	hud.inventory_pressed.connect(toggle_inventory)
	hud.sequence_pressed.connect(toggle_sequence)
	panel.open_sequence.connect(func(): show_sequence(true))
	panel.open_inventory.connect(func(): show_inventory(true))
	inventory.picked.connect(func(id): hud.toast("Placing: %s" % Placeables.find(id).get("name", "")))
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
	pause.sequence.connect(func(): show_sequence(true))
	pause.quit_game.connect(func(): quit_game.emit())


## The main menu over a dimmed, live view of the map.
func show_menu() -> void:
	panel.visible = false
	hud.set_panel_open(false)
	show_inventory(false)
	show_sequence(false)
	menu.open()


func open_picker(from: String) -> void:
	_picker_from = from
	menu.close()
	picker.open(picker.selected if picker.selected >= 0 else 0)


func set_current_seed(s: int) -> void:
	picker.set_seed(s)


## Opens the pause menu (and pauses the game).
func open_pause() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause.open()


func toggle_panel() -> void:
	panel.visible = not panel.visible
	hud.set_panel_open(panel.visible)


## The inventory sits where the HUD's map card is, so the card steps aside while it is open.
func show_inventory(open: bool) -> void:
	inventory.visible = open
	hud.map_card.visible = not open
	if open:
		inventory.refresh()


func toggle_inventory() -> void:
	show_inventory(not inventory.visible)


func show_sequence(open: bool) -> void:
	if not open:
		sequence.stop_preview()
		sequence.selected.clear()
		sequence.refresh()
	sequence.visible = open
	if open:
		sequence.refresh()
		sequence.reset_size()
	hud.set_docked(open, sequence.get_combined_minimum_size().y)


func toggle_sequence() -> void:
	show_sequence(not sequence.visible)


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
		elif sequence.visible:
			show_sequence(false)
		elif inventory.visible:
			show_inventory(false)
		elif not menu.visible:
			open_pause()
		get_viewport().set_input_as_handled()
	elif blocking() or typing():
		return
	elif e.keycode == KEY_TAB:
		# Taken here rather than in main.gd: with a button focused, Tab would otherwise move the focus instead.
		toggle_panel()
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_I:
		toggle_inventory()
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_L:
		toggle_sequence()
		get_viewport().set_input_as_handled()
	elif (e.keycode == KEY_DELETE or e.keycode == KEY_BACKSPACE) and sequence.visible and not sequence.selected.is_empty():
		sequence.remove_picked()
		get_viewport().set_input_as_handled()
