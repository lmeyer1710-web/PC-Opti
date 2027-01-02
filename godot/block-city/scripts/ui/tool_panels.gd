class_name ToolPanels
## The smaller pop-out panels opened from the menu bar: Simulation (speed, the structural check, the map), Camera
## (viewpoints, field of view, mouse and flying speed), Performance (frame rate, frame and physics time with a graph,
## draw calls, memory, bodies awake) and Controls (every key and mouse action in one list).
## Each sends what the player picks as an action id, the same ids the menus use (GameUi._on_action).


## A row of buttons of which one is on (speed, the check): ids and labels, with what to send for each.
static func choice_row(items: Array, send: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	var g := ButtonGroup.new()
	for it in items:
		var b := Button.new()
		b.text = it[1]
		b.toggle_mode = true
		b.button_group = g
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = "SmallButton"
		b.set_meta("id", it[0])
		if it.size() > 2:
			b.tooltip_text = it[2]
		b.pressed.connect(func(): send.call(it[0]))
		h.add_child(b)
	return h


static func set_choice(row: HBoxContainer, id: String) -> void:
	for b in row.get_children():
		(b as Button).set_pressed_no_signal(str(b.get_meta("id")) == id)


static func _slider(settings: GameSettings, key: String, lo: float, hi: float, step: float, fmt: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size.x = 160
	var l := UiTheme.label("", "DimLabel")
	l.custom_minimum_size.x = 70
	var quiet := [false]
	var show := func():
		quiet[0] = true
		s.value = float(settings.get_value(key))
		l.text = fmt % s.value
		quiet[0] = false
	s.value_changed.connect(func(v):
		l.text = fmt % v
		if not quiet[0]:
			settings.set_value(key, v))
	settings.changed.connect(func(_k): show.call())
	show.call()
	h.add_child(s)
	h.add_child(l)
	return h


## Simulation: how fast time runs, which structural check decides what stands, the map, and how much is moving.
class SimPanel extends VBoxContainer:
	signal action(id: String)
	var speed_row: HBoxContainer
	var check_row: HBoxContainer
	var live_row: HBoxContainer
	var stats_label: Label
	var stats: Callable           # -> {"moving": int, "pieces": int} from the game, when there is one
	var _t := 0.0

	func _init() -> void:
		name = "SimPanel"
		add_child(UiTheme.label("Speed", "HeaderLabel"))
		speed_row = ToolPanels.choice_row([["1.0", "Full"], ["0.5", "Half"], ["0.25", "Quarter", "Slow motion (T)"],
			["0.1", "Tenth"]], func(v): action.emit("speed:" + v))
		add_child(speed_row)
		add_child(UiTheme.label("The camera keeps flying at full speed in slow motion.", "DimLabel"))
		add_child(HSeparator.new())
		add_child(UiTheme.label("Structural check  F", "HeaderLabel"))
		check_row = ToolPanels.choice_row([["classic", "Classic", "The quick check: load paths and capacities"],
			["frame", "Frame analysis", "The real frame analysis: bending, shear and sway in every member"]],
			func(v): action.emit("check_kind:" + v))
		add_child(check_row)
		if not FrameSolver.available():
			(check_row.get_child(1) as Button).disabled = true
			(check_row.get_child(1) as Button).tooltip_text = "The frame analysis isn't in this build"
		add_child(UiTheme.label("Buildings  P", "HeaderLabel"))
		live_row = ToolPanels.choice_row([["still", "Stand still", "Buildings stand still until the structural check lets pieces go"],
			["live", "Live structures", "Every building stands in the physics as one structure, held together by joints that break"]],
			func(v): action.emit("live_mode:" + v))
		add_child(live_row)
		add_child(UiTheme.label("Switching builds the map again.", "DimLabel"))
		add_child(HSeparator.new())
		add_child(UiTheme.label("Map", "HeaderLabel"))
		var h := HBoxContainer.new()
		for b in [["Rebuild  R", "rebuild"], ["New map  N", "new_map"], ["Classic block  M", "classic"]]:
			var id: String = b[1]
			var btn := UiTheme.button(b[0], func(): action.emit(id), "SmallButton")
			btn.focus_mode = Control.FOCUS_NONE
			h.add_child(btn)
		add_child(h)
		add_child(HSeparator.new())
		stats_label = UiTheme.label("", "DimLabel")
		add_child(stats_label)
		refresh()

	func refresh() -> void:
		var ts := Engine.time_scale
		var best := "1.0"
		for v in ["1.0", "0.5", "0.25", "0.1"]:
			if absf(float(v) - ts) < absf(float(best) - ts):
				best = v
		ToolPanels.set_choice(speed_row, best)
		ToolPanels.set_choice(check_row, PieceWorld.check_kind)
		ToolPanels.set_choice(live_row, "live" if PieceWorld.live_mode else "still")
		var s: Dictionary = stats.call() if stats.is_valid() else {}
		stats_label.text = "Pieces moving: %d of %d\nSimulation speed: %d%%" % [s.get("moving", 0), s.get("pieces", 0), roundi(ts * 100.0)]

	func _process(dt: float) -> void:
		_t += dt
		if _t > 0.25 and is_visible_in_tree():
			_t = 0.0
			refresh()


## Camera: jump to a viewpoint, and set the field of view, mouse speed and flying speed.
class CameraPanel extends VBoxContainer:
	signal action(id: String)
	## [id, label, classic block only]
	const VIEWS := [["hotel", "Main building", false], ["street", "Street level", false], ["close", "Close up", false],
		["orbit", "High view", false], ["corner", "Square corner", true], ["verge", "West verge", true],
		["placed", "Warehouse front", true], ["tower", "Glass tower", true]]
	var view_buttons := {}

	func setup(settings: GameSettings) -> void:
		name = "CameraPanel"
		add_child(UiTheme.label("Viewpoints", "HeaderLabel"))
		var grid := GridContainer.new()
		grid.columns = 4
		for v in VIEWS:
			var id: String = v[0]
			var b := UiTheme.button(v[1], func(): action.emit("camera:" + id), "SmallButton")
			b.focus_mode = Control.FOCUS_NONE
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if v[2]:
				b.tooltip_text = "On the classic block"
			grid.add_child(b)
			view_buttons[id] = b
		add_child(grid)
		add_child(HSeparator.new())
		var g2 := GridContainer.new()
		g2.columns = 2
		for s in [["Field of view", "fov", 35.0, 90.0, 1.0, "%d°"], ["Mouse speed", "look", 0.3, 3.0, 0.05, "%.2f×"],
				["Flying speed", "fly", 3.0, 30.0, 0.5, "%.1f m/s"]]:
			g2.add_child(UiTheme.label(s[0]))
			g2.add_child(ToolPanels._slider(settings, s[1], s[2], s[3], s[4], s[5]))
		add_child(g2)
		add_child(HSeparator.new())
		add_child(UiTheme.label("Hold the right mouse button to look round, and use W A S D to fly,\nQ and E to go down and up, Shift to go faster.", "DimLabel"))

	## The classic block's own viewpoints only work there.
	func set_classic(on: bool) -> void:
		for v in VIEWS:
			if v[2]:
				(view_buttons[v[0]] as Button).disabled = not on


## Performance: what the game costs right now. Read from the engine's own counters four times a second, with the
## last few seconds of frame times drawn as a graph.
class PerfPanel extends VBoxContainer:
	var lines: Label
	var graph: Control
	var times := PackedFloat32Array()
	var stats: Callable           # -> {"moving": int, "pieces": int} from the game
	var _t := 0.0
	const SAMPLES := 180

	func _init() -> void:
		name = "PerfPanel"
		graph = Control.new()
		graph.custom_minimum_size = Vector2(300, 70)
		graph.draw.connect(_draw_graph)
		graph.tooltip_text = "Frame time, the last few seconds (the lines are 60 and 30 frames a second)"
		graph.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(graph)
		lines = UiTheme.label("")
		lines.add_theme_font_size_override("font_size", 13)
		add_child(lines)
		times.resize(SAMPLES)

	func _process(dt: float) -> void:
		if not is_visible_in_tree():
			return
		times.remove_at(0)
		times.append(dt * 1000.0)
		graph.queue_redraw()
		_t += dt
		if _t < 0.25:
			return
		_t = 0.0
		var s: Dictionary = stats.call() if stats.is_valid() else {}
		lines.text = "\n".join([
			"Frame rate      %d fps" % Engine.get_frames_per_second(),
			"Frame           %.1f ms" % (Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0),
			"Physics step    %.1f ms" % (Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0),
			"Draw calls      %d" % Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			"Objects drawn   %d" % Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			"Video memory    %d MB" % (Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0),
			"Memory          %d MB" % (Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0),
			"Bodies awake    %d" % Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
			"Pieces moving   %d of %d" % [s.get("moving", 0), s.get("pieces", 0)],
		])

	func _draw_graph() -> void:
		var sz := graph.size
		graph.draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0.35))
		var top := 50.0     # ms at the top of the graph
		for ms in [16.7, 33.3]:
			var y: float = sz.y - sz.y * ms / top
			graph.draw_line(Vector2(0, y), Vector2(sz.x, y), Color(1, 1, 1, 0.15))
		var pts := PackedVector2Array()
		for i in times.size():
			pts.append(Vector2(sz.x * i / float(SAMPLES - 1), sz.y - sz.y * minf(times[i], top) / top))
		graph.draw_polyline(pts, UiTheme.ACCENT, 1.5, true)


## Controls: every key and mouse action, from one table (GameUi.KEYS), so the list can't fall behind the game.
class ControlsPanel extends VBoxContainer:
	func setup(keys: Array) -> void:
		name = "ControlsPanel"
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size = Vector2(420, 380)
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		add_child(scroll)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 16)
		scroll.add_child(grid)
		for k in keys:
			if k[0] == "":
				grid.add_child(UiTheme.label(k[1], "HeaderLabel"))
				grid.add_child(Control.new())
				continue
			var cap := PanelContainer.new()
			cap.theme_type_variation = "KeyCap"
			cap.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			var l := UiTheme.label(k[0])
			l.add_theme_font_size_override("font_size", 13)
			cap.add_child(l)
			grid.add_child(cap)
			grid.add_child(UiTheme.label(k[1]))
		add_child(UiTheme.label("Every one of these is also in the menus along the top.", "DimLabel"))
