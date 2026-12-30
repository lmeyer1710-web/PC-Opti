class_name Hud
extends Control
## The in-game heads-up display: the map in use top left (classic block, or the seed and its buildings), the charges
## placed in each group top right (click a group to place new charges in it) with what a click places, a toolbar along
## the bottom with a button for everything the game can do, and a short toast just above it when something happens
## (a map built, charges fired, slow motion on or off).
##
## The toolbar is how the game is played with the mouse alone. Each button shows its keyboard shortcut, and the keys
## still work, but none is needed: the three click tools (place a charge, take one away, pick one to plan it in the
## sequence), the inventory, the charge panel and the sequence, Fire, slow motion, rebuild, a new map, the classic
## block, extra graphics, the overlays (stress, load, load paths, supports, shear and bending: the button steps through
## them, and their card on the left has a button for each, with the colour scale), the quality preset and the menu. F1 (or Hide) folds it away to a small Toolbar button. It
## wraps onto a second row on a narrow screen, and sits just above the sequence view while that is open.
##
## Only buttons take the mouse, so clicks anywhere else go straight through to the block.

signal inventory_pressed
signal sequence_pressed
signal action(id: String)      # a toolbar button or a group chip was pressed (see GameUi._on_action)

## The toolbar, in order: [shortcut, label, action, style]. Style "tool" is one of the three click tools (one is on at
## a time), "toggle" stays down while on, "accent" is Fire, "|" starts a new cluster. The shortcut is shown on the
## button and in its tooltip.
const HINTS := [
	["Click", "Place", "tool_place", "tool"], ["Ctrl+click", "Remove", "tool_remove", "tool"],
	["Shift+click", "Pick", "tool_pick", "tool"],
	["I", "Inventory", "inventory", "|"], ["Tab", "Charges", "panel", ""], ["L", "Sequence", "sequence", ""],
	["B", "Fire", "fire", "accent"],
	["T", "Slow motion", "slow", "toggle"], ["R", "Rebuild", "rebuild", "|"], ["N", "New map", "new_map", ""],
	["M", "Classic block", "classic", ""],
	["G", "Extra graphics", "graphics", "toggle"], ["F", "Frame check", "check", "toggle"], ["P", "Live physics", "live", "toggle"], ["O", "Overlay", "overlay", ""], ["F2", "Quality", "quality", "|"], ["Esc", "Menu", "menu", ""],
	["F1", "Hide", "hide", ""]]
const TOOL_HELP := {
	"tool_place": "Click a wall, column or floor to place a charge there",
	"tool_remove": "Click a charge to take it away",
	"tool_pick": "Click a charge to pick it and plan it in the sequence (Shift+click adds to the picked ones)",
}
const TOAST_SECONDS := 2.4

var rig: Charges
var map_card: PanelContainer
var map_title: Label
var map_body: Label
var charge_card: PanelContainer
var group_counts: Array[Button] = []
var group_chips := ButtonGroup.new()
var charge_status: Label
var hints: PanelContainer           # the toolbar's card
var hint_strip: HFlowContainer      # the toolbar's buttons
var buttons := {}                   # action -> its toolbar Button
var show_button: Button             # brings a hidden toolbar back
var tool_group := ButtonGroup.new()
var _dock_height := 0.0
var place_icon: PlaceableIcon
var place_label: Label
var inventory_button: Button
var sequence_button: Button
var _hints_wanted := true      # F1's (or Hide's) choice: the toolbar shown or folded away
var _docked := false
var quality_hint: Label
var toast_panel: PanelContainer
var toast_label: Label
var legend: OverlayLegend          # the overlays' card and colour scale, shown while one is on
var _toast_tween: Tween
var _was_counting := false


func _init() -> void:
	name = "Hud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# The map, top left.
	map_card = _card()
	map_card.position = Vector2(12, 12)
	add_child(map_card)
	var mc := VBoxContainer.new()
	mc.add_theme_constant_override("separation", 2)
	mc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_card.add_child(mc)
	map_title = UiTheme.label("Classic block")
	mc.add_child(map_title)
	map_body = UiTheme.label("", "DimLabel")
	mc.add_child(map_body)

	# The charges, top right: one count per group in the group's colour, and what the plan will do.
	charge_card = _card()
	charge_card.anchor_left = 1.0
	charge_card.anchor_right = 1.0
	charge_card.offset_left = -12
	charge_card.offset_right = -12
	charge_card.offset_top = 12
	charge_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(charge_card)
	var cc := VBoxContainer.new()
	cc.add_theme_constant_override("separation", 4)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	charge_card.add_child(cc)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(head)
	head.add_child(UiTheme.label("Charges", "HeaderLabel"))
	var counts := HBoxContainer.new()
	counts.add_theme_constant_override("separation", 10)
	counts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(counts)
	for g in Charges.GROUPS:
		var l := Button.new()
		l.flat = true
		l.toggle_mode = true
		l.button_group = group_chips
		l.focus_mode = Control.FOCUS_NONE
		l.theme_type_variation = "SmallButton"
		l.tooltip_text = "Group %d: click to place new charges in it" % (g + 1)
		l.pressed.connect(func(): if rig: rig.select_group(g))
		counts.add_child(l)
		group_counts.append(l)
	charge_status = UiTheme.label("", "DimLabel")
	cc.add_child(charge_status)

	# What a click places, with the buttons that open the inventory and the sequence.
	var pc := HBoxContainer.new()
	pc.add_theme_constant_override("separation", 8)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(pc)
	place_icon = PlaceableIcon.new("burst", 26)
	place_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pc.add_child(place_icon)
	place_label = UiTheme.label("")
	place_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.add_child(place_label)
	inventory_button = UiTheme.button("Inventory  I", func(): inventory_pressed.emit(), "SmallButton")
	inventory_button.tooltip_text = "Everything you can place"
	inventory_button.focus_mode = Control.FOCUS_NONE
	pc.add_child(inventory_button)
	sequence_button = UiTheme.button("Sequence  L", func(): sequence_pressed.emit(), "SmallButton")
	sequence_button.tooltip_text = "Plan the order the charges go off in"
	sequence_button.focus_mode = Control.FOCUS_NONE
	pc.add_child(sequence_button)

	# The toolbar, along the bottom.
	hints = _card()
	hints.anchor_left = 0.5
	hints.anchor_right = 0.5
	hints.anchor_top = 1.0
	hints.anchor_bottom = 1.0
	hints.offset_top = -12
	hints.offset_bottom = -12
	hints.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hints.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(hints)
	var strip := HFlowContainer.new()
	strip.add_theme_constant_override("h_separation", 6)
	strip.add_theme_constant_override("v_separation", 6)
	strip.alignment = FlowContainer.ALIGNMENT_CENTER
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hints.add_child(strip)
	hint_strip = strip
	var fly := UiTheme.label("Fly: hold right mouse, WASD", "DimLabel")
	fly.add_theme_font_size_override("font_size", 12)
	fly.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fly.tooltip_text = "Hold the right mouse button and use W, A, S and D to fly, Q and E to go down and up, Shift to go faster"
	fly.mouse_filter = Control.MOUSE_FILTER_PASS
	strip.add_child(fly)
	for h in HINTS:
		if h[3] == "|" or h[2] == "tool_place":
			strip.add_child(_cluster_gap())
		var b := _tool_button(h[0], h[1], h[2], h[3])
		strip.add_child(b)
		buttons[h[2]] = b
	(buttons.tool_place as Button).button_pressed = true
	quality_hint = Label.new()   # kept for the preset's name; the Quality button shows it

	show_button = UiTheme.button("Toolbar  F1", func(): action.emit("hide"), "SmallButton")
	show_button.focus_mode = Control.FOCUS_NONE
	show_button.tooltip_text = "Show the toolbar again"
	show_button.anchor_left = 1.0
	show_button.anchor_right = 1.0
	show_button.anchor_top = 1.0
	show_button.anchor_bottom = 1.0
	show_button.offset_left = -12
	show_button.offset_right = -12
	show_button.offset_top = -12
	show_button.offset_bottom = -12
	show_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	show_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	show_button.visible = false
	add_child(show_button)

	legend = OverlayLegend.new()
	legend.picked.connect(func(m): action.emit("overlay:" + m))
	add_child(legend)
	# The toast, just above the toolbar.
	toast_panel = PanelContainer.new()
	toast_panel.theme_type_variation = "ToastPanel"
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.anchor_left = 0.5
	toast_panel.anchor_right = 0.5
	toast_panel.anchor_top = 1.0
	toast_panel.anchor_bottom = 1.0
	toast_panel.offset_top = -72
	toast_panel.offset_bottom = -72
	toast_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toast_panel.visible = false
	add_child(toast_panel)
	toast_label = UiTheme.label("")
	toast_panel.add_child(toast_label)


func _ready() -> void:
	resized.connect(_fit_hints)
	hints.resized.connect(_place_bottom)
	_fit_hints()


## The toolbar is one row when the screen is wide enough and wraps onto more when it isn't: the card is as wide as the
## buttons in a row, but no wider than the screen less its margins.
func _fit_hints() -> void:
	var w := 0.0
	for pair in hint_strip.get_children():
		w += (pair as Control).get_combined_minimum_size().x + 6.0
	var room := get_viewport_rect().size.x - 24.0 - 24.0 if is_inside_tree() else w
	hints.custom_minimum_size.x = minf(w, room)
	hints.reset_size()
	_place_bottom()


## A toolbar button: its label and, smaller, its shortcut, with a tooltip that says what it does.
func _tool_button(key: String, text: String, id: String, style: String) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = "AccentButton" if style == "accent" else "SmallButton"
	var short := key.replace("+click", "")
	b.text = text if key == "Click" else "%s  %s" % [text, short]
	if style == "accent":
		b.custom_minimum_size.x = 92
	if style == "tool":
		b.toggle_mode = true
		b.button_group = tool_group
		b.tooltip_text = "%s (%s)" % [TOOL_HELP[id], key]
	else:
		b.toggle_mode = style == "toggle"
		b.tooltip_text = "%s (%s)" % [text, key]
	if style == "toggle":
		# A toggle reports its own state back through set_toggle once the game has acted on it.
		b.toggled.connect(func(_on): action.emit(id))
	else:
		b.pressed.connect(func(): action.emit(id))
	return b


func _cluster_gap() -> Control:
	var gap := VSeparator.new()
	gap.custom_minimum_size = Vector2(6, 22)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


## Which click tool is on: "tool_place", "tool_remove" or "tool_pick".
func set_tool(id: String) -> void:
	var b: Button = buttons.get(id)
	if b and not b.button_pressed:
		b.set_pressed_no_signal(true)
		# A ButtonGroup only lets go of the others when pressed through it, so do it by hand here.
		for o in tool_group.get_buttons():
			if o != b:
				o.set_pressed_no_signal(false)


## Shows a toggle (slow motion, extra graphics) as on or off without pressing it.
func set_toggle(id: String, on: bool) -> void:
	var b: Button = buttons.get(id)
	if b:
		b.set_pressed_no_signal(on)


## Shows which overlay is on, on its toolbar button and its card (see Overlays.MODES).
func set_overlay(mode: String) -> void:
	var b: Button = buttons.get("overlay")
	if b:
		b.text = "Overlay  O" if mode == "off" else "%s  O" % Overlays.NAMES[mode]
	legend.show_mode(mode)
	if is_inside_tree():
		_fit_hints()


func _card() -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "CardPanel"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func setup(r: Charges) -> void:
	rig = r
	rig.changed.connect(refresh)
	refresh()


## Shows which map is in use: the classic block, or the seed and a line per building.
func show_map(map_seed: int, buildings: Array) -> void:
	if map_seed == 0:
		map_title.text = "Classic block"
		map_body.text = "Hotel, office tower, car park, warehouse and church"
		return
	map_title.text = "Seed %d" % map_seed
	map_body.text = "\n".join(buildings.map(func(b): return "%s, %d storeys" % [b.label, b.storeys]))


func set_preset(preset_name: String) -> void:
	if quality_hint:
		quality_hint.text = "quality: %s" % preset_name
	if buttons.has("quality"):
		buttons.quality.text = "Quality: %s  F2" % preset_name
		buttons.quality.tooltip_text = "Quality preset in use: %s. Click for the next one (F2)" % preset_name
	_fit_hints()


func toggle_hints() -> void:
	_hints_wanted = not _hints_wanted
	hints.visible = _hints_wanted
	show_button.visible = not _hints_wanted
	_place_bottom()


## The sequence view takes the bottom of the screen: the toolbar moves up to sit just above it, and the toast above
## the toolbar.
func set_docked(open: bool, height := 0.0) -> void:
	_docked = open
	_dock_height = height if open else 0.0
	_place_bottom()


func _place_bottom() -> void:
	var base := -(12.0 + _dock_height + (8.0 if _docked else 0.0))
	hints.offset_top = base
	hints.offset_bottom = base
	show_button.offset_top = base
	show_button.offset_bottom = base
	# The toolbar's real height: it may have wrapped onto a second row, which its minimum size doesn't know yet.
	var bar := maxf(hints.size.y, hints.get_combined_minimum_size().y) if hints.visible else show_button.get_combined_minimum_size().y
	toast_panel.offset_top = base - bar - 12.0
	toast_panel.offset_bottom = toast_panel.offset_top


## The charge card shows nothing the charge panel doesn't, so it steps aside while the panel is open.
func set_panel_open(open: bool) -> void:
	charge_card.visible = not open


## A short message that fades away after a couple of seconds; a new one replaces the last.
func toast(text: String) -> void:
	toast_label.text = text
	toast_panel.visible = true
	toast_panel.modulate.a = 1.0
	# The panel grows from its centre: settle its size on the new text so it stays centred.
	toast_panel.reset_size()
	if _toast_tween:
		_toast_tween.kill()
	if not is_inside_tree():
		return
	_toast_tween = create_tween()
	_toast_tween.tween_interval(TOAST_SECONDS)
	_toast_tween.tween_property(toast_panel, "modulate:a", 0.0, 0.4)
	_toast_tween.tween_callback(func(): toast_panel.visible = false)


func refresh() -> void:
	if rig == null:
		return
	var it := Placeables.find(Placeables.active(rig))
	place_icon.shape = it.get("icon", "burst")
	place_icon.color = Charges.GROUP_COLORS[rig.group]
	place_label.text = "Placing: %s, group %d" % [it.get("name", "nothing"), rig.group + 1]
	for g in Charges.GROUPS:
		var n := rig.count(g)
		var col: Color = Charges.GROUP_COLORS[g]
		var chip := group_counts[g]
		chip.text = ("▸● %d" if g == rig.group else "● %d") % n
		var shown := col if n > 0 or g == rig.group else col * Color(1, 1, 1, 0.4)
		for k in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			chip.add_theme_color_override(k, shown.lightened(0.2) if k != "font_color" else shown)
		if g == rig.group and not chip.button_pressed:
			chip.set_pressed_no_signal(true)
	if buttons.has("fire"):
		buttons.fire.disabled = rig.count() == 0 or rig.counting()
	var counting := rig.counting()
	if counting:
		charge_status.text = "Firing… %.1f s" % maxf(rig.clock, 0.0)
	elif rig.count() == 0:
		charge_status.text = "None placed. Click a wall or column to place one."
	else:
		charge_status.text = "%d placed, numbered in firing order; the last goes off at %.2f s." % [rig.count(), rig.length()]
	if counting and not _was_counting:
		var n: int = rig.queue.size()
		toast("Fired %d charge%s" % [n, "" if n == 1 else "s"])
	_was_counting = counting


func _process(_dt: float) -> void:
	if visible and rig and rig.counting():
		refresh()
