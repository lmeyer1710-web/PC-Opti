class_name GameUi
extends Control
## Every piece of the game's UI under one root that carries the shared theme (UiTheme).
##
## Along the top, the menu bar (GameMenuBar): Game, Map, Charges, Simulation, View, Graphics, Windows and Help hold
## every option the game has, each with its shortcut, so everything is one click into a menu away and no key is
## needed. Below it, the pop-out panels (UiWindow, kept by UiDesk): the map, the charges, the toolbar, the charge
## setup, the payload, the inventory, the sequence, the overlays, settings, simulation, camera, performance and controls. Each can
## be dragged by its title bar, snapped to an edge or beside another, folded, resized and closed, and the game
## remembers where they were left. Over the game: the HUD's toast. Over everything: the main menu, the map picker and
## the pause menu, which decide what is showing and tell main.gd what the player picked through the signals below.
##
## It keeps running while the game is paused (the pause menu and the picker opened from it need to), so it also takes
## the UI's own keys itself: Esc closes an open menu, then whatever panel or menu is on top, else opens the pause menu;
## Tab shows and hides the charge setup, P the payload, I the inventory, L the sequence, F1 the menu bar and panels, F3 to F7 the
## settings, simulation, camera, performance and controls panels; Delete takes away the charges picked in the
## sequence. A key pressed while typing in a text field goes to the field, never to the game.
##
## The game's own actions (fire, slow motion, rebuild, new map, classic block, extra graphics, quality, the overlays,
## the structural check, camera viewpoints, speed) are passed to main.gd as action_requested, which runs the same code
## as their keys.
##
## Adding to it from elsewhere (the charge payload panel, say): add_window(id, title, control, key, place, menu) puts
## a control in a panel of its own, with a line in the Windows menu (and in `menu`, if given), remembered with the
## rest; add_menu_row(menu, row) adds a row to one of the menus (see GameMenuBar for what a row holds), whose action
## id comes back through action_requested unless it is one of the UI's own.

signal load_map(map_seed: int)   # build this seed's map (0: the classic block)
signal new_map               # build a map from a new random seed
signal rebuild               # build the map in use again
signal quit_game
signal action_requested(id: String)   # something main.gd does (see main.gd do_action)
signal settings_changed(key: String)  # a setting changed in the Settings panel ("" for all of them)

const TOOLS := ["tool_place", "tool_remove", "tool_pick"]

## The panels: [id, title, shortcut, where it opens first, open to begin with]
const WINDOWS := [
	["map", "Map", "", "top_left", true],
	["charges", "Charges", "", "top_right", true],
	["toolbar", "Toolbar", "", "bottom", true],
	["charge_setup", "Charge setup", "Tab", "right", false],
	["payload", "Payload", "P", "right", false],
	["inventory", "Inventory", "I", "left", false],
	["sequence", "Demolition sequence", "L", "bottom_wide", false],
	["overlays", "Overlay", "O", "left", false],
	["settings", "Settings", "F3", "center", false],
	["simulation", "Simulation", "F4", "right", false],
	["camera", "Camera", "F5", "center", false],
	["performance", "Performance", "F6", "right", false],
	["controls", "Controls", "F7", "center", false],
]
const WINDOW_KEYS := {KEY_TAB: "charge_setup", KEY_P: "payload", KEY_I: "inventory", KEY_L: "sequence", KEY_F3: "settings",
	KEY_F4: "simulation", KEY_F5: "camera", KEY_F6: "performance", KEY_F7: "controls"}
const FIXED := ["map", "charges", "toolbar"]   # panels that fit their contents (no resize grip), left open by Esc

## Every key and mouse action, for the Controls panel: [key, what it does] ("" starts a section).
const KEYS := [
	["", "Mouse"],
	["Left click", "What the click tool does: place, take away or pick a charge"],
	["Ctrl + click", "Take away the charge clicked"],
	["Shift + click", "Pick the charge clicked (adds to the picked ones)"],
	["Right mouse", "Hold to look round"],
	["W A S D", "Fly (with the right mouse held)"],
	["Q / E", "Down / up"],
	["Shift", "Fly faster"],
	["", "Charges"],
	["B", "Fire"],
	["Tab", "Charge setup panel"],
	["P", "Payload panel: size, shape, mix and pulses of new charges"],
	["I", "Inventory"],
	["L", "Demolition sequence"],
	["Delete", "Take away the charges picked in the sequence"],
	["", "Simulation"],
	["T", "Slow motion"],
	["F", "Structural check: classic or frame analysis"],
	["P", "Live structures: buildings stand in the physics (builds the map again)"],
	["R", "Rebuild this map"],
	["N", "New random map"],
	["M", "Classic block"],
	["", "View"],
	["O / Shift+O", "Next / previous overlay"],
	["G", "Extra graphics"],
	["F2", "Next quality preset"],
	["F1", "Hide or show the menus and panels"],
	["", "Panels"],
	["F3", "Settings"],
	["F4", "Simulation"],
	["F5", "Camera"],
	["F6", "Performance"],
	["F7", "Controls"],
	["Esc", "Close a menu or panel, or pause"],
]
const SPEEDS := [["1.0", "Full speed"], ["0.5", "Half speed"], ["0.25", "Quarter speed"], ["0.1", "A tenth"]]

var hud: Hud
var panel: ChargePanel
var payload: PayloadEditor           # the Payload panel's contents (size, shape, mix, pulses of new charges)
var inventory: Inventory
var sequence: SequenceView
var menu: MainMenu
var picker: MapPicker
var pause: PauseMenu
var menubar: GameMenuBar
var desk: UiDesk
var settings: GameSettings
var settings_panel: SettingsPanel
var sim_panel: ToolPanels.SimPanel
var camera_panel: ToolPanels.CameraPanel
var perf_panel: ToolPanels.PerfPanel
var controls_panel: ToolPanels.ControlsPanel
var rig: Charges
var stats: Callable                  # -> {"moving": int, "pieces": int}, from main.gd
var current_seed := 0
var menus_hidden := false            # F1: the menu bar and panels hidden
var extra_rows := {}                 # menu name -> rows added with add_menu_row
var extra_windows := {}              # window id -> the menu it is listed in (add_window)
var _picker_from := ""       # what the picker goes back to: "menu", "pause" or "" (the game)
var tool := "tool_place"     # what a left click on the block does: place, remove or pick a charge


func _init() -> void:
	name = "GameUi"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiTheme.get_theme()


func setup(r: Charges, detail: int) -> void:
	rig = r
	# Run from a script of its own (the checks, the UI screenshots), the game keeps no layout or settings: each run
	# starts the same and leaves nothing behind for the next.
	if Engine.get_main_loop() and Engine.get_main_loop().get_script() != null:
		UiDesk.layout_file = ""
		GameSettings.file = ""
	settings = GameSettings.new()
	settings.load_file()

	# The panels' contents. They stop with the game, like the charges they set.
	panel = ChargePanel.new()
	panel.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(panel)
	panel.setup(r)
	inventory = Inventory.new()
	inventory.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(inventory)
	inventory.setup(r)
	sequence = SequenceView.new()
	sequence.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(sequence)
	sequence.setup(r)
	payload = PayloadEditor.new()
	payload.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(payload)
	payload.setup(r)
	hud = Hud.new()
	add_child(hud)
	hud.setup(r)
	settings_panel = SettingsPanel.new()
	settings_panel.setup(settings)
	var game_stats := func(): return stats.call() if stats.is_valid() else {}
	sim_panel = ToolPanels.SimPanel.new()
	sim_panel.stats = game_stats
	sim_panel.action.connect(_on_action)
	camera_panel = ToolPanels.CameraPanel.new()
	camera_panel.setup(settings)
	camera_panel.action.connect(_on_action)
	perf_panel = ToolPanels.PerfPanel.new()
	perf_panel.stats = game_stats
	controls_panel = ToolPanels.ControlsPanel.new()
	controls_panel.setup(KEYS)

	# The panels, under the menu bar; the HUD's toast and its Show menus button over them.
	desk = UiDesk.new()
	add_child(desk)
	var fresh := not desk.load_layout()
	var content := {"map": hud.map_card, "charges": hud.charge_card, "toolbar": hud.hints, "charge_setup": panel,
		"payload": payload, "inventory": inventory, "sequence": sequence, "overlays": hud.legend, "settings": settings_panel,
		"simulation": sim_panel, "camera": camera_panel, "performance": perf_panel, "controls": controls_panel}
	for w in WINDOWS:
		var win := desk.add_window(w[0], w[1], content[w[0]], w[2], w[3], not FIXED.has(w[0]))
		if (fresh or not desk.has_saved(w[0])) and w[4]:
			win.open()
	desk.window("sequence").opened.connect(func(): sequence.refresh())
	desk.window("sequence").closed.connect(func():
		sequence.stop_preview()
		sequence.selected.clear()
		sequence.refresh())
	desk.window("inventory").opened.connect(func(): inventory.refresh())
	# The payload panel's "Give to picked" acts on the charges picked in the sequence while it is open.
	payload.picked = func(): return sequence.selected if is_open("sequence") else []
	sequence.picked_changed.connect(payload.refresh)
	desk.window("sequence").opened.connect(payload.refresh)
	desk.window("sequence").closed.connect(payload.refresh)
	desk.window("payload").opened.connect(payload.refresh)
	panel.open_payload.connect(func(): desk.set_open("payload", true))
	move_child(hud, get_child_count() - 1)

	menubar = GameMenuBar.new()
	menubar.rows_for = menu_rows
	menubar.picked.connect(_on_action)
	menubar.show_fps = bool(settings.get_value("show_fps"))
	add_child(menubar)
	desk.window_toggled.connect(func(_id, _open): menubar.refill())
	settings.changed.connect(func(k):
		menubar.show_fps = bool(settings.get_value("show_fps"))
		settings_changed.emit(k))

	hud.inventory_pressed.connect(toggle_inventory)
	hud.sequence_pressed.connect(toggle_sequence)
	hud.action.connect(_on_action)
	hud.overlay_changed.connect(func(m):
		hud.legend.visible = true
		desk.set_open("overlays", m != "off"))
	r.changed.connect(_refresh_fire)
	_refresh_fire()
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


func _refresh_fire() -> void:
	if menubar:
		menubar.fire_button.disabled = rig.count() == 0 or rig.counting()


## Puts a control in a pop-out panel of its own (see the top of this file). in_menu: a menu it is also listed in.
func add_window(id: String, title: String, content: Control, key := "", place := "center", in_menu := "") -> UiWindow:
	var w := desk.add_window(id, title, content, key, place)
	extra_windows[id] = in_menu
	return w


## Adds a row to one of the menus (GameMenuBar.MENUS).
func add_menu_row(menu_name: String, row: Dictionary) -> void:
	if not extra_rows.has(menu_name):
		extra_rows[menu_name] = []
	extra_rows[menu_name].append(row)


## The main menu over a dimmed, live view of the map.
func show_menu() -> void:
	menubar.close_menu()
	desk.close("charge_setup")
	show_inventory(false)
	show_sequence(false)
	menu.open()


func open_picker(from: String) -> void:
	_picker_from = from
	menu.close()
	picker.open(picker.selected if picker.selected >= 0 else 0)


func set_current_seed(s: int) -> void:
	current_seed = s
	picker.set_seed(s)
	camera_panel.set_classic(s == 0)


## Opens the pause menu (and pauses the game).
func open_pause() -> void:
	menubar.close_menu()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause.open()


func toggle_panel() -> void:
	desk.toggle("charge_setup")


func show_inventory(open: bool) -> void:
	desk.set_open("inventory", open)


func toggle_inventory() -> void:
	desk.toggle("inventory")


func show_sequence(open: bool) -> void:
	desk.set_open("sequence", open)
	if open:
		sequence.refresh()


func toggle_sequence() -> void:
	show_sequence(not desk.is_open("sequence"))


func is_open(id: String) -> bool:
	return desk.is_open(id)


## F1: hides the menu bar and every panel, for a clear view (a small Show menus button stays), or shows them again.
func set_menus_hidden(hidden: bool) -> void:
	menus_hidden = hidden
	menubar.close_menu()
	menubar.visible = not hidden
	desk.visible = not hidden
	hud.set_menus_hidden(hidden)


## What a menu row, panel button or toolbar button does: the UI's own actions here, the game's passed on to main.gd.
func _on_action(id: String) -> void:
	if id.begins_with("window:"):
		desk.toggle(id.trim_prefix("window:"))
		return
	if id.begins_with("group:"):
		rig.select_group(int(id.trim_prefix("group:")))
		return
	if id.begins_with("kind:"):
		rig.select_kind(id.trim_prefix("kind:"))
		return
	if id.begins_with("payload_size:"):
		rig.set_payload("size", int(id.trim_prefix("payload_size:")))
		return
	if id.begins_with("payload_shape:"):
		rig.set_payload("shape", id.trim_prefix("payload_shape:"))
		return
	match id:
		"inventory": toggle_inventory()
		"panel": toggle_panel()
		"sequence": toggle_sequence()
		"hide": set_menus_hidden(not menus_hidden)
		"menu": open_pause()
		"main_menu": show_menu()
		"pick_map": open_picker("")
		"quit": quit_game.emit()
		"clear_all":
			rig.clear()
			hud.toast("Every charge taken away")
		"labels_badges": rig.set_labels(not rig.show_badges, rig.show_numbers, rig.show_colors)
		"labels_numbers": rig.set_labels(rig.show_badges, not rig.show_numbers, rig.show_colors)
		"labels_colors": rig.set_labels(rig.show_badges, rig.show_numbers, not rig.show_colors)
		"show_fps": settings.set_value("show_fps", not bool(settings.get_value("show_fps")))
		"reset_layout":
			desk.reset_layout(WINDOWS.filter(func(w): return w[4]).map(func(w): return w[0]))
			hud.toast("Panels back where they started")
		"close_all":
			for w in desk.windows:
				desk.close(w)
		"tool_place", "tool_remove", "tool_pick": set_tool(id)
		_: action_requested.emit(id)


## The rows of one menu, as things stand now (see GameMenuBar for what a row holds).
func menu_rows(m: String) -> Array:
	var rows: Array = []
	match m:
		"Game":
			rows = [
				{"text": "Pause", "id": "menu", "key": "Esc"},
				{"text": "Main menu", "id": "main_menu"},
				{"sep": true},
				{"text": "Settings…", "id": "window:settings", "key": "F3"},
				{"text": "Controls…", "id": "window:controls", "key": "F7"},
				{"sep": true},
				{"text": "Quit", "id": "quit"},
			]
		"Map":
			rows = [
				{"text": "Rebuild this map", "id": "rebuild", "key": "R"},
				{"text": "New random map", "id": "new_map", "key": "N"},
				{"text": "Classic block", "id": "classic", "key": "M"},
				{"text": "Choose a map by seed…", "id": "pick_map"},
				{"sep": true},
				{"text": "Map panel", "id": "window:map", "check": is_open("map")},
			]
		"Charges":
			var busy := rig.count() == 0 or rig.counting()
			rows = [
				{"section": "A click"},
				{"text": "Places a charge", "id": "tool_place", "key": "Click", "radio": true, "check": tool == "tool_place"},
				{"text": "Takes a charge away", "id": "tool_remove", "key": "Ctrl+click", "radio": true, "check": tool == "tool_remove"},
				{"text": "Picks a charge", "id": "tool_pick", "key": "Shift+click", "radio": true, "check": tool == "tool_pick"},
				{"sep": true},
				{"text": "Fire", "id": "fire", "key": "B", "disabled": busy},
				{"text": "Take every charge away", "id": "clear_all", "disabled": busy},
				{"section": "New charges go in"},
			]
			for g in Charges.GROUPS:
				rows.append({"text": "Group %d   (%d placed)" % [g + 1, rig.count(g)], "id": "group:%d" % g,
					"radio": true, "check": rig.group == g})
			rows.append({"section": "Kind"})
			for k in Charges.KINDS:
				rows.append({"text": Placeables.short_name(k), "id": "kind:" + k, "radio": true, "check": rig.kind == k,
					"tip": str(Charges.KINDS[k].get("about", ""))})
			# The payload, one click away: a few sizes and every shape (the Payload panel has the dial, the mix and pulses).
			rows.append({"section": "Payload   (%s)" % Charges.describe_payload(rig.kind, rig.payload)})
			for n in [2, 4, 5, 7, 9, 10]:
				rows.append({"text": "Size %d, %s" % [n, Charges.size_name(n).to_lower()], "id": "payload_size:%d" % n,
					"radio": true, "check": int(rig.payload.size) == n})
			for k in Charges.SHAPES:
				rows.append({"text": "%s shape" % Charges.SHAPES[k].label, "id": "payload_shape:" + k, "radio": true,
					"check": rig.payload.shape == k, "tip": str(Charges.SHAPES[k].about)})
			rows.append_array([
				{"section": "On each charge"},
				{"text": "Badge", "id": "labels_badges", "check": rig.show_badges, "tip": "The round badge floating over each charge"},
				{"text": "Firing number", "id": "labels_numbers", "check": rig.show_numbers, "disabled": not rig.show_badges,
					"tip": "The charge's place in the firing order, on its badge"},
				{"text": "Group colours", "id": "labels_colors", "check": rig.show_colors, "tip": "Off: every charge is plain grey"},
				{"section": "Panels"},
				{"text": "Charge setup", "id": "window:charge_setup", "key": "Tab", "check": is_open("charge_setup")},
				{"text": "Payload", "id": "window:payload", "key": "P", "check": is_open("payload")},
				{"text": "Inventory", "id": "window:inventory", "key": "I", "check": is_open("inventory")},
				{"text": "Demolition sequence", "id": "window:sequence", "key": "L", "check": is_open("sequence")},
				{"text": "Charges summary", "id": "window:charges", "check": is_open("charges")},
			])
		"Simulation":
			rows = [{"text": "Slow motion", "id": "slow", "key": "T", "check": Engine.time_scale < 1.0}, {"section": "Speed"}]
			for s in SPEEDS:
				rows.append({"text": s[1], "id": "speed:" + s[0], "radio": true,
					"check": absf(Engine.time_scale - float(s[0])) < 0.01})
			rows.append_array([
				{"section": "Structural check"},
				{"text": "Classic check", "id": "check_kind:classic", "radio": true, "check": PieceWorld.check_kind != "frame", "key": "F"},
				{"text": "Frame analysis", "id": "check_kind:frame", "radio": true, "check": PieceWorld.check_kind == "frame",
					"disabled": not FrameSolver.available(), "tip": "" if FrameSolver.available() else "Not in this build"},
				{"text": "Live structures", "id": "live", "key": "P", "check": PieceWorld.live_mode,
					"tip": "Every building stands in the physics as one structure, held together by joints that break (builds the map again)"},
				{"sep": true},
				{"text": "Simulation panel", "id": "window:simulation", "key": "F4", "check": is_open("simulation")},
				{"text": "Performance panel", "id": "window:performance", "key": "F6", "check": is_open("performance")},
			])
		"View":
			rows = [{"section": "Camera"}]
			for v in ToolPanels.CameraPanel.VIEWS:
				rows.append({"text": v[1], "id": "camera:" + v[0], "disabled": v[2] and current_seed != 0,
					"tip": "On the classic block" if v[2] else ""})
			rows.append({"text": "Camera panel", "id": "window:camera", "key": "F5", "check": is_open("camera")})
			rows.append({"section": "Overlay"})
			for o in Overlays.MODES:
				rows.append({"text": Overlays.NAMES[o], "id": "overlay:" + o, "radio": true, "check": hud.overlay_mode == o,
					"key": "O" if o == "off" else "", "tip": str(Overlays.HELP.get(o, ""))})
			rows.append_array([
				{"text": "Overlay panel", "id": "window:overlays", "check": is_open("overlays")},
				{"sep": true},
				{"text": "Show frame rate", "id": "show_fps", "check": bool(settings.get_value("show_fps"))},
				{"text": "Hide menus and panels", "id": "hide", "key": "F1"},
			])
		"Graphics":
			rows = [{"section": "Quality"}]
			for p in Quality.ORDER:
				rows.append({"text": p.capitalize(), "id": "preset:" + p, "radio": true, "check": hud.preset_name == p,
					"key": "F2" if p == "low" else ""})
			rows.append_array([
				{"sep": true},
				{"text": "Extra graphics", "id": "graphics", "key": "G", "check": hud.buttons.graphics.button_pressed,
					"tip": "Light bounced round the whole block and real volumes of haze"},
				{"text": "Settings…", "id": "window:settings", "key": "F3"},
			])
		"Windows":
			for w in WINDOWS:
				rows.append({"text": w[1], "id": "window:" + w[0], "key": w[2], "check": is_open(w[0])})
			for id in extra_windows:
				rows.append({"text": desk.window(id).title, "id": "window:" + id, "key": desk.window(id).shortcut, "check": is_open(id)})
			rows.append_array([
				{"sep": true},
				{"text": "Close every panel", "id": "close_all"},
				{"text": "Reset panel layout", "id": "reset_layout"},
			])
		"Help":
			rows = [
				{"text": "Controls", "id": "window:controls", "key": "F7", "check": is_open("controls")},
				{"text": "Performance", "id": "window:performance", "key": "F6", "check": is_open("performance")},
			]
	# Panels added from elsewhere, in the menu they asked for, and rows added with add_menu_row.
	for id in extra_windows:
		if extra_windows[id] == m and m != "Windows":
			rows.append({"text": desk.window(id).title, "id": "window:" + id, "key": desk.window(id).shortcut, "check": is_open(id)})
	rows.append_array(extra_rows.get(m, []))
	return rows


## Sets what a left click on the block does, and says so.
func set_tool(id: String) -> void:
	if not TOOLS.has(id):
		return
	var was := tool
	tool = id
	hud.set_tool(id)
	if id != was:
		hud.toast({"tool_place": "Click to place charges", "tool_remove": "Click a charge to take it away",
			"tool_pick": "Click a charge to pick it"}[id])


## A charge clicked in the world with the Pick tool (or Shift+click): the sequence opens with it picked, so it can be
## put in a group, moved sooner or later, or taken away. With add, it joins (or leaves) the charges already picked.
## Clicking nothing with the Pick tool lets go of them all.
func pick_charge(c: Charges.Charge, add := false) -> void:
	if c == null:
		if not add:
			sequence.pick([])
		return
	if not is_open("sequence"):
		show_sequence(true)
	sequence.pick([c], add)
	hud.toast("Charge %d picked" % c.number if sequence.selected.has(c) else "Charge %d let go" % c.number)


## A menu covers the game: game keys and clicks are off until it closes.
func blocking() -> bool:
	return menu.visible or picker.visible or pause.visible


## The player is typing in a text field (a seed, or a delay in the charge panel).
func typing() -> bool:
	if not is_inside_tree():
		return false
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


## The panel on top that Esc closes: the one most recently brought to the front, leaving the map, the charges and
## the toolbar, which stay up while playing.
func top_closable() -> UiWindow:
	for i in range(desk.get_child_count() - 1, -1, -1):
		var w := desk.get_child(i) as UiWindow
		if w and w.visible and not FIXED.has(w.id):
			return w
	return null


func _input(e: InputEvent) -> void:
	if not visible or not (e is InputEventKey) or not e.pressed or e.echo:
		return
	if e.keycode == KEY_ESCAPE:
		if picker.visible:
			picker.close()
		elif pause.visible:
			pause.resume()
		elif menubar.is_menu_open():
			menubar.close_menu()
		elif typing():
			get_viewport().gui_get_focus_owner().release_focus()
		elif not menu.visible and desk.visible and top_closable():
			top_closable().close()
		elif not menu.visible:
			open_pause()
		get_viewport().set_input_as_handled()
	elif blocking() or typing():
		return
	elif WINDOW_KEYS.has(e.keycode) and not e.ctrl_pressed and not e.alt_pressed:
		# Tab is taken here rather than in main.gd: with a button focused, it would otherwise move the focus instead.
		if menus_hidden:
			set_menus_hidden(false)
		desk.toggle(WINDOW_KEYS[e.keycode])
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_F1:
		set_menus_hidden(not menus_hidden)
		get_viewport().set_input_as_handled()
	elif (e.keycode == KEY_DELETE or e.keycode == KEY_BACKSPACE) and is_open("sequence") and not sequence.selected.is_empty():
		sequence.remove_picked()
		get_viewport().set_input_as_handled()
