class_name UiDesk
extends Control
## Keeps every pop-out panel (UiWindow): opens, closes and toggles them by name, brings a clicked one to the front,
## puts each where it belongs the first time it opens, and remembers where the player left them, how big, folded or
## not and open or not, in user://ui_layout.cfg, so the game opens next time as it was left. Reset layout puts them
## all back where they started.
##
## Anything can add a panel of its own with add_window (the charge payload panel, a tool's page): it then has a line
## in the Windows menu, opens and closes like the rest and is remembered with them.

signal window_toggled(id: String, open: bool)

const TOP := 40.0              # panels stay below the menu bar
const LAYOUT_FILE := "user://ui_layout.cfg"

static var layout_file := LAYOUT_FILE   # "" keeps no layout (the checks run with it off)

var windows := {}               # id -> UiWindow, in the order they were added
var _saved := {}                # id -> its layout, as last loaded or saved
var _loaded := false
var _save_due := false


func _init() -> void:
	name = "UiDesk"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	get_viewport().size_changed.connect(_on_resize)


func top_margin() -> float:
	return TOP


## Adds a panel holding this control. place says where it opens the first time: top_left, top_right, left, right,
## bottom, bottom_wide or center.
func add_window(id: String, title: String, content: Control, key := "", place := "center", resizable := true) -> UiWindow:
	var w := UiWindow.new(id, title, key)
	w.place = place
	w.resizable = resizable
	w.desk = self
	add_child(w)
	w.set_content(content)
	w.visible = false
	windows[id] = w
	w.closed.connect(func():
		window_toggled.emit(id, false)
		save_soon())
	w.opened.connect(func():
		window_toggled.emit(id, true)
		save_soon())
	w.moved.connect(save_soon)
	if _saved.has(id):
		w.apply_layout(_saved[id])
	return w


func window(id: String) -> UiWindow:
	return windows.get(id)


func is_open(id: String) -> bool:
	var w: UiWindow = windows.get(id)
	return w != null and w.visible


func open(id: String) -> void:
	var w: UiWindow = windows.get(id)
	if w:
		w.open()


func close(id: String) -> void:
	var w: UiWindow = windows.get(id)
	if w:
		w.close()


func toggle(id: String) -> void:
	var w: UiWindow = windows.get(id)
	if w:
		w.toggle()


func set_open(id: String, on: bool) -> void:
	if on:
		open(id)
	else:
		close(id)


## Brings a panel to the front of the others.
func raise(w: UiWindow) -> void:
	if w.get_parent() == self and w.get_index() != get_child_count() - 1:
		move_child(w, get_child_count() - 1)


## The open panel on top under a point of the screen, or null.
func window_at(p: Vector2) -> UiWindow:
	for i in range(get_child_count() - 1, -1, -1):
		var w := get_child(i) as UiWindow
		if w and w.visible and Rect2(w.global_position, w.size).has_point(p):
			return w
	return null


## A click anywhere on a panel brings it to the front (the click still goes on to what was clicked).
func _input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and is_visible_in_tree():
		var w := window_at(e.position)
		if w:
			raise(w)


## Where a panel opens the first time, from its place (see add_window), for a screen this size.
func default_position(w: UiWindow) -> Vector2:
	# Measured with its contents showing, as it will be when open.
	var was := w.content.visible if w.content else true
	if w.content:
		w.content.visible = true
	w.fit()
	var at := _default_at(w)
	if w.content:
		w.content.visible = was
	w.fit()
	return at


func _default_at(w: UiWindow) -> Vector2:
	var room := get_viewport_rect().size if is_inside_tree() else Vector2(1280, 720)
	var s := w.size
	match w.place:
		"top_left": return Vector2(UiWindow.EDGE, TOP)
		"top_right": return Vector2(room.x - s.x - UiWindow.EDGE, TOP)
		"left": return Vector2(UiWindow.EDGE, TOP + 130.0)
		"right": return Vector2(room.x - s.x - UiWindow.EDGE, TOP + 150.0)
		"bottom": return Vector2((room.x - s.x) * 0.5, room.y - s.y - UiWindow.EDGE)
		"bottom_wide":
			w.user_size.x = room.x - UiWindow.EDGE * 2.0
			w.fit()
			return Vector2(UiWindow.EDGE, room.y - w.size.y - 76.0)
	# Centred, each one a little further down and across so two don't open exactly on top of each other.
	var n := windows.keys().find(w.id)
	return Vector2((room.x - s.x) * 0.5, maxf(TOP, (room.y - s.y) * 0.4)) + Vector2(24, 24) * float(n % 5)


## Every panel back where it starts, at the size it needs; only the ones open to begin with stay open.
func reset_layout(open_ids: Array) -> void:
	_saved.clear()
	for id in windows:
		var w: UiWindow = windows[id]
		w.user_size = Vector2.ZERO
		w.set_collapsed(false)
		w.position = default_position(w)
		w.placed = true
		if open_ids.has(id):
			w.open()
		else:
			w.close()
	save_soon()


## Reads the layout the player left last time. Call before adding the panels; returns false when there is none.
func load_layout() -> bool:
	_loaded = true
	if layout_file == "":
		return false
	var c := ConfigFile.new()
	if c.load(layout_file) != OK:
		return false
	for id in c.get_sections():
		var d := {}
		for k in c.get_section_keys(id):
			d[k] = c.get_value(id, k)
		_saved[id] = d
	return not _saved.is_empty()


func has_saved(id: String) -> bool:
	return _saved.has(id)


## Saves the layout at the end of this frame (a drag saves once, when it ends, not on every move).
func save_soon() -> void:
	if _save_due or layout_file == "":
		return
	_save_due = true
	save_layout.call_deferred()


func save_layout() -> void:
	_save_due = false
	if layout_file == "":
		return
	var c := ConfigFile.new()
	for id in windows:
		var d: Dictionary = windows[id].layout()
		_saved[id] = d
		for k in d:
			c.set_value(id, k, d[k])
	c.save(layout_file)


## A smaller window pulls every panel back onto it.
func _on_resize() -> void:
	for w in windows.values():
		if w.visible:
			w.fit()
			w.clamp_to_screen()
