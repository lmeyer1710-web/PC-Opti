class_name SettingsPanel
extends VBoxContainer
## The Settings panel (Graphics > Settings, F3): the quality preset, then every graphics setting on its own (left at
## "Preset" it follows the preset), the display and the camera. A change takes effect at once and is kept for next
## time (GameSettings). Reset puts everything back to how the game first came.

var settings: GameSettings
var pickers := {}              # key -> OptionButton
var sliders := {}              # key -> HSlider
var slider_labels := {}        # key -> the Label showing its value
var fps_check: CheckBox
var _quiet := false            # filling the controls from the settings: don't write them back

const ROWS := [
	["Quality", ""],
	["preset", "Quality preset", "Sets every graphics setting below at once (F2 steps through them)"],
	["Anti-aliasing and shadows", ""],
	["msaa", "Multisample AA", "Smooths the edges of everything; the costliest kind"],
	["screen_aa", "Screen AA", "A cheap pass over the finished picture that softens jagged edges"],
	["taa", "Temporal AA", "Smooths edges and shimmer over several frames; can smear fast debris"],
	["fsr2_aa", "FSR 2 anti-aliasing", "AMD FSR 2 at full resolution: the cleanest edges and the least shimmer on fine detail; takes over from multisample and temporal AA while on"],
	["shadows", "Sun shadow detail", "How sharp the sun's shadows are"],
	["Light", ""],
	["ssao", "Ambient occlusion", "Darkens corners and creases where light can't reach"],
	["ssil", "Bounced light (screen)", "Light bouncing off what is on screen"],
	["ssr", "Reflections", "Wet streets and glass reflecting what is on screen"],
	["bounce", "Bounced light (whole block)", "Light bouncing round the whole block (SDFGI)"],
	["haze", "Volumetric haze", "Real volumes of lit air: shafts of sun and glowing dust"],
	["glow", "Glow", "The soft bloom round bright lights and sparks"],
	["particles", "Dust and debris particles", "How many dust and debris particles may be alive at once"],
	["Resolution", ""],
	["render_scale", "Render scale", "Draws the 3D scene smaller and scales it up: faster, a little softer"],
	["upscaler", "Upscaler", "How a smaller render is scaled up to the screen"],
	["Display", ""],
	["window", "Window", ""],
	["vsync", "Vsync", "Waits for the screen: no tearing, but no faster than the screen's rate"],
	["max_fps", "Frame rate cap", ""],
	["ui_scale", "Interface size", "How big the menus and panels are drawn"],
	["show_fps", "Show frame rate", "On the right of the menu bar"],
	["Camera", ""],
	["fov", "Field of view", "", 35.0, 90.0, 1.0, "%d°"],
	["look", "Mouse speed", "How fast the view turns as you move the mouse", 0.3, 3.0, 0.05, "%.2f×"],
	["fly", "Flying speed", "How fast WASD flies (Shift is faster still)", 3.0, 30.0, 0.5, "%.1f m/s"],
]


func setup(s: GameSettings) -> void:
	settings = s
	name = "SettingsPanel"
	add_theme_constant_override("separation", 6)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(440, 420)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("v_separation", 6)
	grid.add_theme_constant_override("h_separation", 12)
	scroll.add_child(grid)
	for r in ROWS:
		if r[1] == "":
			var h := UiTheme.label(r[0], "HeaderLabel")
			grid.add_child(h)
			grid.add_child(Control.new())
			continue
		var l := UiTheme.label(r[1])
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.tooltip_text = r[2]
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		grid.add_child(l)
		var key: String = r[0]
		if key == "show_fps":
			fps_check = CheckBox.new()
			fps_check.focus_mode = Control.FOCUS_NONE
			fps_check.toggled.connect(func(on): if not _quiet: settings.set_value("show_fps", on))
			grid.add_child(fps_check)
		elif r.size() > 3:
			var h := HBoxContainer.new()
			h.custom_minimum_size.x = 200
			var sl := HSlider.new()
			sl.min_value = r[3]
			sl.max_value = r[4]
			sl.step = r[5]
			sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sl.focus_mode = Control.FOCUS_NONE
			sl.tooltip_text = r[2]
			var vl := UiTheme.label("", "DimLabel")
			vl.custom_minimum_size.x = 64
			var fmt: String = r[6]
			sl.value_changed.connect(func(v):
				vl.text = fmt % v
				if not _quiet:
					settings.set_value(key, v))
			h.add_child(sl)
			h.add_child(vl)
			grid.add_child(h)
			sliders[key] = sl
			slider_labels[key] = vl
		else:
			var o := OptionButton.new()
			o.focus_mode = Control.FOCUS_NONE
			o.custom_minimum_size.x = 200
			o.tooltip_text = r[2]
			for c in GameSettings.choices(key):
				o.add_item(c[1])
				o.set_item_metadata(o.item_count - 1, c[0])
			o.item_selected.connect(func(i): if not _quiet: settings.set_value(key, o.get_item_metadata(i)))
			grid.add_child(o)
			pickers[key] = o
	var foot := HBoxContainer.new()
	add_child(foot)
	var note := UiTheme.label("Changes take effect at once and are kept.", "DimLabel")
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(note)
	var reset := UiTheme.button("Reset to defaults", func(): settings.reset(), "SmallButton")
	reset.focus_mode = Control.FOCUS_NONE
	foot.add_child(reset)
	settings.changed.connect(func(_k): refresh())
	refresh()


## Shows the settings as they are now (after a preset puts the rest back to following it, say).
func refresh() -> void:
	_quiet = true
	for k in pickers:
		var o: OptionButton = pickers[k]
		var v := str(settings.get_value(k))
		for i in o.item_count:
			if str(o.get_item_metadata(i)) == v:
				o.select(i)
	for k in sliders:
		(sliders[k] as HSlider).value = float(settings.get_value(k))
		(slider_labels[k] as Label).text = _fmt(k, float(settings.get_value(k)))
	if fps_check:
		fps_check.button_pressed = bool(settings.get_value("show_fps"))
	_quiet = false


func _fmt(k: String, v: float) -> String:
	for r in ROWS:
		if r[0] == k and r.size() > 6:
			return r[6] % v
	return str(v)


## Sets one setting as if the player had picked it here (for the checks).
func pick(k: String, value: Variant) -> void:
	if pickers.has(k):
		var o: OptionButton = pickers[k]
		for i in o.item_count:
			if str(o.get_item_metadata(i)) == str(value):
				o.select(i)
				o.item_selected.emit(i)
				return
	elif sliders.has(k):
		(sliders[k] as HSlider).value = float(value)
