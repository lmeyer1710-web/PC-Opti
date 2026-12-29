class_name UiTheme
## The one look shared by every screen and panel: dark translucent panels, light readable type, a single teal accent
## for what you can act on, and clear hover and pressed states. Built in code from the engine's own font, so the game
## needs no extra assets. Every UI control sits under one root that carries this theme.
##
## Type variations (set theme_type_variation on a control to use one):
##   TitleLabel     the big title on the main menu
##   HeaderLabel    a section heading, in the accent colour
##   DimLabel       secondary text: hints, units, descriptions
##   AccentButton   the one main action on a screen (Play, Build, Fire), filled with the accent
##   SmallButton    a compact button inside a row (Clear, Roll)
##   CardPanel      a smaller, lighter panel for the HUD's cards
##   KeyCap         a key name in the hint strip
##   ToastPanel     the short message that appears when something happens

const ACCENT := Color(0.32, 0.78, 0.80)
const TEXT := Color(0.93, 0.94, 0.95)
const DIM := Color(0.66, 0.69, 0.72)
const PANEL := Color(0.055, 0.06, 0.07, 0.86)
const CARD := Color(0.055, 0.06, 0.07, 0.72)
const CONTROL := Color(0.16, 0.17, 0.19, 0.95)
const HOVER := Color(0.23, 0.25, 0.28, 0.98)
const PRESSED := Color(0.10, 0.11, 0.12, 1.0)
const LINE := Color(1, 1, 1, 0.08)

const FONT_SIZE := 15
const RADIUS := 6

static var _theme: Theme


## The theme, made once and shared: every call returns the same Theme.
static func get_theme() -> Theme:
	if _theme == null:
		_theme = make()
	return _theme


static func box(bg: Color, radius := RADIUS, pad := Vector4(10, 6, 10, 6), border := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	if border.a > 0.0:
		s.set_border_width_all(1)
		s.border_color = border
	s.anti_aliasing = true
	return s


static func make() -> Theme:
	var t := Theme.new()
	t.default_font_size = FONT_SIZE

	# Panels: the big dark ones for menus and the charge panel, lighter cards for the HUD.
	t.set_stylebox("panel", "PanelContainer", box(PANEL, 10, Vector4(18, 16, 18, 16), LINE))
	t.set_stylebox("panel", "Panel", box(PANEL, 10, Vector4(18, 16, 18, 16), LINE))
	t.set_type_variation("CardPanel", "PanelContainer")
	t.set_stylebox("panel", "CardPanel", box(CARD, 8, Vector4(12, 8, 12, 8), LINE))
	t.set_type_variation("ToastPanel", "PanelContainer")
	t.set_stylebox("panel", "ToastPanel", box(Color(0.05, 0.055, 0.065, 0.92), 20, Vector4(18, 8, 18, 8), ACCENT * Color(1, 1, 1, 0.6)))
	t.set_type_variation("KeyCap", "PanelContainer")
	t.set_stylebox("panel", "KeyCap", box(Color(1, 1, 1, 0.10), 4, Vector4(6, 1, 6, 2), Color(1, 1, 1, 0.18)))

	# The pop-out panels (UiWindow): a frame with no padding of its own (the title bar and body pad themselves), and
	# the panels put inside one lose their own background.
	t.set_type_variation("WindowPanel", "PanelContainer")
	t.set_stylebox("panel", "WindowPanel", box(PANEL, 8, Vector4(0, 0, 0, 0), Color(1, 1, 1, 0.12)))
	t.set_type_variation("FlatPanel", "PanelContainer")
	t.set_stylebox("panel", "FlatPanel", StyleBoxEmpty.new())
	t.set_type_variation("WindowTitle", "Label")
	t.set_font_size("font_size", "WindowTitle", 13)
	t.set_color("font_color", "WindowTitle", ACCENT.lightened(0.15))
	t.set_type_variation("WindowBarButton", "Button")
	t.set_font_size("font_size", "WindowBarButton", 13)
	t.set_stylebox("normal", "WindowBarButton", box(Color(0, 0, 0, 0), 4, Vector4(4, 0, 4, 0)))
	t.set_stylebox("hover", "WindowBarButton", box(Color(1, 1, 1, 0.12), 4, Vector4(4, 0, 4, 0)))
	t.set_stylebox("pressed", "WindowBarButton", box(Color(1, 1, 1, 0.05), 4, Vector4(4, 0, 4, 0)))
	t.set_color("font_color", "WindowBarButton", DIM)
	t.set_color("font_hover_color", "WindowBarButton", Color.WHITE)

	# The menu bar along the top and the menus that drop from it (GameMenuBar).
	t.set_type_variation("MenuBarPanel", "PanelContainer")
	t.set_stylebox("panel", "MenuBarPanel", box(Color(0.04, 0.045, 0.05, 0.9), 0, Vector4(8, 3, 8, 3), Color(0, 0, 0, 0)))
	t.set_type_variation("DropPanel", "PanelContainer")
	t.set_stylebox("panel", "DropPanel", box(Color(0.06, 0.065, 0.075, 0.98), 6, Vector4(4, 4, 4, 4), Color(1, 1, 1, 0.14)))
	t.set_type_variation("MenuTitle", "Button")
	t.set_font_size("font_size", "MenuTitle", 14)
	t.set_stylebox("normal", "MenuTitle", box(Color(0, 0, 0, 0), 4, Vector4(10, 4, 10, 4)))
	t.set_stylebox("hover", "MenuTitle", box(Color(1, 1, 1, 0.10), 4, Vector4(10, 4, 10, 4)))
	t.set_stylebox("pressed", "MenuTitle", box(ACCENT * Color(1, 1, 1, 0.28), 4, Vector4(10, 4, 10, 4)))
	t.set_stylebox("hover_pressed", "MenuTitle", box(ACCENT * Color(1, 1, 1, 0.34), 4, Vector4(10, 4, 10, 4)))
	t.set_type_variation("MenuRow", "Button")
	t.set_stylebox("normal", "MenuRow", box(Color(0, 0, 0, 0), 4, Vector4(6, 3, 8, 3)))
	t.set_stylebox("hover", "MenuRow", box(ACCENT * Color(1, 1, 1, 0.22), 4, Vector4(6, 3, 8, 3)))
	t.set_stylebox("pressed", "MenuRow", box(ACCENT * Color(1, 1, 1, 0.32), 4, Vector4(6, 3, 8, 3)))
	t.set_stylebox("disabled", "MenuRow", box(Color(0, 0, 0, 0), 4, Vector4(6, 3, 8, 3)))
	t.set_type_variation("MenuSection", "Label")
	t.set_font_size("font_size", "MenuSection", 11)
	t.set_color("font_color", "MenuSection", ACCENT * Color(1, 1, 1, 0.85))

	# Type.
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.55))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_type_variation("TitleLabel", "Label")
	t.set_font_size("font_size", "TitleLabel", 48)
	t.set_color("font_color", "TitleLabel", TEXT)
	t.set_type_variation("HeaderLabel", "Label")
	t.set_font_size("font_size", "HeaderLabel", 13)
	t.set_color("font_color", "HeaderLabel", ACCENT)
	t.set_type_variation("DimLabel", "Label")
	t.set_font_size("font_size", "DimLabel", 13)
	t.set_color("font_color", "DimLabel", DIM)

	# Buttons, and the controls that look like them (option buttons, the arrows of a spin box).
	for type in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", type, box(CONTROL))
		t.set_stylebox("hover", type, box(HOVER, RADIUS, Vector4(10, 6, 10, 6), ACCENT * Color(1, 1, 1, 0.55)))
		t.set_stylebox("pressed", type, box(PRESSED, RADIUS, Vector4(10, 6, 10, 6), ACCENT))
		t.set_stylebox("hover_pressed", type, box(PRESSED, RADIUS, Vector4(10, 6, 10, 6), ACCENT))
		t.set_stylebox("disabled", type, box(Color(0.12, 0.12, 0.13, 0.6)))
		t.set_stylebox("focus", type, box(Color(0, 0, 0, 0), RADIUS, Vector4(10, 6, 10, 6), ACCENT * Color(1, 1, 1, 0.8)))
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, ACCENT.lightened(0.25))
		t.set_color("font_hover_pressed_color", type, ACCENT.lightened(0.35))
		t.set_color("font_focus_color", type, TEXT)
		t.set_color("font_disabled_color", type, Color(0.5, 0.52, 0.55))
	t.set_type_variation("AccentButton", "Button")
	t.set_stylebox("normal", "AccentButton", box(ACCENT.darkened(0.15), RADIUS, Vector4(16, 8, 16, 8)))
	t.set_stylebox("hover", "AccentButton", box(ACCENT, RADIUS, Vector4(16, 8, 16, 8)))
	t.set_stylebox("pressed", "AccentButton", box(ACCENT.darkened(0.35), RADIUS, Vector4(16, 8, 16, 8)))
	t.set_stylebox("disabled", "AccentButton", box(Color(0.2, 0.3, 0.31, 0.6), RADIUS, Vector4(16, 8, 16, 8)))
	t.set_stylebox("focus", "AccentButton", box(Color(0, 0, 0, 0), RADIUS, Vector4(16, 8, 16, 8), Color(1, 1, 1, 0.7)))
	t.set_color("font_color", "AccentButton", Color(0.03, 0.06, 0.07))
	t.set_color("font_hover_color", "AccentButton", Color(0.0, 0.03, 0.04))
	t.set_color("font_pressed_color", "AccentButton", Color(0.9, 1, 1))
	t.set_color("font_focus_color", "AccentButton", Color(0.03, 0.06, 0.07))
	t.set_color("font_disabled_color", "AccentButton", Color(0.55, 0.62, 0.63))
	t.set_type_variation("SmallButton", "Button")
	t.set_font_size("font_size", "SmallButton", 13)
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var s: StyleBoxFlat = t.get_stylebox(st, "Button").duplicate()
		s.content_margin_left = 8
		s.content_margin_right = 8
		s.content_margin_top = 3
		s.content_margin_bottom = 3
		t.set_stylebox(st, "SmallButton", s)

	# Text fields (and the field inside a spin box).
	t.set_stylebox("normal", "LineEdit", box(Color(0.03, 0.035, 0.04, 0.9), RADIUS, Vector4(8, 5, 8, 5), Color(1, 1, 1, 0.12)))
	t.set_stylebox("focus", "LineEdit", box(Color(0, 0, 0, 0), RADIUS, Vector4(8, 5, 8, 5), ACCENT))
	t.set_stylebox("read_only", "LineEdit", box(Color(0.03, 0.035, 0.04, 0.6), RADIUS, Vector4(8, 5, 8, 5)))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(0.5, 0.53, 0.56))
	t.set_color("caret_color", "LineEdit", ACCENT)
	t.set_color("selection_color", "LineEdit", ACCENT * Color(1, 1, 1, 0.35))

	# Pop-up lists (the charge kind picker) and tooltips.
	t.set_stylebox("panel", "PopupMenu", box(Color(0.07, 0.075, 0.085, 0.98), RADIUS, Vector4(4, 4, 4, 4), LINE))
	t.set_stylebox("hover", "PopupMenu", box(ACCENT * Color(1, 1, 1, 0.25), 4))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.05, 0.055, 0.065, 0.96), 4, Vector4(8, 4, 8, 4), LINE))
	t.set_color("font_color", "TooltipLabel", TEXT)

	# Thin dividers between sections.
	var line := StyleBoxLine.new()
	line.color = LINE * Color(1, 1, 1, 1.6)
	line.thickness = 1
	t.set_stylebox("separator", "HSeparator", line)
	t.set_constant("separation", "HSeparator", 10)

	t.set_constant("separation", "VBoxContainer", 6)
	t.set_constant("separation", "HBoxContainer", 6)
	t.set_constant("h_separation", "GridContainer", 8)
	t.set_constant("v_separation", "GridContainer", 5)
	return t


## A label in one of the theme's styles.
static func label(text: String, variation := "") -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	return l


## A button in one of the theme's styles; `on_press` runs when it is pressed.
static func button(text: String, on_press: Callable, variation := "") -> Button:
	var b := Button.new()
	b.text = text
	if variation != "":
		b.theme_type_variation = variation
	b.pressed.connect(on_press)
	return b
