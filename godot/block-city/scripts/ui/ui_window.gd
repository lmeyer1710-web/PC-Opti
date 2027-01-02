class_name UiWindow
extends Control
## A pop-out panel the player can move, fold, resize and close: a title bar to drag it by (double-click it to fold
## the panel down to its bar), a fold button, a close button, and a grip in the bottom right corner to make it bigger.
## Dragged near the edge of the screen, or near another panel's edge, it snaps to it, so panels can be docked side by
## side or along an edge. It never leaves the screen: a panel dragged off, or left off after the window shrinks, is
## pulled back so its title bar can still be reached.
##
## The panel holds one control (set_content): the charge panel, the inventory, the sequence, a settings page. It is
## as big as that control needs, or bigger once the player has dragged its grip. The windows' keeper (UiDesk) brings a
## clicked panel to the front and remembers where each one was left between runs.

signal closed                  # the close button, or close()
signal opened
signal moved                   # dragged, resized, folded or unfolded by the player (the desk saves the layout)

const TITLE_H := 28.0
const SNAP := 14.0             # how close to an edge a dragged panel snaps to it, in pixels
const EDGE := 8.0              # the gap kept between a snapped panel and the screen's edge
const GRIP := 14.0

var id := ""                   # the panel's name in the layout file and the Windows menu
var title := ""
var shortcut := ""             # the key that shows and hides it, shown on its title bar
var place := "center"          # where it opens the first time (see UiDesk.default_position)
var resizable := true
var collapsed := false
var user_size := Vector2.ZERO  # the size the player dragged it to (zero: as big as its contents need)
var frame: PanelContainer
var bar: HBoxContainer
var title_label: Label
var key_label: Label
var fold_button: Button
var close_button: Button
var body: MarginContainer
var content: Control
var grip: Control
var desk: Node                 # the UiDesk that keeps it (for snapping to the other panels)
var placed := false            # put somewhere yet (from the saved layout, or where it belongs on first opening)
var _drag := false
var _drag_from := Vector2.ZERO
var _resize := false
var _resize_from := Vector2.ZERO
var _size_from := Vector2.ZERO


func _init(window_id := "", window_title := "", key := "") -> void:
	id = window_id
	title = window_title
	shortcut = key
	name = "Window_" + window_id
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	frame = PanelContainer.new()
	frame.theme_type_variation = "WindowPanel"
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(frame)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	frame.add_child(box)

	bar = HBoxContainer.new()
	bar.custom_minimum_size.y = TITLE_H
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.mouse_default_cursor_shape = Control.CURSOR_MOVE
	bar.add_theme_constant_override("separation", 4)
	bar.gui_input.connect(_bar_input)
	box.add_child(bar)
	var pad := Control.new()
	pad.custom_minimum_size.x = 6
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(pad)
	title_label = UiTheme.label(window_title, "WindowTitle")
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_label.clip_text = true
	bar.add_child(title_label)
	key_label = UiTheme.label(key, "DimLabel")
	key_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	key_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key_label.visible = key != ""
	bar.add_child(key_label)
	fold_button = _bar_button("▾", "Fold this panel down to its title bar (or double-click the title)")
	fold_button.pressed.connect(func(): set_collapsed(not collapsed, true))
	bar.add_child(fold_button)
	close_button = _bar_button("✕", "Close this panel (open it again from the menu bar)")
	close_button.pressed.connect(close)
	bar.add_child(close_button)

	body = MarginContainer.new()
	for side in ["left", "right", "bottom"]:
		body.add_theme_constant_override("margin_" + side, 12)
	body.add_theme_constant_override("margin_top", 4)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(body)

	grip = Control.new()
	grip.custom_minimum_size = Vector2(GRIP, GRIP)
	grip.size = Vector2(GRIP, GRIP)
	grip.mouse_filter = Control.MOUSE_FILTER_STOP
	grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	grip.tooltip_text = "Drag to resize"
	grip.draw.connect(_draw_grip)
	grip.gui_input.connect(_grip_input)
	add_child(grip)
	frame.minimum_size_changed.connect(fit)
	visible = false


func _bar_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = "WindowBarButton"
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(24, 22)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


## Puts a control in the panel. A control that draws its own panel (the old fixed panels) loses its background and
## its screen anchors: the window's frame is its panel now, and the window says where it is.
func set_content(c: Control) -> void:
	if content and content.get_parent() == body:
		body.remove_child(content)
	content = c
	if c.get_parent():
		c.get_parent().remove_child(c)
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0
	c.grow_horizontal = Control.GROW_DIRECTION_END
	c.grow_vertical = Control.GROW_DIRECTION_END
	if c is PanelContainer:
		c.theme_type_variation = "FlatPanel"
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.visible = visible
	body.add_child(c)
	fit()


func open() -> void:
	if visible:
		return
	visible = true
	if content:
		content.visible = true
	fit()
	if not placed and desk:
		position = desk.default_position(self)
	placed = true
	clamp_to_screen()
	if desk:
		desk.raise(self)
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	if content:
		content.visible = false
	_drag = false
	_resize = false
	closed.emit()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


## Folds the panel down to its title bar, or opens it out again.
func set_collapsed(on: bool, by_player := false) -> void:
	collapsed = on
	body.visible = not on
	grip.visible = resizable and not on
	fold_button.text = "▸" if on else "▾"
	fit()
	if by_player:
		moved.emit()


## Sizes the window to its contents (or the player's size, if bigger) and puts the grip in its corner.
func fit() -> void:
	var need := frame.get_combined_minimum_size()
	var s := need
	if not collapsed and user_size != Vector2.ZERO:
		s = Vector2(maxf(need.x, user_size.x), maxf(need.y, user_size.y))
	elif collapsed:
		s.x = maxf(need.x, user_size.x)
	frame.position = Vector2.ZERO
	frame.size = s
	size = s
	custom_minimum_size = Vector2.ZERO
	grip.position = s - Vector2(GRIP, GRIP)
	grip.visible = resizable and not collapsed
	grip.queue_redraw()
	if visible and placed:
		clamp_to_screen()


## Keeps the whole panel on the screen, below the menu bar, where it fits; a panel bigger than the screen keeps its
## title bar on it. A panel that grows (the toolbar wrapping onto a second row, a fold opened out) moves up or across
## to stay on screen rather than spilling off the bottom.
func clamp_to_screen() -> void:
	if not is_inside_tree():
		return
	var room := get_viewport_rect().size
	var top: float = UiDesk.TOP if desk == null else desk.top_margin()
	position.x = clampf(position.x, 0.0, maxf(0.0, room.x - size.x))
	position.y = clampf(position.y, top, maxf(top, room.y - size.y))


func _bar_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed and e.double_click:
			set_collapsed(not collapsed, true)
			accept_event()
			return
		_drag = e.pressed
		_drag_from = get_global_mouse_position() - global_position
		if desk:
			desk.raise(self)
		if not e.pressed:
			moved.emit()
		accept_event()
	elif e is InputEventMouseMotion and _drag:
		position = snapped_position(get_global_mouse_position() - _drag_from - (get_parent() as Control).global_position)
		clamp_to_screen()
		accept_event()


func _grip_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_resize = e.pressed
		_resize_from = get_global_mouse_position()
		_size_from = size
		if desk:
			desk.raise(self)
		if not e.pressed:
			moved.emit()
		grip.accept_event()
	elif e is InputEventMouseMotion and _resize:
		resize_to(_size_from + get_global_mouse_position() - _resize_from)
		grip.accept_event()


## Makes the panel this big (no smaller than its contents need, no bigger than the screen).
func resize_to(s: Vector2) -> void:
	var room := get_viewport_rect().size if is_inside_tree() else Vector2(4096, 4096)
	user_size = Vector2(clampf(s.x, 120.0, room.x - EDGE * 2.0), clampf(s.y, TITLE_H + 20.0, room.y - EDGE * 2.0))
	fit()


## Where a panel dragged to p ends up: snapped to the screen's edges, and to the edges of the other open panels
## (side by side, or one above the other, lined up), when it comes within SNAP pixels of them.
func snapped_position(p: Vector2) -> Vector2:
	if not is_inside_tree():
		return p
	var room := get_viewport_rect().size
	var top: float = UiDesk.TOP if desk == null else desk.top_margin()
	var xs := [EDGE, room.x - EDGE - size.x]
	var ys := [top, room.y - EDGE - size.y]
	if desk:
		for w in desk.windows.values():
			if w == self or not w.visible:
				continue
			var r: Rect2 = Rect2(w.position, w.size)
			# Beside it (touching), or lined up with its left or right edge.
			xs.append_array([r.end.x + 4.0, r.position.x - size.x - 4.0, r.position.x, r.end.x - size.x])
			ys.append_array([r.end.y + 4.0, r.position.y - size.y - 4.0, r.position.y, r.end.y - size.y])
	var out := p
	var best := SNAP
	for x in xs:
		if absf(p.x - x) < best:
			best = absf(p.x - x)
			out.x = x
	best = SNAP
	for y in ys:
		if absf(p.y - y) < best:
			best = absf(p.y - y)
			out.y = y
	return out


func _draw_grip() -> void:
	var c := UiTheme.DIM * Color(1, 1, 1, 0.7)
	for i in 3:
		var o := 4.0 + i * 4.0
		grip.draw_line(Vector2(GRIP - 2.0, GRIP - o), Vector2(GRIP - o, GRIP - 2.0), c, 1.0, true)


## The layout this window saves: where it is, how big the player made it, folded or not, open or not.
func layout() -> Dictionary:
	return {"x": position.x, "y": position.y, "w": user_size.x, "h": user_size.y, "open": visible, "folded": collapsed}


func apply_layout(d: Dictionary) -> void:
	placed = true
	position = Vector2(float(d.get("x", position.x)), float(d.get("y", position.y)))
	user_size = Vector2(float(d.get("w", 0.0)), float(d.get("h", 0.0)))
	set_collapsed(bool(d.get("folded", false)))
	visible = bool(d.get("open", false))
	if content:
		content.visible = visible
	if visible:
		fit()
		clamp_to_screen()
