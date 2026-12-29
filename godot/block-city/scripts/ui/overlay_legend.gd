class_name OverlayLegend
extends PanelContainer
## The overlays' card, on the left of the screen while an overlay is on: a button for each overlay (one press switches
## to it, Off hides them), the colour scale of the one in use with its units (percent of capacity, or tonnes), and a
## line on what it shows. Only its buttons take the mouse.

signal picked(mode: String)

var title: Label
var help: Label
var chips := {}                 # mode -> its Button
var chip_group := ButtonGroup.new()
var bar: TextureRect
var swatches: HBoxContainer
var ticks: HBoxContainer


func _init() -> void:
	name = "OverlayLegend"
	theme_type_variation = "CardPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = 12
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size.x = 280
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	title = UiTheme.label("Overlay", "HeaderLabel")
	box.add_child(title)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	for m in Overlays.MODES:
		var b := Button.new()
		b.text = Overlays.NAMES[m]
		b.toggle_mode = true
		b.button_group = chip_group
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = "SmallButton"
		b.tooltip_text = Overlays.HELP.get(m, "Hide the overlay")
		b.pressed.connect(func(): picked.emit(m))
		row.add_child(b)
		chips[m] = b
	bar = TextureRect.new()
	bar.custom_minimum_size = Vector2(256, 14)
	bar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bar.stretch_mode = TextureRect.STRETCH_SCALE
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(bar)
	ticks = HBoxContainer.new()
	ticks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(ticks)
	swatches = HBoxContainer.new()
	swatches.add_theme_constant_override("separation", 10)
	swatches.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(swatches)
	help = UiTheme.label("", "DimLabel")
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size.x = 256
	help.add_theme_font_size_override("font_size", 12)
	box.add_child(help)
	visible = false


## Shows the card for a mode (hidden for off).
func show_mode(m: String) -> void:
	visible = m != "off"
	var b: Button = chips.get(m)
	if b:
		b.set_pressed_no_signal(true)
		for o in chip_group.get_buttons():
			if o != b:
				o.set_pressed_no_signal(false)
	if m == "off":
		return
	title.text = "Overlay: %s  (O)" % Overlays.NAMES[m]
	help.text = Overlays.HELP.get(m, "")
	for c in ticks.get_children() + swatches.get_children():
		c.queue_free()
	var stops := Overlays.legend(m)
	var is_bar := not (m in ["joints", "members"])
	bar.visible = is_bar
	ticks.visible = is_bar
	swatches.visible = not is_bar
	if is_bar:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array()
		g.colors = PackedColorArray()
		for k in stops.size():
			g.add_point(float(k) / maxf(stops.size() - 1, 1), stops[k][1])
		var tex := GradientTexture1D.new()
		tex.gradient = g
		bar.texture = tex
		for k in stops.size():
			var l := UiTheme.label(stops[k][0], "DimLabel")
			l.add_theme_font_size_override("font_size", 12)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if k == 0 else (HORIZONTAL_ALIGNMENT_RIGHT if k == stops.size() - 1 else HORIZONTAL_ALIGNMENT_CENTER)
			ticks.add_child(l)
	else:
		for s in stops:
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 4)
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sw := ColorRect.new()
			sw.color = s[1]
			sw.custom_minimum_size = Vector2(12, 12)
			sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(sw)
			var l := UiTheme.label(s[0], "DimLabel")
			l.add_theme_font_size_override("font_size", 12)
			h.add_child(l)
			swatches.add_child(h)
