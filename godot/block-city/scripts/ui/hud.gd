class_name Hud
extends Control
## The in-game heads-up display: the map in use top left (classic block, or the seed and its buildings), the charges
## placed in each group top right, a strip of key hints along the bottom (F1 hides it), and a short toast in the
## middle of the bottom edge when something happens (a map built, charges fired, slow motion on or off).
## Nothing here takes the mouse, so clicks go straight through to the block.

const HINTS := [["Right mouse + WASD", "fly"], ["Click", "place a charge"], ["Ctrl+click", "remove"],
	["Tab", "charge panel"], ["B", "fire"], ["T", "slow motion"], ["R", "rebuild"], ["N", "new map"],
	["M", "classic block"], ["G", "extra graphics"], ["F2", "quality"], ["Esc", "menu"], ["F1", "hide hints"]]
const TOAST_SECONDS := 2.4

var rig: Charges
var map_card: PanelContainer
var map_title: Label
var map_body: Label
var charge_card: PanelContainer
var group_counts: Array[Label] = []
var charge_status: Label
var hints: PanelContainer
var quality_hint: Label
var toast_panel: PanelContainer
var toast_label: Label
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
		var l := UiTheme.label("")
		l.tooltip_text = "Group %d" % (g + 1)
		counts.add_child(l)
		group_counts.append(l)
	charge_status = UiTheme.label("", "DimLabel")
	cc.add_child(charge_status)

	# The key hints, along the bottom.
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
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 12)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hints.add_child(strip)
	for h in HINTS:
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 4)
		pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cap := PanelContainer.new()
		cap.theme_type_variation = "KeyCap"
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var k := UiTheme.label(h[0])
		k.add_theme_font_size_override("font_size", 12)
		cap.add_child(k)
		pair.add_child(cap)
		var what := UiTheme.label(h[1], "DimLabel")
		what.add_theme_font_size_override("font_size", 12)
		pair.add_child(what)
		if h[0] == "F2":
			quality_hint = what
		strip.add_child(pair)

	# The toast, just above the hints.
	toast_panel = PanelContainer.new()
	toast_panel.theme_type_variation = "ToastPanel"
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.anchor_left = 0.5
	toast_panel.anchor_right = 0.5
	toast_panel.anchor_top = 1.0
	toast_panel.anchor_bottom = 1.0
	toast_panel.offset_top = -64
	toast_panel.offset_bottom = -64
	toast_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toast_panel.visible = false
	add_child(toast_panel)
	toast_label = UiTheme.label("")
	toast_panel.add_child(toast_label)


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


func toggle_hints() -> void:
	hints.visible = not hints.visible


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
	for g in Charges.GROUPS:
		var n := rig.count(g)
		var col: Color = Charges.GROUP_COLORS[g]
		group_counts[g].text = "● %d" % n
		group_counts[g].add_theme_color_override("font_color", col if n > 0 else col * Color(1, 1, 1, 0.35))
	var counting := rig.counting()
	if counting:
		charge_status.text = "Firing… %.1f s" % maxf(rig.clock, 0.0)
	elif rig.count() == 0:
		charge_status.text = "None placed. Click a wall or column to place one."
	else:
		charge_status.text = "%d placed, the last goes off at %.2f s. B fires." % [rig.count(), rig.length()]
	if counting and not _was_counting:
		var n: int = rig.queue.size()
		toast("Fired %d charge%s" % [n, "" if n == 1 else "s"])
	_was_counting = counting


func _process(_dt: float) -> void:
	if visible and rig and rig.counting():
		refresh()
