extends Node3D
## Block City: Lathe's demolition stress test, in Godot 4. A city block late on a hazy afternoon, every building made of
## pieces that Jolt physics can knock down.
##
## The game opens on the main menu (scripts/ui/: play the classic block, a new random map, or choose one by its seed).
##
## Controls: everything below has a button on the HUD's toolbar, so the game plays with the mouse alone; the keys are
## shortcuts. Hold the right mouse button and use WASD (Q/E down/up, Shift faster) to fly; a left click does what the
## click tool in use does: Place puts a charge where the cross-hair points, Remove takes away the charge clicked (or
## the nearest one to the spot), Pick picks the charge clicked and opens the sequence with it (Ctrl+click always
## removes, Shift+click always picks, adding to the picked ones). Every charge shows its group's colour and its number
## in the firing order on a badge over it. I opens the inventory (everything that can be placed: pick what
## a click places); Tab opens the charge panel (kind, group, each group's delay and how far apart its charges go off);
## L opens the demolition sequence (every charge on a time axis: group, reorder, time and preview them); B fires; T plays it in slow motion; R builds the block again; G turns the settings beyond the web version
## (bounced light and volumetric dust) on and off; F2 cycles the quality preset; F1 hides the menus and panels; Esc
## pauses (resume, rebuild, change map, main menu, quit). Every one of these, and every setting, is also in the menu
## bar along the top (scripts/ui/menu_bar.gd), and the panels can be moved, folded and closed (scripts/ui/ui_window.gd).
##
## Maps: the classic block, or a map made from a seed (Generator): 1 to 3 buildings of their own, the same every time
## for that seed. The map picker (main menu, or Change map in the pause menu) shows what a seed makes before building
## it; N makes a new map, M goes back to the classic block. From the command line: -- --seed <n>.
##
## The headless modes (--capture, --bench) skip the menus and hide the UI, and run exactly as they always have.
##
## Screenshots without a window: godot --path godot/block-city -- --capture <folder> [--shot hotel|street|close|orbit] [--classic] [--seed <n>] [--topple] [--cut <n>]
## [--frame | --classic-check] [--overlay <mode>]
## [--kind <charge kind>] [--short]. --kind makes the scripted demolition's charges that kind; --short saves three frames
## (before, 0.6 s and 2.5 s after firing; a weakener also 7 s) instead of six, for a quick look at one kind.
## On a slow or software renderer add --fixed-fps 60 before the "--": each picture's name is then the true time after the
## blast (blast-06s = 0.6 s), and the dust ages at the same rate as the physics. Without it each slow frame moves the
## particles on by seconds while the physics moves at most two steps, so the dust in the pictures is too old and thin.
## Add --topple to the scripted hotel shot to cut it from one side and watch it go over. --overlay <mode> draws one of
## the overlays (Overlays.MODES: members shows the frame, stress, load paths and the rest what the check sees).


var world: World
var pieces: PieceWorld
var fx: Fx
var decals: Decals              # stains, covers and markings on the street, grime and cracks on the walls (scripts/decals.gd)
var dressing: Dressing          # window frames, sills, roof plant, shop fronts, kerbs and weeds (scripts/dressing.gd)
var fragments: Fragments
var debris: InteriorDebris
var overlays: Overlays          # stress, load, load paths and the rest drawn over the block (scripts/overlays.gd)
var loads: OuterLoads           # ground shock, soil under the footings, what heat does to strength (scripts/loads.gd)
var fire: Fire                  # what burns, how fire spreads and burns out, its heat, flames and fireballs (scripts/fire.gd)
var soil: Soil                  # the ground's layers under the block: piles, pile groups, basement walls (scripts/soil.gd)
var cutaway := false            # K: the street lifted off to show the ground and the foundations
var cutaway_arg := false        # --cutaway: with --capture, the pictures show the ground cutaway
var cables: Cables
var wiring: Wiring
var cam: Camera3D
var grade: ColorRect
var ui: GameUi               # the HUD, the charge panel and the menus (scripts/ui/)
var rig: Charges             # the charges placed in the sandbox, their groups and timing
var panel: ChargePanel
var bench_charges: Array = []
var detail := 1
var beyond := true
var preset := "high"            # quality preset (see Quality), recorded with every bench run; High until presets get their turn
var preset_arg := ""            # --preset: the preset the command line asked for (over the player's own choice)
var preset_changed := false     # the preset was changed after the charges went off: the run can't be compared
var yaw := 0.0
var pitch := 0.0
const LOOK_SENSITIVITY := 0.0015
var look_speed := 1.0           # the player's mouse speed (Settings, Camera), times LOOK_SENSITIVITY
var fly_speed := 9.0            # metres a second flying with WASD (Shift: a little over three times that)
const LOOK_PITCH_LIMIT := 1.3
var capture_dir := ""
var shot := "hotel"
var capture_kind := ""          # --kind: the charge kind the scripted demolitions use in a capture
var short_capture := false      # --short: three frames instead of six
var fx_capture := false         # --fx: the moments of a collapse that show its dust, debris and fire
var capture_overlay := ""       # --overlay <mode>: draw that overlay (Overlays.MODES) in a capture, e.g. members
var seed := 0                # 0: the classic block; any other: a map made from it (Generator)
var map := {}                # the map in use (Generator.classic or Generator.map)
var untouched := true        # nothing has gone off on this map since it was built
var frame := 0
var detonated_at := -1
var schedule := {}           # frame -> file name
var still := false           # --still: with --capture, only the frame before anything is set off
var capture_at := PackedFloat32Array()   # --at 0.6,3,6: with --capture, the frames saved (seconds after the charges go off)
var whole_breaks := false    # --whole-breaks: pieces break up whole, as before local breaks (for comparing renders and timings)
var bench := false           # --bench: the whole block brought down at once, timed, no window needed
var only_kind := ""          # --kind: a map of just one building of this kind (generator.gd), for renders and timings
var bench_log: Array = []    # per frame: [seconds since the blast, frame ms, physics ms, awake pieces, awake chunks]
var bench_last := 0
var bench_t0 := 0
var bench_phys0 := 0
var bench_settled := -1.0
var fire_capture := false    # --fire: with --capture, an office floor of the glass tower is set alight instead of charges
var bench_parts: Array = []  # per frame: Perf.take(), milliseconds per system
var bench_bodies: Array = [] # per frame: bodies Jolt is moving
var frame_arg := ""          # --frame / --classic-check: which structural check to use (see PieceWorld.check_kind)
var gpu_log := 0             # --gpu-log <frames>: with --capture, draw every frame and log what drawing each one cost
var gpu_rows: Array = []
var live_arg := ""           # --live / --no-live: buildings as live structures in the physics (PieceWorld.live_mode)
var overlay_arg := ""        # --overlay <mode>: with --capture, the pictures show that overlay (Overlays.MODES)
const SETTINGS := "user://settings.cfg"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		match args[i]:
			"--capture": capture_dir = args[i + 1]
			"--shot": shot = args[i + 1]
			"--classic": beyond = false
			"--detail": detail = int(args[i + 1])
			"--seed": seed = int(args[i + 1])
			"--kind": only_kind = args[i + 1]
			"--bench": bench = true
			"--kind": capture_kind = args[i + 1]
			"--short": short_capture = true
			"--fx":
				# The same collapse at the moments the dust, debris and fire tell most (only the saved frames drawn).
				short_capture = true
				fx_capture = true
			"--gpu-log": gpu_log = int(args[i + 1])
			"--still": still = true
			"--at":
				for v in args[i + 1].split(","):
					capture_at.append(float(v))
			"--whole-breaks": whole_breaks = true
			"--fire": fire_capture = true
			"--cutaway": cutaway_arg = true
			"--overlay":
				# Two branches each added this option for captures (set on frame 2, and at start-up); a match takes
				# only its first arm, so one arm sets both.
				capture_overlay = args[i + 1]
				overlay_arg = args[i + 1]
			"--preset":
				if Quality.valid(args[i + 1]):
					preset = args[i + 1]
					preset_arg = preset
			"--frame": frame_arg = "frame"
			"--classic-check": frame_arg = "classic"
			"--live": live_arg = "on"
			"--no-live": live_arg = "off"
	# The structural check: the player's own choice (kept in user://settings.cfg), or what the command line says. The
	# headless modes keep to the classic check unless asked, so their runs compare like for like.
	if frame_arg != "":
		PieceWorld.check_kind = frame_arg
	elif capture_dir == "" and not bench and OS.get_environment("BLOCK_CITY_CHECK") == "":
		PieceWorld.check_kind = _load_setting("structure", "check", PieceWorld.check_kind)
	# Live structures: the same, the player's choice unless the command line or BLOCK_CITY_LIVE says.
	if live_arg != "":
		PieceWorld.live_mode = live_arg == "on"
	elif capture_dir == "" and not bench and OS.get_environment("BLOCK_CITY_LIVE") == "":
		PieceWorld.live_mode = _load_setting("structure", "live", PieceWorld.live_mode)
	if only_kind != "" and seed == 0:
		seed = 1
	world = World.new()
	add_child(world)
	fx = Fx.new()
	add_child(fx)
	fx.setup(world)
	fragments = Fragments.new()
	add_child(fragments)
	fragments.setup(world)
	fragments.flung.connect(fx.streak)
	fragments.crumbled.connect(fx.grit_burst)
	debris = InteriorDebris.new()
	add_child(debris)
	debris.setup(world)
	fx.frags = fragments
	decals = Decals.new()
	add_child(decals)
	dressing = Dressing.new()
	add_child(dressing)
	dressing.verges(World.VERGES, world.tree_spots.map(func(t): return Vector2(t[0].x, t[0].z)))
	rig = Charges.new()
	add_child(rig)
	overlays = Overlays.new()
	add_child(overlays)
	loads = OuterLoads.new()
	add_child(loads)
	loads.fx = fx
	fire = Fire.new()
	add_child(fire)
	fire.fx = fx
	fire.loads = loads
	fire.setup(fx.billow_tex)
	# The fire owns the heat; OuterLoads takes it from there and works out what it does to steel, timber, glass and
	# concrete (and runs no fire of its own).
	loads.heat_from = fire.heat_map
	loads.char_from = fire.char_map
	loads.rumble.connect(func(at, v): _rumble(at, v))
	soil = Soil.new()
	add_child(soil)
	soil.fx = fx
	# The pile caps are Soil's own (their piles give, not the soil under them); footings keep OuterLoads' design rule.
	loads.capacity_from = soil.capacity_for
	build()
	cam = Camera3D.new()
	cam.fov = 55
	cam.near = 0.3
	cam.far = 900
	add_child(cam)
	loads.cam = cam
	_make_overlay()
	set_beyond(beyond)
	set_preset(preset, false)
	place_camera(shot)
	if overlay_arg != "":
		overlays.set_mode(overlay_arg)
	if cutaway_arg:
		set_cutaway(true)
	if capture_dir != "":
		DirAccess.make_dir_recursive_absolute(capture_dir)
		Engine.max_fps = 0
		# A software-drawn capture runs at a frame every few seconds; without this the effects would think the game
		# was struggling and drop most of their dust, and the pictures would show far less than a player sees.
		fx.steady = true
		schedule = {40: "before", 40 + 36: "blast-06s", 40 + 72: "collapse-12s", 40 + 150: "collapse-25s", 40 + 300: "settled-5s", 40 + 540: "settled-9s"}
		if still:
			# Just the scene as built, as soon as the light has settled (a few frames for the bounced light and the
			# haze), with nothing set off: quick to render without a graphics card.
			schedule = {12: "before"}
		elif fire_capture:
			# A fire runs six times faster than in play here, so 8 s of pictures are 48 minutes of fire.
			schedule = {40: "before", 40 + 120: "fire-12min", 40 + 300: "fire-30min", 40 + 480: "fire-48min"}
		elif fx_capture:
			schedule = {40: "before", 40 + 15: "blast-025s", 40 + 36: "blast-06s", 40 + 90: "collapse-15s", 40 + 180: "collapse-3s", 40 + 480: "collapse-8s", 40 + 960: "settled-16s"}
		elif short_capture or gpu_log > 0:
			schedule = {40: "before", 40 + 36: "blast-06s", 40 + 150: "collapse-25s"}
			if Charges.mode_of(capture_kind) == "weaken":
				schedule[40 + 420] = "late-7s"   # a weakener only gives way after a few seconds
		if not still and not capture_at.is_empty():
			# Chosen moments (a topple takes several seconds to reach what it falls on).
			schedule = {40: "before"}
			for sec in capture_at:
				schedule[42 + int(round(sec * 60.0))] = "t%04.1fs" % sec
	if capture_dir != "" or bench:
		# No menus and no HUD without a player: the screenshots and timings stay as they were.
		ui.visible = false
	else:
		ui.show_menu()


func build() -> void:
	# What was there goes now, not at the end of the frame: taken out of the tree at once, the old block frees its bodies
	# (waiting for any structural check still running on another core, whose result is dropped) and runs no more steps,
	# so nothing it does after this lands on the new map, and its rubble never shares a physics step with it.
	for old in [pieces, cables, wiring]:
		if old != null and is_instance_valid(old):
			if old.get_parent() == self:
				remove_child(old)
			old.queue_free()
	if rig:
		rig.clear()
	if fragments:
		fragments.clear()
	pieces = PieceWorld.new()
	add_child(pieces)
	untouched = true
	if debris:
		debris.clear()
	if only_kind != "":
		map = Generator.map(seed, detail, [only_kind])
	else:
		map = Generator.map(seed, detail) if seed != 0 else Generator.classic(detail)
	pieces.build(world, map.structures)
	if overlays:
		overlays.set_world(pieces)
	if soil:
		soil.set_world(pieces, str(map.get("ground", Ground.CLASSIC)))
	if loads:
		loads.set_world(pieces)
	if fire:
		fire.set_world(pieces)
		pieces.ignited.connect(func(i): fire.ignite(i, 0.2))
	world.pave(map.lots, map.pits)
	if cutaway and world.pavement:
		world.pavement.visible = false
	world.place_probes(map.structures, map.focus.at)
	world.dig(map.pits)
	world.furnish(map.structures, map.pits, map.power.get("poles", Buildings.POLES))
	if decals:
		decals.place(map, pieces, seed * 31 + (only_kind.hash() & 0xffff))
		pieces.piece_freed.connect(decals.unbind)
		pieces.piece_destroyed.connect(func(i, _pos, _size, _mat, _vel, _debris): decals.unbind(i))
		pieces.landed.connect(decals.landing)
	if dressing:
		dressing.place(map, pieces, seed)
	pieces.threaded = capture_dir == ""
	pieces.piece_destroyed.connect(func(_i, pos, size, mat, vel, debris):
		fx.burst(pos, size, mat, vel, debris)
		fragments.smash(pos, size, mat, vel, debris))
	pieces.thudded.connect(fx.thud)
	pieces.weakening_tick.connect(fx.crack)
	pieces.interior_broken.connect(func(_i, xf, size, mat, color, vel): debris.smash(xf, size, mat, color, vel))
	pieces.support_gone.connect(func(boxes):
		fragments.wake_boxes(boxes)
		debris.wake_boxes(boxes))
	pieces.piece_freed.connect(func(i):
		var q: Structure.Piece = pieces.pieces[i]
		fx.break_face(q.pos, q.size, q.mat))
	pieces.hinge_torn.connect(func(pos): fx.impact(pos, "concrete", 3.0))
	# A piece pushed past its limit cracks and sheds a little dust before it gives.
	pieces.straining.connect(func(pos, mat): fx.crack(pos, mat))
	pieces.landed.connect(func(pos, mass, speed):
		fx.landing(pos, mass, speed)
		_shake(pos, mass * speed))
	pieces.shedding.connect(func(pos, mat, vel): fx.trail(pos, mat, vel))
	fragments.pw = pieces
	fragments.local_breaks = not whole_breaks
	pieces.crush_locally = fragments.local_breaks
	fx.pw = pieces
	fx.reset_hydrants()
	world.refresh_reflections()
	cables = Cables.new()
	add_child(cables)
	cables.fire = fire
	cables.build(pieces, map.power)
	wiring = Wiring.new()
	add_child(wiring)
	wiring.build(pieces, cables)
	pieces.steel_hit.connect(func(pos, vel): cables.grind(pos, clampi(int(vel.length() * 2.0), 6, 24), vel))


## The ground shakes under a heavy landing or a blast: the camera trembles, more the nearer and heavier it is, and
## settles in about a second.
var shake := 0.0
var _shake_offset := Vector3.ZERO

func _shake(at: Vector3, impulse: float) -> void:
	if cam == null:
		return
	var d := maxf(cam.global_position.distance_to(at), 4.0)
	shake = minf(shake + impulse / (d * d) * 0.06, 0.35)


## The ground's shaking reaching the camera (OuterLoads): a heavy landing far off arrives a moment later as a low
## rumble, felt more the harder the ground shakes where the camera stands.
func _rumble(_at: Vector3, ppv: float) -> void:
	if ppv > OuterLoads.SHOCK_FLOOR * 0.5:
		shake = minf(shake + ppv * 0.0006, 0.35)


func _apply_shake(dt: float) -> void:
	cam.position -= _shake_offset
	if shake <= 0.001:
		_shake_offset = Vector3.ZERO
		return
	var t := Time.get_ticks_msec() / 1000.0
	_shake_offset = Vector3(sin(t * 47.0) + sin(t * 23.0) * 0.5, sin(t * 53.0 + 1.0) * 0.8, cos(t * 41.0)) * shake * 0.12
	cam.position += _shake_offset
	shake *= exp(-dt * 3.5)


func set_beyond(on: bool) -> void:
	beyond = on
	world.set_beyond(on)
	fx.volumes = on
	if ui:
		ui.hud.set_toggle("graphics", on)
	_apply_settings()


## The player's own settings (Settings panel), on top of the preset and extra graphics. Not in the headless modes,
## whose pictures and timings stay as they were.
func _apply_settings() -> void:
	if ui == null or capture_dir != "" or bench:
		return
	ui.settings.apply(self)
	fx.volumes = world.env.volumetric_fog_enabled


func _on_setting(key: String) -> void:
	if key == "preset" or key == "":
		set_preset(str(ui.settings.get_value("preset")))
	else:
		_apply_settings()


## The game's own actions, the same whether a key or a toolbar button asked for them (see Hud.HINTS).
func do_action(id: String) -> void:
	match id:
		"fire": detonate()
		"rebuild": rebuild()
		"new_map": load_seed(randi_range(1, 999999))
		"classic": load_seed(0)
		"graphics":
			# Extra graphics takes back bounced light and haze set on their own in Settings.
			ui.settings.values.bounce = "preset"
			ui.settings.values.haze = "preset"
			ui.settings.save()
			ui.settings_panel.refresh()
			set_beyond(not beyond)
			ui.hud.toast("Extra graphics on" if beyond else "Extra graphics off")
		"quality": ui.settings.set_value("preset", Quality.next(preset))
		_ when id.begins_with("preset:"):
			if Quality.valid(id.trim_prefix("preset:")):
				ui.settings.set_value("preset", id.trim_prefix("preset:"))
		_ when id.begins_with("camera:"):
			place_camera(id.trim_prefix("camera:"))
		_ when id.begins_with("speed:"):
			Engine.time_scale = clampf(float(id.trim_prefix("speed:")), 0.05, 1.0)
			ui.hud.set_toggle("slow", Engine.time_scale < 1.0)
			ui.hud.toast("Full speed" if Engine.time_scale >= 1.0 else "Speed: %d%%" % roundi(Engine.time_scale * 100.0))
		_ when id.begins_with("live_mode:"):
			if (id == "live_mode:live") != PieceWorld.live_mode:
				do_action("live")
		_ when id.begins_with("check_kind:"):
			if id.trim_prefix("check_kind:") != PieceWorld.check_kind:
				do_action("check")
		"overlay", "overlay_back": show_overlay(overlays.cycle(id == "overlay_back"))
		_ when id.begins_with("overlay:"):
			overlays.set_mode(id.trim_prefix("overlay:"))
			show_overlay(overlays.mode)
		"check":
			# The structural check: the real frame analysis or the classic quick one, switched on the block as it
			# stands so the same cut can be compared under both.
			if PieceWorld.check_kind != "frame" and not FrameSolver.available():
				ui.hud.toast("The frame check isn't available in this build")
				return
			var now: String = pieces.set_check_kind("classic" if PieceWorld.check_kind == "frame" else "frame")
			_save_setting("structure", "check", now)
			ui.hud.set_toggle("check", now == "frame")
			ui.hud.toast("Structure: frame analysis" if now == "frame" else "Structure: classic check")
		"cutaway":
			set_cutaway(not cutaway)
			if ui:
				ui.hud.toast(("Ground cutaway: " + Ground.label(soil.site)) if cutaway else "Ground cutaway off")
		"live":
			# Live structures: every building one physical structure in Jolt the whole time (LiveFrame), or standing
			# still until the structural check lets go. The block is built again either way, as the choice is made.
			PieceWorld.live_mode = not PieceWorld.live_mode
			_save_setting("structure", "live", PieceWorld.live_mode)
			ui.hud.set_toggle("live", PieceWorld.live_mode)
			rebuild()
			ui.hud.toast("Live structures on: buildings stand in the physics" if PieceWorld.live_mode else "Live structures off")
		"slow":
			# Slow motion, to watch a collapse come down: a quarter speed, or back to full.
			Engine.time_scale = 1.0 if Engine.time_scale < 1.0 else 0.25
			ui.hud.set_toggle("slow", Engine.time_scale < 1.0)
			ui.hud.toast("Slow motion on, a quarter speed" if Engine.time_scale < 1.0 else "Slow motion off")


## The ground cutaway: the street's surface and paving lifted off, and the site's layers, its water table and the pile
## groups under the pile caps drawn (Soil), so the footings, piles and basements under the block show.
func set_cutaway(on: bool) -> void:
	cutaway = on
	if world.ground_mesh:
		world.ground_mesh.visible = not on
	if world.pavement:
		world.pavement.visible = not on
	if soil:
		soil.set_cutaway(on)


func _load_setting(section: String, key: String, default: Variant) -> Variant:
	var c := ConfigFile.new()
	if c.load(SETTINGS) != OK:
		return default
	return c.get_value(section, key, default)


func _save_setting(section: String, key: String, value: Variant) -> void:
	var c := ConfigFile.new()
	c.load(SETTINGS)
	c.set_value(section, key, value)
	c.save(SETTINGS)


## Says which overlay is on, on the toolbar and its card.
func show_overlay(mode: String) -> void:
	if ui:
		ui.hud.set_overlay(mode)
		ui.hud.toast("Overlay off" if mode == "off" else "Overlay: %s" % Overlays.NAMES[mode])


## The charge whose marker or badge is under this point of the screen (within a small radius), nearest first, or null.
## Badges show through walls, so a charge inside a building can be clicked from outside it.
func charge_at_screen(p: Vector2, radius := 22.0) -> Charges.Charge:
	var best: Charges.Charge = null
	var d := radius
	for c in rig.list:
		if cam.is_position_behind(c.at):
			continue
		for at in [c.at, c.at + Vector3(0, Charges.BADGE_LIFT, 0)]:
			var e := cam.unproject_position(at).distance_to(p)
			if e < d:
				d = e
				best = c
	return best


## A left click on the block, as the click tool in use (or Ctrl and Shift) says.
func click_at(p: Vector2, ctrl := false, shift := false) -> void:
	var tool := ui.tool if ui else "tool_place"
	if shift or (tool == "tool_pick" and not ctrl):
		ui.pick_charge(charge_at_screen(p), shift)
		return
	if ctrl or tool == "tool_remove":
		var c := charge_at_screen(p)
		if c:
			rig.remove(c)
			return
	var from := cam.project_ray_origin(p)
	var to := from + cam.project_ray_normal(p) * 300
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
	if not hit:
		return
	if ctrl or tool == "tool_remove":
		rig.remove_near(hit.position)
	else:
		add_charge(hit.position + hit.normal * 0.15)


func set_preset(name: String, by_player := true) -> void:
	preset = name
	Quality.apply_viewport(get_viewport(), name)
	world.set_quality(name)
	fx.set_budget(Quality.PRESETS[name].particles)
	fire.set_budget(Quality.PRESETS[name].particles)
	if by_player and detonated_at >= 0:
		preset_changed = true
	if ui:
		ui.hud.set_preset(name)
		if by_player:
			ui.hud.toast("Quality: %s" % name)
	_apply_settings()


## Builds the map for a seed (0: the classic block) and puts the camera on it.
func load_seed(s: int) -> void:
	seed = maxi(s, 0)
	build()
	place_camera("hotel")
	_show_seed()
	_toast_map("Built")


## Builds the map in use again, where it stands, with the camera left where it is.
func rebuild() -> void:
	build()
	_show_seed()
	_toast_map("Rebuilt")


## The main menu's "Play the classic block": the block already standing untouched behind the menu is used as it is,
## anything else is built fresh.
func play_classic() -> void:
	if seed == 0 and untouched and rig.count() == 0:
		place_camera("hotel")
		_toast_map("Playing")
	else:
		load_seed(0)


func _toast_map(what: String) -> void:
	if ui:
		ui.hud.toast("%s the classic block" % what if seed == 0 else "%s map %d: %s" % [what, seed,
			"one building" if map.buildings.size() == 1 else "%d buildings" % map.buildings.size()])


func _show_seed() -> void:
	if ui == null:
		return
	ui.hud.show_map(seed, map.get("buildings", []))
	ui.picker.remember(seed)
	ui.set_current_seed(seed)


func place_camera(which: String) -> void:
	if seed != 0:
		_place_on_map(which)
		return
	var H: Vector2 = Buildings.SITES.hotel
	var at := Vector3(H.x + 15, 13.0, H.y + 38)
	var look := Vector3(H.x - 1, 9.0, H.y)
	if which == "street":
		at = Vector3(H.x + 10, 1.7, H.y + 23)
		look = Vector3(H.x, 6, H.y)
	elif which == "verge":
		# Along the verge on the west side of the block, for the trees, the street furniture and the poles.
		at = Vector3(-33, 1.8, 30)
		look = Vector3(-44, 3.5, 4)
	elif which == "corner":
		# The corner of the square by the hotel, from the pavement, for the street furniture and the road markings.
		at = Vector3(0, 1.7, 4)
		look = Vector3(-12, 3.0, -6)
	elif which == "placed":
		# The warehouse front and the pavement before it, for charges placed by hand rather than scripted.
		var W: Vector2 = Buildings.SITES.warehouse
		at = Vector3(W.x + 14, 4.5, W.y + 16)
		look = Vector3(W.x + 2, 1.5, W.y + 3)
	elif which == "close":
		# Near the foot of the hotel's front, for the cracks, the sparks and the dust at street level.
		at = Vector3(H.x + 8, 2.2, H.y + 14)
		look = Vector3(H.x + 1, 3.5, H.y + 4)
	elif which == "tower":
		# The glass tower from across the square, for its staged demolition.
		var G: Vector2 = Buildings.SITES.glass
		at = Vector3(G.x - 14, 20.0, G.y + 44)
		look = Vector3(G.x, 13.0, G.y)
	elif which == "foundations":
		# Under the street beside the hotel, looking along its footings (with the ground cutaway).
		at = Vector3(H.x + 12, -3.0, H.y + 16)
		look = Vector3(H.x, -1.0, H.y)
	elif which == "orbit":
		var yw := atan2(14.0, 30.0)
		at = Vector3(H.x + sin(yw) * cos(0.3) * 48, 8 + sin(0.3) * 48, H.y + cos(yw) * cos(0.3) * 48)
		look = Vector3(H.x, 8, H.y)
	cam.position = at
	cam.look_at(look)
	yaw = cam.rotation.y
	pitch = cam.rotation.x


func _make_overlay() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	grade = ColorRect.new()
	grade.set_anchors_preset(Control.PRESET_FULL_RECT)
	grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gm := ShaderMaterial.new()
	gm.shader = load("res://shaders/grade.gdshader")
	grade.material = gm
	layer.add_child(grade)
	ui = GameUi.new()
	layer.add_child(ui)
	ui.setup(rig, detail)
	panel = ui.panel
	ui.stats = func(): return {"moving": pieces.awake_count() if pieces else 0, "pieces": pieces.pieces.size() if pieces else 0}
	ui.settings_changed.connect(_on_setting)
	if capture_dir == "" and not bench and preset_arg == "":
		preset = str(ui.settings.get_value("preset"))
	ui.load_map.connect(func(s):
		if s == 0:
			play_classic()
		else:
			load_seed(s))
	ui.new_map.connect(func(): load_seed(randi_range(1, 999999)))
	ui.rebuild.connect(rebuild)
	ui.quit_game.connect(func(): get_tree().quit())
	ui.action_requested.connect(do_action)
	ui.add_menu_row("View", {"text": "Ground cutaway", "id": "cutaway", "key": "K",
		"tip": "Lifts the street off: the ground's layers, the water table, footings, piles and basements"})
	ui.hud.set_preset(preset)
	ui.hud.set_toggle("graphics", beyond)
	ui.hud.set_toggle("check", pieces != null and pieces.check_in_use() == "frame")
	ui.hud.set_toggle("live", PieceWorld.live_mode)
	_show_seed()


## The camera on a seeded map: framed on its tallest building (from across the square, at street level, close to
## its foot, or orbiting).
func _place_on_map(which: String) -> void:
	var c: Vector2 = map.focus.at
	var sz: Vector3 = map.focus.size
	# From the square's side of the building, a little to its front, as far back as it needs to fit in the frame but
	# no further than the edge of the square (short of the trees).
	var dir := (Vector2(2, 10) - c).normalized()
	var reach := maxf(sz.y * 1.15, maxf(sz.x, sz.z) * 1.6) + 12.0
	var room := reach
	for k in 40:
		var p := c + dir * room
		if absf(p.x) <= 36.0 and p.y <= 32.0 and p.y >= -38.0:
			break
		room *= 0.95
	var flat := c + dir * room
	var at := Vector3(flat.x, 5.0 + sz.y * 0.35 + (reach - room) * 0.35, flat.y)
	var look := Vector3(c.x, sz.y * 0.42, c.y)
	if which == "street":
		var p := c + dir * (maxf(sz.x, sz.z) / 2 + 12)
		at = Vector3(p.x, 1.7, p.y)
		look = Vector3(c.x, sz.y * 0.3, c.y)
	elif which == "close":
		var p := c + dir * (maxf(sz.x, sz.z) / 2 + 8)
		at = Vector3(p.x, 2.2, p.y)
		look = Vector3(c.x, 3.5, c.y)
	elif which == "orbit":
		at.y += sz.y * 0.4
	elif which == "foundations":
		# Below the street, looking at the building's foundations (and basement) from the side (with the cutaway).
		var p := c + dir * (maxf(sz.x, sz.z) / 2 + 14)
		at = Vector3(p.x, -6.0, p.y)
		look = Vector3(c.x, -7.0, c.y)
	cam.position = at
	cam.look_at(look)
	yaw = cam.rotation.y
	pitch = cam.rotation.x


## The scripted demolition on a seeded map: charges at the foot of every column in the front half of its tallest
## building, as for the hotel.
func script_map() -> void:
	var name: String = map.focus.name
	var c: Vector2 = map.focus.at
	var sz: Vector3 = map.focus.size
	for i in pieces.ground_columns(name, func(p): return p.pos.z > c.y - 0.6, 64):
		var p: Structure.Piece = pieces.pieces[i]
		var out := 1.0 if p.pos.z > c.y + sz.z / 2 - 1.2 else -1.0
		add_charge(Vector3(p.pos.x, p.pos.y, p.pos.z + out * (p.size.z / 2 + 0.3)))


## The scripted hotel demolition: charges at the foot of the front and middle columns.
func script_hotel() -> void:
	if seed != 0:
		script_map()
		return
	var H: Vector2 = Buildings.SITES.hotel
	if OS.get_cmdline_user_args().has("--topple"):
		# Topple it toward the warehouse across the square: every ground column but the back row (as check_topple cuts),
		# so the storeys above lean south over the back row and go over as one mass.
		for i in pieces.ground_columns("hotel", func(p): return p.pos.z > H.y - 2.2, 10):
			var p: Structure.Piece = pieces.pieces[i]
			add_charge(Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3))
		return
	var args := OS.get_cmdline_user_args()
	var k := args.find("--cut")
	if k >= 0 and k + 1 < args.size():
		# Only the first n columns along the front (--cut n): a partial cut that leaves the hotel standing, strained,
		# to compare how the structural checks read it.
		for i in pieces.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, int(args[k + 1])):
			var p: Structure.Piece = pieces.pieces[i]
			add_charge(Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3))
		return
	# The five columns along the front and the three in the middle of the building, as a demolition crew would.
	var cols := pieces.ground_columns("hotel", func(p): return p.pos.z > H.y + 3, 5)
	cols += pieces.ground_columns("hotel", func(p): return absf(p.pos.z - H.y) < 1 and absf(p.pos.x - H.x) < 5, 3)
	for i in cols:
		var p: Structure.Piece = pieces.pieces[i]
		var out := 1.0 if p.pos.z > H.y else -1.0
		add_charge(Vector3(p.pos.x, p.pos.y, p.pos.z + out * (p.size.z / 2 + 0.3)))


## The scripted glass tower demolition, in two groups: the four core columns first, the perimeter half a second
## later, with cutting charges (the columns are steel).
func script_tower() -> void:
	var G: Vector2 = Buildings.SITES.glass
	var name := pieces.structures[1].name
	rig.kind = "cutter"
	rig.group = 0
	rig.delay[0] = 0.0
	for i in pieces.ground_columns(name, func(p): return absf(p.pos.x - G.x) < 2.5 and absf(p.pos.z - G.y) < 2.5, 4):
		var p: Structure.Piece = pieces.pieces[i]
		rig.add(Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.15))
	rig.group = 1
	rig.delay[1] = 0.5
	rig.stagger[1] = 0.04
	for i in pieces.ground_columns(name, func(p): return absf(p.pos.x - G.x) > 4.5 or absf(p.pos.z - G.y) > 4.5, 12):
		var p: Structure.Piece = pieces.pieces[i]
		var out := Vector3(p.pos.x - G.x, 0, p.pos.z - G.y).normalized()
		rig.add(Vector3(p.pos.x, p.pos.y, p.pos.z) + out * 0.35)
	rig.kind = "standard"
	rig.group = 0
	print("tower: ", rig.count(0), " core charges, ", rig.count(1), " perimeter charges")


## Places charges exactly as clicks at these points of the screen would (0 to 1 across and down): used by the
## "placed" capture to check that effects such as scorch marks follow charges put anywhere, not only scripted ones.
func _place_by_click(points: Array) -> void:
	var size := get_viewport().get_visible_rect().size
	for pt in points:
		var sp: Vector2 = pt * size
		var from := cam.project_ray_origin(sp)
		var to := from + cam.project_ray_normal(sp) * 300
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
		if hit:
			add_charge(hit.position + hit.normal * 0.15)


func add_charge(at: Vector3) -> void:
	rig.add(at)


func detonate() -> void:
	rig.fire()


## Sets off the charges whose time has come, all at once (one structural check and one set of effects for the batch).
func _set_off(due: Array) -> void:
	if due.is_empty():
		return
	reflections_stale = true
	# A weakener makes no blast at all (it works quietly for a few seconds, see pieces.gd), and a crack field only a
	# small one: neither throws fragments, and a weakener gives no flash or pop.
	var loud: Array = []
	var hot: Array = []
	for c in due:
		var mode := Charges.mode_of(c.kind)
		if mode != "weaken":
			_shake(c.at, 25.0 if mode == "crack" else 60.0 * (0.6 if c.echo else 1.0))
			loud.append(c.at)
			hot.append([c.at, 0.35 if mode == "crack" else (0.6 if c.echo else 1.0)])
	for c in due:
		var mode := Charges.mode_of(c.kind)
		pieces.queue_blast(c.at, 1.0, c.kind)
		if mode != "weaken":
			loads.charge(c.at, 0.4 if mode == "crack" else (0.6 if c.echo else 1.0))
		decals.blast(c.at, mode, clampi(Decals.MAX_DAMAGE / due.size(), 2, Decals.PER_BLAST))
		if mode != "weaken" and mode != "crack":
			fragments.blast(c.at, Charges.reach_for(c.kind, "concrete"))
			debris.blast(c.at, Charges.reach_for(c.kind, "concrete"))
		elif mode == "weaken":
			fx.crack(c.at, "concrete")
	if not loud.is_empty():
		fx.charges(loud)
		fire.charges(hot)
	detonated_at = frame
	untouched = false


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_RIGHT:
		if e.pressed:
			if not (ui and (ui.blocking() or ui.typing())):
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Under a menu, or while typing in a text field, nothing reaches the game.
	if ui and (ui.blocking() or (e is InputEventKey and ui.typing())):
		return
	if e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		yaw -= e.relative.x * LOOK_SENSITIVITY * look_speed
		pitch = clampf(pitch - e.relative.y * LOOK_SENSITIVITY * look_speed, -LOOK_PITCH_LIMIT, LOOK_PITCH_LIMIT)
		cam.rotation = Vector3(pitch, yaw, 0)
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		click_at(e.position, e.ctrl_pressed, e.shift_pressed)
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_B: do_action("fire")
			KEY_R: do_action("rebuild")
			KEY_N: do_action("new_map")
			KEY_M: do_action("classic")
			KEY_G: do_action("graphics")
			KEY_F2: do_action("quality")
			KEY_T: do_action("slow")
			KEY_F: do_action("check")
			KEY_P: do_action("live")
			KEY_O: do_action("overlay_back" if e.shift_pressed else "overlay")
			KEY_K: do_action("cutaway")


var reflections_stale := false   # something has come down since the reflections were last drawn

func _process(dt: float) -> void:
	frame += 1
	if reflections_stale and pieces and frame % 30 == 0 and pieces.awake_count() == 0:
		reflections_stale = false
		world.refresh_reflections()
	if cam:
		_apply_shake(dt)
	if rig:
		_set_off(rig.step(1.0 / 60.0 if capture_dir != "" else dt))
	if capture_dir != "":
		_capture_step()
		return
	if bench:
		_bench_step()
		return
	if ui.menu.visible:
		_menu_orbit(dt)
		return
	if ui.blocking() or ui.typing():
		return
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		var v := Vector3(
			float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
			float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q)),
			float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
		var speed := fly_speed * (3.33 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
		# The camera flies at full speed in slow motion too.
		cam.position += cam.global_basis * v * speed * dt / maxf(Engine.time_scale, 0.01)


## Behind the main menu the camera drifts slowly round the map's main building.
func _menu_orbit(dt: float) -> void:
	var c: Vector2 = map.focus.at
	var centre := Vector3(c.x, cam.position.y * 0.6, c.y)
	var off := cam.position - centre
	cam.position = centre + off.rotated(Vector3.UP, dt * 0.04)
	cam.look_at(centre)
	yaw = cam.rotation.y
	pitch = cam.rotation.x


func _capture_step() -> void:
	if frame == 2 and capture_overlay != "":
		overlays.set_mode(capture_overlay)
	if frame == 30 and not still and Charges.KINDS.has(capture_kind):
		rig.kind = capture_kind
	if still and shot == "placed" and frame == 4:
		_place_by_click([Vector2(0.38, 0.72), Vector2(0.55, 0.55), Vector2(0.7, 0.8)])
	if frame == 30 and not still and not fire_capture:
		if shot == "tower":
			script_tower()
		elif shot == "placed":
			_place_by_click([Vector2(0.38, 0.72), Vector2(0.55, 0.55), Vector2(0.7, 0.8)])
		else:
			script_hotel()
	if frame == 40 + 2 and fire_capture:
		loads.fire_speed = 6.0
		print("fire: ", fire.ignite_storey(pieces.structures[1].name if seed == 0 else map.focus.name, 6.0), " pieces alight")
	elif frame == 40 + 2:
		detonate()
	if short_capture or fire_capture:
		# A quick look (and the fire, which runs for hundreds of frames) draws only the frames round the ones it saves (the physics still runs every frame), so a
		# software renderer isn't drawing hundreds of frames nobody sees. Each saved frame gets a few drawn frames
		# before it for the lighting and fog to catch up (more before the first).
		var draw := false
		for f in schedule:
			if frame <= f and frame >= f - (24 if f == 40 else 4):
				draw = true
		RenderingServer.render_loop_enabled = draw
	if gpu_log > 0:
		# Every frame from a little before the blast to the end of the log is drawn, so the timings are of real frames.
		RenderingServer.render_loop_enabled = frame >= 24 and frame <= 42 + gpu_log or schedule.has(frame) or frame < 14
	if gpu_log > 0:
		_gpu_step()
	if schedule.has(frame):
		_save(schedule[frame])
	if frame > schedule.keys().max() + 2 and (gpu_log == 0 or frame > 42 + gpu_log):
		if gpu_log > 0:
			_gpu_report()
		get_tree().quit()


## Drawing cost, frame by frame, for --capture --gpu-log: the time the graphics card (or, without one, Mesa's software
## driver) spent on the frame, the time the CPU spent setting it up, the draw calls, and how much dust and light was out.
## Without a graphics card the "gpu" figures are a software renderer's and only good for comparing two runs.
func _gpu_step() -> void:
	var vp := get_viewport().get_viewport_rid()
	if frame == 2:
		RenderingServer.viewport_set_measure_render_time(vp, true)
	if frame < 30:
		return
	gpu_rows.append([frame - 42, RenderingServer.viewport_get_measured_render_time_gpu(vp),
		RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		fx.clouds.size() + fx.pockets.size(), fx.flashes.size(), Perf.take().get("fx.draw", 0.0)])


func _gpu_report() -> void:
	var f := FileAccess.open(capture_dir + "/gpu.csv", FileAccess.WRITE)
	f.store_line("frame,gpu_ms,cpu_ms,draws,prims,fog_volumes,flashes,fx_ms")
	var after: Array = []
	for r in gpu_rows:
		f.store_line("%d,%.2f,%.2f,%d,%d,%d,%d,%.2f" % r)
		if r[0] > 0:
			after.append(r[1])
	after.sort()
	if not after.is_empty():
		var tot := 0.0
		for v in after:
			tot += v
		print("gpu-log: after the blast, gpu ms mean %.1f, 95th percentile %.1f, worst %.1f over %d frames" % [
			tot / after.size(), after[int(after.size() * 0.95)], after.back(), after.size()])


## The whole-block test: a charge at the foot of every bearing piece on the ground in every building, all set off in
## the same frame, then every frame timed until the last piece has settled (or 30 seconds have passed).
func _bench_step() -> void:
	var now := Time.get_ticks_usec()
	if frame == 20:
		Engine.max_fps = 60
		var n := 0
		if shot == "hotel" and OS.get_cmdline_user_args().has("--shot"):
			# Just the scripted hotel demolition, as a player would set it up (--bench --shot hotel).
			script_hotel()
			for c in rig.list:
				bench_charges.append([c.at, null])
			rig.clear()
			n = bench_charges.size()
		else:
			for s in pieces.structures:
				for i in pieces.ground_columns(s.name, func(_p): return true, 100000):
					var p: Structure.Piece = pieces.pieces[i]
					bench_charges.append([Vector3(p.pos.x, p.pos.y, p.pos.z + p.size.z / 2 + 0.3), null])
					n += 1
		print("bench: ", n, " charges, ", pieces.pieces.size(), " pieces, ", OS.get_processor_count(), " cores")
		add_child(PerfClock.make(true))
		add_child(PerfClock.make(false))
	if frame == 22:
		bench_t0 = now
		bench_last = now
		bench_phys0 = Engine.get_physics_frames()
		for c in bench_charges:
			pieces.queue_blast(c[0])
			loads.charge(c[0])
			fragments.blast(c[0])
			debris.blast(c[0])
		fx.charges(bench_charges.map(func(c): return c[0]))
		fire.charges(bench_charges.map(func(c): return [c[0], 1.0]))
		bench_charges.clear()
		detonated_at = frame
		Perf.reset()
		return
	if frame < 23:
		Perf.take()
		return
	var ms := (now - bench_last) / 1000.0
	bench_last = now
	var t := (now - bench_t0) / 1e6
	var awake := pieces.awake_count()
	var game_t := (Engine.get_physics_frames() - bench_phys0) / 60.0
	if awake == 0 and fragments.stats.awake == 0 and debris.stats.awake == 0 and (pieces.live == null or pieces.live.stats.awake == 0) and bench_settled < 0 and pieces.blast_queue.is_empty() and game_t > 0.5:
		bench_settled = game_t
	bench_log.append([t, ms, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, awake, fragments.stats.awake])
	bench_parts.append(Perf.take())
	bench_bodies.append(int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)))
	if bench_settled >= 0.0 or t > 40.0:
		_bench_report(bench_settled if bench_settled >= 0.0 else game_t)
		get_tree().quit()


func _bench_report(t: float) -> void:
	var worst := [0.0, 0.0]
	var over := {20: 0, 33: 0, 50: 0}
	for e in bench_log:
		if e[1] > worst[1]:
			worst = [e[0], e[1]]
		for k in over:
			if e[1] > k:
				over[k] += 1
	var sorted := bench_log.map(func(e): return e[1])
	sorted.sort()
	var p95: float = sorted[int(sorted.size() * 0.95)]
	print("bench: peak %.1f ms at %.2f s, 95th percentile %.1f ms, frames over 20/33/50 ms: %d/%d/%d, everything still after %.1f s of game time, freed %d, destroyed %d, chunks %d, debris hits %d" % [
		worst[1], worst[0], p95, over[20], over[33], over[50], t, pieces.stats.freed, pieces.stats.destroyed, fragments.stats.spawned, fragments.stats.hits])
	var f := FileAccess.open("user://bench.csv", FileAccess.WRITE)
	f.store_line("t,frame_ms,physics_ms,awake_pieces,awake_chunks")
	for e in bench_log:
		f.store_line("%.3f,%.2f,%.2f,%d,%d" % e)
	print("bench: local breaks %d in %.1f ms all told (stubs %d, zone chunks %d, crumbs %d, grit %d, bar cages %d), columns crushed %d%s" % [
		fragments.local_stats.breaks, fragments.local_stats.total_ms, fragments.local_stats.stubs, fragments.local_stats.zone_chunks, fragments.local_stats.crumbs,
		fragments.local_stats.grit, fragments.local_stats.bars, pieces.stats.crushed, " (whole breaks)" if whole_breaks else ""])
	print("bench: interior parts %d (woken again %d), rubble woken when its support went %d" % [debris.stats.made, debris.stats.woken, pieces.stats.get("woken", 0)])
	print("bench: outside loads %.1f ms all told, %.2f ms at most in one step; shocks %d, panes broken by shaking %d, footings settled %d and punched %d, burning %d" % [
		loads.stats.ms, loads.stats.ms_peak, loads.stats.shocks, loads.stats.glass, loads.footings.filter(func(f): return f.settle > 0.0).size(), loads.stats.punched, fire.burning.size()])
	print("bench: fire %.1f ms all told, %.2f ms at most in one step; %d fireball(s), %d caught, %d burnt through, most alight at once %d; solid debris thrown %d" % [
		fire.stats.ms, fire.stats.ms_peak, fire.stats.fireballs, fire.stats.ignited, fire.stats.burnt_out, fire.stats.peak_burning, fx.debris_thrown])
	_bench_breakdown(worst)
	if pieces.live != null:
		print("bench: live structures: check %.2f ms at the last check, %.1f ms at most; blocks awake %d" % [pieces.live.stats.check_ms, pieces.live.stats.check_ms_peak, pieces.live.stats.awake])
	print("bench: frames in ", ProjectSettings.globalize_path("user://bench.csv"))
	_record_run({"peak_ms": worst[1], "peak_at_s": worst[0], "p95_ms": p95, "frames": bench_log.size(),
		"over_20": over[20], "over_33": over[33], "over_50": over[50], "still_after_s": t,
		"freed": pieces.stats.freed, "destroyed": pieces.stats.destroyed, "chunks": fragments.stats.spawned,
		"debris_hits": fragments.stats.hits, "local_breaks": fragments.local_stats.breaks, "whole_breaks": whole_breaks})


## Where the time went: each system's share of the whole collapse, its own worst frame, and what it took in the worst
## frame of all; what no script accounts for is the engine (Jolt's step, moving bodies' results back, the scene tree).
func _bench_breakdown(worst: Array) -> void:
	var keys := {}
	for d in bench_parts:
		for k in d:
			keys[k] = true
	var names := keys.keys()
	names.sort()
	var at := 0
	for n in bench_log.size():
		if bench_log[n][0] == worst[0]:
			at = n
	var all_ms := 0.0
	for e in bench_log:
		all_ms += e[1]
	var lines: Array = []
	var scripted := 0.0
	var scripted_worst := 0.0
	for k in names:
		# Sub-steps of pieces.phys are shown, but not counted twice.
		var sub: bool = k.begins_with("pieces.") and not (k in ["pieces.phys", "pieces.draw"])
		var sum := 0.0
		var top := 0.0
		for d in bench_parts:
			sum += d.get(k, 0.0)
			top = maxf(top, d.get(k, 0.0))
		var in_worst: float = bench_parts[at].get(k, 0.0)
		if not sub:
			scripted += sum
			scripted_worst += in_worst
		lines.append("  %-18s %6.1f%% of all frame time, own worst %6.1f ms, in the worst frame %6.1f ms%s" % [k, 100.0 * sum / all_ms, top, in_worst, "  (part of pieces.phys)" if sub else ""])
	var bodies_peak := 0
	for b in bench_bodies:
		bodies_peak = maxi(bodies_peak, b)
	print("bench: where the time went (%d frames, %.0f ms all told, Jolt moving at most %d bodies at once):" % [bench_log.size(), all_ms, bodies_peak])
	for l in lines:
		print(l)
	print("  %-18s %6.1f%% of all frame time, in the worst frame %6.1f ms  (drawing, waiting for the next frame, the rest)" % ["other", 100.0 * (all_ms - scripted) / all_ms, worst[1] - scripted_worst])
	var f := FileAccess.open("user://bench_parts.csv", FileAccess.WRITE)
	f.store_line("t,frame_ms,bodies," + ",".join(names))
	for n in bench_log.size():
		var row := ["%.3f" % bench_log[n][0], "%.2f" % bench_log[n][1], str(bench_bodies[n])]
		for k in names:
			row.append("%.2f" % bench_parts[n].get(k, 0.0))
		f.store_line(",".join(row))


## Every bench run leaves a record of what it ran on and with, so two runs are only ever compared like for like
## (tools/compare_runs.py refuses runs with different presets, scenes or machines, and any run whose preset changed
## part way). Records go to user://runs/, one file a run, plus a line in user://runs/history.csv.
func _record_run(results: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute("user://runs")
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "-")
	var rec := {
		"when": Time.get_datetime_string_from_system(true) + "Z",
		"preset": preset,
		"preset_changed": preset_changed,
		"beyond_web": beyond,
		"scene": shot if OS.get_cmdline_user_args().has("--shot") else "city",
		"detail": detail,
		"cores": OS.get_processor_count(),
		"cpu": OS.get_processor_name(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"headless": DisplayServer.get_name() == "headless",
		"godot": Engine.get_version_info().string,
		"physics_hz": Engine.physics_ticks_per_second,
		"check": pieces.check_in_use() if pieces else PieceWorld.check_kind,
		"live": PieceWorld.live_mode,
		"results": results,
	}
	var path := "user://runs/run-%s.json" % stamp
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(rec, "  "))
	var hist := "user://runs/history.csv"
	var new_file := not FileAccess.file_exists(hist)
	var h := FileAccess.open(hist, FileAccess.READ_WRITE if not new_file else FileAccess.WRITE)
	h.seek_end()
	if new_file:
		h.store_line("when,preset,preset_changed,scene,cores,gpu,peak_ms,p95_ms,over_33,over_50,still_after_s")
	h.store_line("%s,%s,%s,%s,%d,%s,%.1f,%.1f,%d,%d,%.1f" % [rec.when, preset, preset_changed, rec.scene, rec.cores,
		str(rec.gpu).replace(",", " "), results.peak_ms, results.p95_ms, results.over_33, results.over_50, results.still_after_s])
	print("bench: run record in ", ProjectSettings.globalize_path(path))


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s-%s%s%s.png" % [capture_dir, shot, name, "" if beyond else "-classic", "" if preset == "high" else "-" + preset]
	img.save_png(path)
	print("saved ", path, " frame ", frame, " freed ", pieces.stats.freed, " destroyed ", pieces.stats.destroyed,
		" draws ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		" prims ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		" objects ", Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
