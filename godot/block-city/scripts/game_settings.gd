class_name GameSettings
extends RefCounted
## The player's settings, from the Settings panel: the quality preset, and on top of it any graphics setting the
## player chose for themselves (anti-aliasing, shadows, screen-space effects, bounced light, haze, glow, particles,
## render scale and upscaler), the display (vsync, frame cap, window mode, interface size) and the camera (field of
## view, mouse speed, flying speed). Kept in user://settings.cfg, under [graphics], [display] and [camera], so the
## game opens next time as it was left.
##
## A graphics setting left at "preset" follows the quality preset (Quality.PRESETS); picking a preset puts every one
## back to "preset". Bounced light and haze left at "preset" follow Extra graphics (G).
##
## The headless modes (--capture, --bench) never read these: their pictures and timings stay comparable.

signal changed(key: String)

const FILE := "user://settings.cfg"
static var file := FILE          # "" keeps nothing (the checks run with it off)

## key -> [section, default, [value, label] choices (empty for a number)]
const KEYS := {
	"preset": ["graphics", "high", [["low", "Low"], ["medium", "Medium"], ["high", "High"]]],
	"msaa": ["graphics", "preset", [["preset", "Preset"], ["off", "Off"], ["2x", "2×"], ["4x", "4×"], ["8x", "8×"]]],
	"screen_aa": ["graphics", "preset", [["preset", "Preset"], ["off", "Off"], ["fxaa", "FXAA"], ["smaa", "SMAA"]]],
	"taa": ["graphics", "preset", [["preset", "Preset"], ["on", "On"], ["off", "Off"]]],
	"fsr2_aa": ["graphics", "off", [["off", "Off"], ["on", "On"]]],
	"shadows": ["graphics", "preset", [["preset", "Preset"], ["2048", "Low (2048)"], ["4096", "Medium (4096)"], ["8192", "High (8192)"]]],
	"ssao": ["graphics", "preset", [["preset", "Preset"], ["on", "On"], ["off", "Off"]]],
	"ssil": ["graphics", "preset", [["preset", "Preset"], ["on", "On"], ["off", "Off"]]],
	"ssr": ["graphics", "preset", [["preset", "Preset"], ["on", "On"], ["off", "Off"]]],
	"bounce": ["graphics", "preset", [["preset", "With extra graphics"], ["on", "On"], ["off", "Off"]]],
	"haze": ["graphics", "preset", [["preset", "With extra graphics"], ["on", "On"], ["off", "Off"]]],
	"glow": ["graphics", "preset", [["preset", "Preset"], ["off", "Off"], ["soft", "Soft"], ["strong", "Strong"]]],
	"particles": ["graphics", "preset", [["preset", "Preset"], ["2000", "2,000"], ["5000", "5,000"], ["8000", "8,000"], ["12000", "12,000"]]],
	"render_scale": ["graphics", "1.0", [["1.0", "100%"], ["0.85", "85%"], ["0.77", "77%"], ["0.67", "67%"], ["0.5", "50%"]]],
	"upscaler": ["graphics", "fsr2", [["bilinear", "Bilinear"], ["fsr", "FSR 1"], ["fsr2", "FSR 2"]]],
	"vsync": ["display", "on", [["on", "On"], ["adaptive", "Adaptive"], ["off", "Off"]]],
	"max_fps": ["display", "0", [["0", "No cap"], ["30", "30"], ["60", "60"], ["120", "120"], ["144", "144"], ["240", "240"]]],
	"window": ["display", "windowed", [["windowed", "Windowed"], ["fullscreen", "Fullscreen"], ["exclusive", "Exclusive fullscreen"]]],
	"ui_scale": ["display", "1.0", [["0.85", "Small"], ["1.0", "Normal"], ["1.15", "Large"], ["1.3", "Larger"], ["1.5", "Largest"]]],
	"show_fps": ["display", true, []],
	"fov": ["camera", 55.0, []],
	"look": ["camera", 1.0, []],
	"fly": ["camera", 9.0, []],
}
## The graphics settings a preset puts back to "preset".
const FOLLOW_PRESET := ["msaa", "screen_aa", "taa", "shadows", "ssao", "ssil", "ssr", "bounce", "haze", "glow", "particles"]

var values := {}


func _init() -> void:
	for k in KEYS:
		values[k] = KEYS[k][1]


func get_value(k: String) -> Variant:
	return values.get(k, KEYS[k][1] if KEYS.has(k) else null)


## Changes one setting and saves it. Picking a preset puts the graphics settings back to following it.
func set_value(k: String, v: Variant) -> void:
	if not KEYS.has(k):
		return
	values[k] = v
	if k == "preset":
		for f in FOLLOW_PRESET:
			values[f] = "preset"
	save()
	changed.emit(k)


## Puts every setting back to how the game first came.
func reset() -> void:
	for k in KEYS:
		values[k] = KEYS[k][1]
	save()
	changed.emit("")


static func choices(k: String) -> Array:
	return KEYS[k][2]


func load_file() -> void:
	if file == "":
		return
	var c := ConfigFile.new()
	if c.load(file) != OK:
		return
	for k in KEYS:
		var v: Variant = c.get_value(KEYS[k][0], k, values[k])
		# A value that is no longer one of the choices (an older file) keeps the default.
		var ch: Array = KEYS[k][2]
		if ch.is_empty() or ch.any(func(p): return p[0] == v):
			values[k] = v


func save() -> void:
	if file == "":
		return
	# The file holds other settings too (the structural check): read it first and change only these keys.
	var c := ConfigFile.new()
	c.load(file)
	for k in values:
		c.set_value(KEYS[k][0], k, values[k])
	c.save(file)


## Puts every setting into effect on the running game (main.gd), on top of the quality preset main already set.
func apply(main: Node) -> void:
	var vp: Viewport = main.get_viewport()
	var q: Dictionary = Quality.PRESETS[main.preset]
	var env: Environment = main.world.env
	vp.msaa_3d = {"off": Viewport.MSAA_DISABLED, "2x": Viewport.MSAA_2X, "4x": Viewport.MSAA_4X,
		"8x": Viewport.MSAA_8X}.get(get_value("msaa"), q.msaa)
	vp.screen_space_aa = {"off": Viewport.SCREEN_SPACE_AA_DISABLED, "fxaa": Viewport.SCREEN_SPACE_AA_FXAA,
		"smaa": Viewport.SCREEN_SPACE_AA_SMAA}.get(get_value("screen_aa"), q.screen_aa)
	vp.use_taa = _on("taa", q.taa)
	var shadow: int = q.shadow_size if get_value("shadows") == "preset" else int(get_value("shadows"))
	RenderingServer.directional_shadow_atlas_set_size(shadow, true)
	env.ssao_enabled = _on("ssao", q.ssao)
	env.ssil_enabled = _on("ssil", q.ssil)
	env.ssr_enabled = _on("ssr", q.ssr)
	if get_value("bounce") != "preset":
		env.sdfgi_enabled = get_value("bounce") == "on"
		if env.sdfgi_enabled:
			env.sdfgi_min_cell_size = q.sdfgi_cell
	if get_value("haze") != "preset":
		env.volumetric_fog_enabled = get_value("haze") == "on"
	env.glow_intensity = {"off": 0.0, "soft": 0.08, "strong": 0.25}.get(get_value("glow"), q.glow)
	env.glow_enabled = env.glow_intensity > 0.0
	main.fx.set_budget(q.particles if get_value("particles") == "preset" else int(get_value("particles")))
	var scale := float(get_value("render_scale"))
	vp.scaling_3d_scale = scale
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if scale >= 0.999 else {
		"bilinear": Viewport.SCALING_3D_MODE_BILINEAR, "fsr": Viewport.SCALING_3D_MODE_FSR,
		"fsr2": Viewport.SCALING_3D_MODE_FSR2}.get(get_value("upscaler"), Viewport.SCALING_3D_MODE_FSR2)
	if get_value("fsr2_aa") == "on":
		# FSR 2 anti-aliasing: FSR 2 runs even at full resolution (and whatever the upscaler row says), building each
		# picture from several frames, which smooths edges and stops fine detail (cracks, the stones in the road,
		# window frames) shimmering as the camera moves. It does its own temporal anti-aliasing, so multisampling and
		# Godot's own TAA under it would only cost time: both are turned off while it is on.
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.use_taa = false
	Engine.max_fps = int(get_value("max_fps"))
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode({"on": DisplayServer.VSYNC_ENABLED, "off": DisplayServer.VSYNC_DISABLED,
			"adaptive": DisplayServer.VSYNC_ADAPTIVE}.get(get_value("vsync"), DisplayServer.VSYNC_ENABLED))
		var mode: int = {"fullscreen": DisplayServer.WINDOW_MODE_FULLSCREEN,
			"exclusive": DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN}.get(get_value("window"), DisplayServer.WINDOW_MODE_WINDOWED)
		if DisplayServer.window_get_mode() != mode and not (mode == DisplayServer.WINDOW_MODE_WINDOWED and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MAXIMIZED):
			DisplayServer.window_set_mode(mode)
	main.get_tree().root.content_scale_factor = float(get_value("ui_scale"))
	main.cam.fov = float(get_value("fov"))
	main.look_speed = float(get_value("look"))
	main.fly_speed = float(get_value("fly"))


func _on(k: String, preset_value: bool) -> bool:
	var v: Variant = get_value(k)
	return preset_value if v == "preset" else v == "on"
