class_name World
extends Node3D
## Light, air, sky and everything round the block that doesn't get knocked down: the street, pavements, grass, trees and
## the city fading into the distance. Clear late afternoon: a strong, slightly warm sun behind the buildings from where
## you start, a blue sky with fair-weather cloud, light from that sky in the shadows, and only a thin cool haze that
## pales the far side of the city. The dust of a collapse still hangs in pockets round each break (Fx) and thickens the
## air for a while after (dust_haze).

## The thin air in the distance: a pale, cool blue-grey, as clear air looks over a few hundred metres (it was a thick
## orange-gold until Dec 28, which washed every surface the same brown).
const HAZE := Color8(0xc6, 0xd2, 0xde)
## The sky just over the horizon: a little bluer than the air, so the band behind the far city still reads as sky.
const SKY_HORIZON := Color8(0xa8, 0xc0, 0xdc)
## The sky straight overhead: a deeper blue, running pale towards the horizon (HAZE).
const SKY_TOP := Color8(0x3e, 0x6e, 0xb4)
## Points at the sun (x east, y up, z south). A little higher than the web version's sunDir, so the light is late
## afternoon rather than sunset gold and reaches down into the street.
const SUN_DIR := Vector3(-0.35, 0.47, -0.81)

var env: Environment
var sun: DirectionalLight3D
var surfaces := {}       # name -> {albedo, normal, rough, metres}
var piece_shader: Shader
var glass_shader: Shader
var mats := {}           # material name -> ShaderMaterial for pieces and scenery
## Dust a collapse leaves hanging over the block (0 clear, 1 thick): it thickens the haze and settles out over about a
## minute. The effects add to it as things break and land.
var dust_haze := 0.0
var beyond := true
const HAZE_FOG := 0.0011            # classic haze density (halved Dec 27, then cut again Dec 28: less haze, clear air)
const HAZE_FOG_BEYOND := 0.0006     # with volumetric fog doing part of the work (halved Dec 27, cut again Dec 28)
## Thickness of the lit haze (volumetric fog), set by the quality preset.
var volume_density := 0.015
var quality := "medium"
## The sun's strength before dust in the air dims it (1.3 through the old thick haze; clear air lets more through).
const SUN_ENERGY := 2.0
## Fill from the sky: without, and with, bounced light (SDFGI), which adds its own.
const AMBIENT := 0.45
const AMBIENT_BEYOND := 0.2
## Exposure for AgX, tuned against the brighter sun and the clearer air.
const EXPOSURE := 1.1


func _ready() -> void:
	load_surfaces()
	make_light_and_air()
	make_ground()
	make_scenery()


# ------------------------------------------------------------------ surfaces
func load_surfaces() -> void:
	piece_shader = load("res://shaders/piece.gdshader")
	glass_shader = load("res://shaders/glass.gdshader")
	var metres: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://textures/surfaces.json"))
	for name in metres.keys():
		surfaces[name] = {
			"albedo": load("res://textures/%s_albedo.png" % name),
			"normal": load("res://textures/%s_normal.png" % name),
			"rough": load("res://textures/%s_rough.png" % name),
			"metres": float(metres[name]),
		}
		# The surfaces with deep relief also have their height alone, for the parallax steps.
		var h := "res://textures/%s_h.png" % name
		if ResourceLoader.exists(h):
			surfaces[name]["height"] = load(h)
	# Pieces of buildings and scenery boxes, one material each (the web version's PIECE_MATS and decor).
	for name in ["brick", "concrete", "stone", "wood", "pavers", "grass", "bark", "asphalt", "brick_buff", "brick_dark", "sandstone", "granite", "precast"]:
		mats[name] = surface_material(name)
	mats.aluminium = surface_material("aluminium", {"metallic": 0.9, "metal_map": 1.0, "grime_strength": 0.3})
	mats.steel = surface_material("steel", {"metallic": 0.3, "metal_map": 1.0, "grime_strength": 0.5})
	# The partitions' painted plaster: indoors, so no weathering, and only a faint large-scale change of tone (fresh
	# paint is even).
	mats.plaster = surface_material("plaster", {"macro_strength": 0.04})
	# Ceiling tiles indoors: an even white grid, so little of the large-scale mottling the outside surfaces get, and the
	# grid's painted steel only faintly metallic (from the painted metal map).
	mats.ceiling_tile = surface_material("ceiling_tile", {"macro_strength": 0.03, "metal_map": 1.0})
	# Upholstery and mattresses: indoors, so no weathering; the weave is the detail.
	mats.fabric = surface_material("fabric")
	# The further building types' roofs and cladding: clay tiles and asphalt shingles weather like the walls; the
	# corrugated sheet is galvanised (bare zinc, so metallic, from its painted metal map) with grime in its valleys.
	mats.roof_tile = surface_material("roof_tile", {"grime_strength": 0.8, "parallax_depth": 0.03, "macro_strength": 0.12, "bevel_width": 0.01})
	mats.shingle = surface_material("shingle", {"grime_strength": 0.6, "parallax_depth": 0.015, "bevel_width": 0.005})
	mats.corrugated = surface_material("corrugated", {"metallic": 0.8, "metal_map": 1.0, "grime_strength": 0.5, "parallax_depth": 0.02, "bevel_width": 0.003})
	# Breaking up the repeat (see piece.gdshader): a second copy of the texture where it has no regular pattern,
	# weathering on what stands outdoors, and parallax where the relief is deep.
	for k in ["concrete", "stone", "sandstone", "granite"]:
		mats[k].set_shader_parameter("anti_tile", 1.0)
	for k in ["brick", "concrete", "stone", "brick_buff", "brick_dark", "sandstone", "granite", "precast"]:
		mats[k].set_shader_parameter("grime_strength", 1.0)
	for k in ["brick_buff", "brick_dark"]:
		mats[k].set_shader_parameter("parallax_depth", 0.03)
		mats[k].set_shader_parameter("macro_strength", 0.14)
		mats[k].set_shader_parameter("mortar_cracks", true)
	mats.sandstone.set_shader_parameter("parallax_depth", 0.035)
	mats.wood.set_shader_parameter("grime_strength", 0.6)
	mats.brick.set_shader_parameter("parallax_depth", 0.03)
	mats.stone.set_shader_parameter("parallax_depth", 0.035)
	mats.pavers.set_shader_parameter("parallax_depth", 0.015)
	# Concrete's tie holes and pits, and the chamfered joints and pinholes of precast panels, as real recesses.
	mats.concrete.set_shader_parameter("parallax_depth", 0.02)
	mats.precast.set_shader_parameter("parallax_depth", 0.012)
	# The painted height for the parallax steps, wherever there is one.
	for k in mats.keys():
		if surfaces.has(k) and surfaces[k].has("height"):
			mats[k].set_shader_parameter("height_tex", surfaces[k].height)
	# Bricks, blocks and slabs each borrow their face from another unit of the tile (see box_mapped.gdshaderinc's
	# shuffle_cells): units across and courses down one painted tile, and the bond's shift. A 2048 brick tile holds 8
	# bricks by 32 courses; limestone 2 blocks by 4 courses; pavers 4 by 4 slabs; precast 2 by 2 panels.
	for k in ["brick", "brick_buff", "brick_dark"]:
		mats[k].set_shader_parameter("shuffle_cells", Vector2(8, 32))
		mats[k].set_shader_parameter("shuffle_bond", 0.5)
	mats.stone.set_shader_parameter("shuffle_cells", Vector2(2, 4))
	mats.stone.set_shader_parameter("shuffle_bond", 0.5)
	mats.pavers.set_shader_parameter("shuffle_cells", Vector2(4, 4))
	mats.precast.set_shader_parameter("shuffle_cells", Vector2(2, 2))
	# Broad changes of roughness on what stands outdoors.
	for k in ["brick", "concrete", "stone", "brick_buff", "brick_dark", "sandstone", "granite", "precast", "pavers"]:
		mats[k].set_shader_parameter("macro_rough_strength", 0.15)
	mats.brick.set_shader_parameter("macro_strength", 0.14)
	mats.brick.set_shader_parameter("mortar_cracks", true)
	# Rounded arrises (see piece.gdshader's bevel_width), in metres: cast stone and concrete worn round by a few
	# centimetres, brick and timber less, rolled steel and plaster corners barely.
	for k in ["concrete", "stone", "sandstone", "granite", "precast"]:
		mats[k].set_shader_parameter("bevel_width", 0.03)
	for k in ["brick", "brick_buff", "brick_dark"]:
		mats[k].set_shader_parameter("bevel_width", 0.015)
	mats.wood.set_shader_parameter("bevel_width", 0.012)
	mats.pavers.set_shader_parameter("bevel_width", 0.01)
	mats.steel.set_shader_parameter("bevel_width", 0.006)
	mats.aluminium.set_shader_parameter("bevel_width", 0.004)
	mats.plaster.set_shader_parameter("bevel_width", 0.008)
	# Chipped edges and knocked corners (see piece.gdshader's chip_amount), and what the broken inside looks like:
	# concrete and stone take the most and the biggest bites and are paler where broken, brick smaller ones and oranger,
	# pavers a few, timber the odd splinter (paler, yellower wood), plaster a nick or two showing the grey-brown backing.
	# Steel and aluminium don't chip; their paint wears through on the arrises instead (edge_metal).
	for k in ["concrete", "stone", "sandstone", "granite", "precast"]:
		mats[k].set_shader_parameter("chip_amount", 0.35)
		mats[k].set_shader_parameter("chip_size", 0.035)
		mats[k].set_shader_parameter("corner_chance", 0.35)
		mats[k].set_shader_parameter("corner_size", 0.09)
		mats[k].set_shader_parameter("chip_tint", Vector3(1.12, 1.1, 1.06))
	mats.sandstone.set_shader_parameter("chip_tint", Vector3(1.12, 1.07, 0.98))
	mats.granite.set_shader_parameter("chip_tint", Vector3(1.06, 1.05, 1.04))
	for k in ["brick", "brick_buff", "brick_dark"]:
		mats[k].set_shader_parameter("chip_amount", 0.4)
		mats[k].set_shader_parameter("chip_size", 0.02)
		mats[k].set_shader_parameter("corner_chance", 0.4)
		mats[k].set_shader_parameter("corner_size", 0.045)
		mats[k].set_shader_parameter("chip_tint", Vector3(1.1, 0.97, 0.88))
	mats.pavers.set_shader_parameter("chip_amount", 0.25)
	mats.pavers.set_shader_parameter("chip_size", 0.015)
	mats.pavers.set_shader_parameter("corner_chance", 0.25)
	mats.pavers.set_shader_parameter("corner_size", 0.03)
	mats.pavers.set_shader_parameter("chip_tint", Vector3(1.08, 1.06, 1.03))
	mats.wood.set_shader_parameter("chip_amount", 0.15)
	mats.wood.set_shader_parameter("chip_size", 0.012)
	mats.wood.set_shader_parameter("corner_chance", 0.15)
	mats.wood.set_shader_parameter("corner_size", 0.02)
	mats.wood.set_shader_parameter("chip_tint", Vector3(1.25, 1.15, 0.95))
	mats.plaster.set_shader_parameter("chip_amount", 0.1)
	mats.plaster.set_shader_parameter("chip_size", 0.01)
	mats.plaster.set_shader_parameter("corner_chance", 0.1)
	mats.plaster.set_shader_parameter("corner_size", 0.02)
	mats.plaster.set_shader_parameter("chip_tint", Vector3(0.85, 0.8, 0.74))
	# Broken faces (see piece.gdshader's break_style): what each material looks like inside where a chunk broke off or
	# a member broke, and how much paler or warmer that fresh inside is than the weathered face.
	for k in ["concrete", "precast"]:
		mats[k].set_shader_parameter("break_style", 1)
		mats[k].set_shader_parameter("break_tint", Vector3(1.14, 1.12, 1.08))
	for k in ["stone", "sandstone", "granite"]:
		mats[k].set_shader_parameter("break_style", 2)
		mats[k].set_shader_parameter("break_tint", Vector3(1.15, 1.12, 1.07))
	mats.sandstone.set_shader_parameter("break_contrast", 0.6)
	mats.granite.set_shader_parameter("break_contrast", 1.8)
	for k in ["brick", "brick_buff", "brick_dark", "roof_tile"]:
		mats[k].set_shader_parameter("break_style", 3)
		mats[k].set_shader_parameter("break_tint", Vector3(1.12, 1.0, 0.9))
	mats.wood.set_shader_parameter("break_style", 4)
	# Timber splits along its grain: long checks rather than a web of cracks.
	mats.wood.set_shader_parameter("crack_along", 5.0)
	mats.wood.set_shader_parameter("break_tint", Vector3(1.45, 1.32, 1.05))
	mats.plaster.set_shader_parameter("break_style", 5)
	mats.steel.set_shader_parameter("edge_metal", 0.5)
	mats.aluminium.set_shader_parameter("edge_metal", 0.3)
	# The materials seen close up carry the fine detail layer.
	for name in ["brick", "concrete", "wood", "stone", "brick_buff", "brick_dark", "sandstone", "granite", "precast"]:
		if mats.has(name):
			mats[name].set_shader_parameter("detail_strength", 0.6)
	# Masonry and concrete take the painted grit as their close-up layer: a quarter-metre tile of pits and grains.
	for name in ["brick", "concrete", "stone", "brick_buff", "brick_dark", "sandstone", "granite", "precast"]:
		mats[name].set_shader_parameter("detail_tex", surfaces.grit.normal)
		mats[name].set_shader_parameter("detail_grit", true)
		mats[name].set_shader_parameter("detail_scale", surfaces[name].metres / surfaces.grit.metres)
	# Timber: the painted grain runs along each post and beam, not round it (see piece.gdshader's grain_long).
	mats.wood.set_shader_parameter("grain_long", true)
	# A power pole: one weathered log, drawn on its square physics box with edges rounded so far that it reads round.
	mats.pole = surface_material("pole", {"grain_long": true, "bevel_width": 0.14, "grime_strength": 0.5, "macro_strength": 0.05, "crack_along": 5.0})
	mats.leaves = surface_material("leaves", {"tint": Color8(0xd8, 0xdc, 0xc0)})
	# The street trees (trees.gd): bark on the wood, leaf shapes cut out of the clumps' cards.
	var bk := ShaderMaterial.new()
	bk.shader = load("res://shaders/tree_bark.gdshader")
	bk.set_shader_parameter("albedo_tex", surfaces.bark.albedo)
	bk.set_shader_parameter("normal_tex", surfaces.bark.normal)
	bk.set_shader_parameter("rough_tex", surfaces.bark.rough)
	mats.tree_bark = bk
	var lv := ShaderMaterial.new()
	lv.shader = load("res://shaders/tree_leaves.gdshader")
	lv.set_shader_parameter("leaf_tex", surfaces.leaves.albedo)
	mats.tree_leaves = lv
	mats.facade = surface_material("facade", {"normal_strength": 0.6})
	var g := ShaderMaterial.new()
	g.shader = glass_shader
	apply_surface(g, "glass")
	g.set_shader_parameter("tint", Color8(0x9d, 0xb8, 0xc4))
	# Glass is a dielectric: no metal, so the reflection keeps the colours of what it reflects (0.3 tinted it with the
	# pane's albedo and dulled it); its roughness is set in the shader (glass_rough_min/max), near a mirror.
	g.set_shader_parameter("metallic", 0.0)
	mats.glass = g
	var f := ShaderMaterial.new()
	f.shader = load("res://shaders/fixture.gdshader")
	mats.fixture = f
	_added_materials()


## The materials added to the registry later (MaterialLib.ADDED): each starts from its base material's shader settings
## (an old material's: weathering, chips, bevels, parallax), takes its own painted surface where it has one, and its
## tint and settings from the registry. shuffle_x and shuffle_y in its look set shuffle_cells for its own surface.
func _added_materials() -> void:
	for n in MaterialLib.ADDED:
		var e: Dictionary = MaterialLib.LIB[n]
		var base: String = e.base
		if mats.has(n) or not mats.has(base):
			continue
		var m: ShaderMaterial = (mats[base] as ShaderMaterial).duplicate()
		var surf: String = e.surface
		if surf != base and surfaces.has(surf):
			apply_surface(m, surf)
			m.set_shader_parameter("shuffle_cells", Vector2.ZERO)
			if surfaces[surf].has("height"):
				m.set_shader_parameter("height_tex", surfaces[surf].height)
			else:
				m.set_shader_parameter("parallax_depth", 0.0)
			if m.get_shader_parameter("detail_grit"):
				m.set_shader_parameter("detail_scale", surfaces[surf].metres / surfaces.grit.metres)
		m.set_shader_parameter("tint", e.tint)
		var look: Dictionary = e.look
		for k in look:
			if k == "shuffle_x":
				m.set_shader_parameter("shuffle_cells", Vector2(look.shuffle_x, look.get("shuffle_y", 1.0)))
			elif k != "shuffle_y":
				m.set_shader_parameter(k, look[k])
		mats[n] = m


func apply_surface(m: ShaderMaterial, name: String) -> void:
	var s: Dictionary = surfaces[name]
	m.set_shader_parameter("albedo_tex", s.albedo)
	m.set_shader_parameter("normal_tex", s.normal)
	m.set_shader_parameter("rough_tex", s.rough)
	m.set_shader_parameter("metres", s.metres)


func surface_material(name: String, extra := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = piece_shader
	apply_surface(m, name)
	for k in extra.keys():
		m.set_shader_parameter(k, extra[k])
	return m


# ------------------------------------------------------------------ light and air
func make_light_and_air() -> void:
	var dir := SUN_DIR.normalized()
	sun = DirectionalLight3D.new()
	sun.light_color = Color8(0xff, 0xee, 0xd8)   # slightly warm afternoon sun, not sunset orange
	# The web version's 4.1 (three.js, physical units) is about 1.3 here: Godot folds the 1/pi of a matte surface into it.
	sun.light_energy = SUN_ENERGY
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	# Shadows cover the block and the street round it in detail: the first split ends about 7 m out (rubble and the
	# street at your feet), the second about 21 m (the near buildings), the third about 55 m (the far side of the
	# block); the last stretches to 140 m and is the only soft one. Past that the far city is pale with distance anyway.
	sun.directional_shadow_max_distance = 140
	sun.directional_shadow_split_1 = 0.05
	sun.directional_shadow_split_2 = 0.15
	sun.directional_shadow_split_3 = 0.4
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	sun.shadow_bias = 0.025
	sun.shadow_normal_bias = 1.0
	sun.shadow_blur = 0.6
	sun.light_angular_distance = 0.3    # crisp edges near a wall, widening with distance, as from the real sun
	# Screen-space contact shadows (Godot 4.8): the thin shadow where a brick or slab meets the ground, which the
	# shadow map is too coarse to draw, so rubble sits on the street instead of hovering over it.
	sun.shadow_contact_shadows_allow = true
	sun.light_volumetric_fog_energy = 0.8   # thinner air, fainter shafts: enough to read, not a glare
	add_child(sun)
	sun.look_at_from_position(dir, Vector3.ZERO, Vector3.UP)

	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("haze", SKY_HORIZON)
	sky_mat.set_shader_parameter("top", SKY_TOP)
	sky_mat.set_shader_parameter("glow", Color8(0xff, 0xf0, 0xd6))
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# Fill light from the sky itself, so the shadows take the sky's cool blue as they do on a clear day, mixed with a
	# little neutral grey for the bounce off the street and the walls (the sky alone turns the shadows too blue).
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.75
	env.ambient_light_color = Color8(0xa8, 0xa6, 0xa0)
	env.ambient_light_energy = AMBIENT
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# AgX keeps bright highlights from clipping to flat white and rolls colour off the way film does.
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = EXPOSURE    # AgX sits darker than the old curve; set so midtones sit in the middle, not mud
	env.tonemap_white = 6.5
	# AgX's own white point: a little under its default 16.3, so sunlit walls reach a clean bright value instead of
	# sitting grey, while the sun's disc and glints still roll off softly.
	env.tonemap_agx_white = 12.0
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.04  # AgX greys colour a little; a touch back, without pushing the warm tones
	# Shading in corners and under things (the web version's GTAO), and light bouncing off nearby walls.
	env.ssao_enabled = true
	env.ssao_radius = 0.8
	env.ssao_intensity = 1.8
	env.ssao_power = 1.5
	env.ssao_detail = 0.6
	env.ssil_enabled = true
	env.ssil_radius = 3.0
	env.ssil_intensity = 0.8
	# Reflections in the wet street and the glass.
	env.ssr_enabled = true
	env.ssr_max_steps = 96
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.25
	# Glow round bright light (the web version's bloom).
	env.glow_enabled = true
	env.glow_intensity = 0.08
	env.glow_strength = 1.0
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	# Distance: a thin cool haze that pales the far side of the city and leaves the block clear. Half of its colour
	# comes from the sky behind (aerial perspective), so far buildings fade towards the blue at the horizon.
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = HAZE
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.12
	env.fog_density = HAZE_FOG
	env.fog_aerial_perspective = 0.5
	env.fog_sky_affect = 0.0
	env.fog_height = 4.0
	env.fog_height_density = 0.004
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# The reflection probes (one in front of each glazed face, see place_probes) are laid out per map.


# ------------------------------------------------------------------ reflections
## Glass doesn't get the screen-space reflections at all (they are drawn for opaque surfaces only), and they could
## only show what is on screen anyway, so a window would reflect nothing but the sky's flat colour and read milky. So
## every glazed face of every building gets a reflection probe of its own: a box over the street in front of it, from
## a metre inside the facade out to the face of the building across the street (or a typical street's width where
## there is none), as long as the face and a few metres past each corner, and a little higher than the taller of the
## two. Box projection makes a reflection land where it would really be: the building across the street is drawn on
## the far wall of the box, at its real distance, so it slides past properly as the camera moves instead of hanging
## at infinity. Each one sees from street level at about the height of the lower windows, rendered once (the walls,
## the street and the sky round it) and again whenever refresh_reflections() is called: after the block is rebuilt
## and once a collapse has come to rest. The engine renders probes that update once one face per frame and one probe
## at a time, so a refresh of all of them is spread over a couple of seconds, never landing in a single frame; they
## are queued with the faces of the building the camera looks at first.
##
## Cost: at most PROBE_MAX probes (the classic block needs 13, a seeded map a few to a dozen), each a 512 px cube in the
## reflection atlas (project.godot: 24 slots, about 17 MB each in half floats with its mip chain, so about 400 MB of
## video memory). Updating one is six renders of the scene within max_distance (shadows on, meshes at a coarser LOD)
## plus the mip filter, one face per frame; nothing at all after that until the next refresh.
const PROBE_MAX := 24
const PROBE_STREET := 22.0      # m: canyon depth in front of a face with nothing across from it
const PROBE_MIN_DEPTH := 8.0
const PROBE_MAX_DEPTH := 34.0
const PROBE_BACK := 2.5         # m the box reaches behind the facade, so even recessed panes sit inside it
const PROBE_SIDE := 4.0         # m the box runs past each corner of the face
const PROBE_BLEND := 1.0        # m over which a probe fades out towards the edges of its box

var probes: Array[ReflectionProbe] = []
## One entry per probe, for checks: {name: the structure's name, normal: the face's outward normal, glass: panes on
## the face, box: the probe's box (AABB, world space), facade: the face's own box (AABB: its panes)}.
var probe_faces: Array = []
var _probe_nudge := false
var _probe_full_until := -1     # drawn frame until which new probes draw in full every frame; -1 once settled
const PROBE_FULL_FRAMES := 3


## Lays out the reflection probes for a map: one in front of each face of each building that carries glass. Called
## whenever the map is built (main.build), it takes away the probes of the map before. focus: the ground position
## (x, z) of the building the camera starts on, whose faces render first.
func place_probes(structures: Array, focus := Vector2.ZERO) -> void:
	for p in probes:
		if is_instance_valid(p):
			p.queue_free()
	probes.clear()
	probe_faces.clear()
	# Every building's box, and what of it stands up as a wall something could be reflected from.
	var boxes: Array = []      # [name, lo, hi, structure]
	for s in structures:
		if s.name == "pole" or s.pieces.is_empty():
			continue
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for q in s.pieces:
			lo = lo.min(q.pos - q.size / 2)
			hi = hi.max(q.pos + q.size / 2)
		boxes.append([s.name, lo, hi, s])
	var walls: Array = []      # footprints tall and broad enough to stand across a street from a face
	for b in boxes:
		var sz: Vector3 = b[2] - b[1]
		if sz.y > 5.0 and sz.x * sz.z > 30.0 and b[0] != "crane":
			walls.append(b)
	var faces: Array = []
	for b in boxes:
		var lo: Vector3 = b[1]
		var hi: Vector3 = b[2]
		for axis in [0, 2]:
			for sgn in [-1.0, 1.0]:
				var face: float = hi[axis] if sgn > 0 else lo[axis]
				# Panes on this face: upright, thin through the face, within two metres of it.
				var n := 0
				var flo := Vector3(INF, INF, INF)
				var fhi := -flo
				for q in b[3].pieces:
					if q.mat != "glass" or q.size[axis] > minf(q.size.y, q.size[2 - axis]):
						continue
					if (q.pos[axis] - face) * sgn < -2.0:
						continue
					n += 1
					flo = flo.min(q.pos - q.size / 2)
					fhi = fhi.max(q.pos + q.size / 2)
				if n == 0:
					continue
				faces.append(_probe_face(b, axis, sgn, face, n, AABB(flo, fhi - flo), walls))
		# How far back into the building each face's box reaches: the rooms behind the glass take their ambient light
		# from the probe whose box they stand in (see below), and a room outside every box is left with what SDFGI
		# gives an enclosed space, next to nothing; so the box runs back through the building, to the middle where
		# the face opposite has glass (and a probe of its own, which takes the other half), else to the back wall.
		var mine := faces.filter(func(f): return f.name == b[0])
		for f in mine:
			var ax := 0 if absf(f.normal.x) > 0.5 else 2
			var sg: float = f.normal[ax]
			var opposite := mine.any(func(o): return o.normal[ax] == -sg)
			var front: float = hi[ax] if sg > 0 else lo[ax]
			var deep: float = (hi[ax] - lo[ax]) * (0.5 if opposite else 1.0)
			var back := front - sg * maxf(deep, PROBE_BACK)
			var box: AABB = f.box
			var blo := box.position
			var bhi := box.end
			if sg > 0:
				blo[ax] = minf(blo[ax], back)
			else:
				bhi[ax] = maxf(bhi[ax], back)
			f.box = AABB(blo, bhi - blo)
	# Too many faces for the atlas: keep the most glazed. Then the building the camera starts on first.
	if faces.size() > PROBE_MAX:
		faces.sort_custom(func(a, b): return a.glass > b.glass)
		faces.resize(PROBE_MAX)
	faces.sort_custom(func(a, b):
		return Vector2(a.box.get_center().x, a.box.get_center().z).distance_to(focus) < Vector2(b.box.get_center().x, b.box.get_center().z).distance_to(focus))
	for f in faces:
		var box: AABB = f.box
		var rp := ReflectionProbe.new()
		rp.name = "Reflections %s %s" % [f.name, _face_name(f.normal)]
		rp.position = box.get_center()
		rp.size = box.size
		rp.origin_offset = f.eye - box.get_center()
		rp.box_projection = true
		rp.interior = false
		rp.enable_shadows = true
		rp.blend_distance = PROBE_BLEND
		# A new probe's cube is black until drawn, and while it is the facades in its box render near black; drawing
		# probes once takes one face a frame, one probe at a time (over a second for a dozen), so a new map's probes
		# draw in full every frame for their first few frames, then only when refreshed (see _settle_probes).
		rp.update_mode = ReflectionProbe.UPDATE_ALWAYS
		rp.max_distance = 300
		rp.mesh_lod_threshold = 4.0
		rp.intensity = 1.0
		# Inside its box a probe replaces the sky's ambient light with its own; disabled would leave the facades it
		# covers with no ambient at all, so it takes the ambient from what it sees.
		rp.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
		add_child(rp)
		probes.append(rp)
		probe_faces.append({"name": f.name, "normal": f.normal, "glass": f.glass, "box": box, "facade": f.facade})
	_probe_full_until = Engine.get_frames_drawn() + PROBE_FULL_FRAMES


## The probe in front of one face: its box over the street and where it sees from (both world space).
func _probe_face(b: Array, axis: int, sgn: float, face: float, panes: int, facade: AABB, walls: Array) -> Dictionary:
	var lo: Vector3 = b[1]
	var hi: Vector3 = b[2]
	var along := 2 - axis
	# Across the street: the nearest wall in front of the face that overlaps it along its length.
	var depth := INF
	var across_h := 0.0
	for w in walls:
		if w[0] == b[0]:
			continue
		var wlo: Vector3 = w[1]
		var whi: Vector3 = w[2]
		if whi[along] < lo[along] - PROBE_SIDE or wlo[along] > hi[along] + PROBE_SIDE:
			continue
		var gap: float = (wlo[axis] - face) if sgn > 0 else (face - whi[axis])
		if gap > 1.0 and gap < depth:
			depth = gap
			across_h = whi.y if gap <= PROBE_MAX_DEPTH else 0.0
	if depth == INF:
		depth = PROBE_STREET
	depth = clampf(depth, PROBE_MIN_DEPTH, PROBE_MAX_DEPTH)
	# The box: from behind the facade out to just short of the face across (so the glass over there is left to its
	# own probe), past each corner, from just under the street to above the taller building.
	var top := clampf(maxf(hi.y, across_h) + 6.0, 14.0, 80.0)
	var a := face - sgn * PROBE_BACK
	var c := face + sgn * (depth - 0.3)
	var blo := Vector3.ZERO
	var bhi := Vector3.ZERO
	blo[axis] = minf(a, c)
	bhi[axis] = maxf(a, c)
	blo[along] = lo[along] - PROBE_SIDE
	bhi[along] = hi[along] + PROBE_SIDE
	blo.y = -1.0
	bhi.y = top
	var box := AABB(blo, bhi - blo)
	# Seen from the street, a little out from the facade, at about the height of the lower windows.
	var eye := Vector3.ZERO
	eye[axis] = face + sgn * minf(depth * 0.4, 8.0)
	eye[along] = (lo[along] + hi[along]) / 2
	eye.y = clampf(hi.y * 0.25, 2.5, 8.0)
	var normal := Vector3.ZERO
	normal[axis] = sgn
	return {"name": b[0], "normal": normal, "glass": panes, "box": box, "eye": eye, "facade": facade}


func _face_name(n: Vector3) -> String:
	if n.x > 0.5:
		return "east"
	if n.x < -0.5:
		return "west"
	return "south" if n.z > 0.5 else "north"


## Puts a new map's probes back to drawing only when refreshed once they've drawn in full for a few frames.
func _settle_probes() -> void:
	if _probe_full_until < 0 or Engine.get_frames_drawn() < _probe_full_until:
		return
	_probe_full_until = -1
	for rp in probes:
		if is_instance_valid(rp):
			rp.update_mode = ReflectionProbe.UPDATE_ONCE


## Draws the reflection probes again (a probe that updates once only renders when something about it changes, so
## each is nudged by a centimetre and back). The engine takes them one at a time, in the order nudged.
func refresh_reflections() -> void:
	_probe_nudge = not _probe_nudge
	for k in probes.size():
		var rp := probes[k]
		if is_instance_valid(rp):
			rp.size = probe_faces[k].box.size + Vector3.ONE * (0.01 if _probe_nudge else 0.0)


## The settings that go beyond the web version: light that bounces round the whole block (SDFGI) and real volumes of
## lit haze, so the sun throws shafts through gaps and the dust of a collapse glows. Off matches the web version.
func set_beyond(on: bool) -> void:
	beyond = on
	env.sdfgi_enabled = on
	if on:
		env.sdfgi_use_occlusion = true
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = Quality.PRESETS[quality].sdfgi_cell
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
		env.sdfgi_energy = 1.0
		env.sdfgi_bounce_feedback = 0.5
		env.ambient_light_energy = AMBIENT_BEYOND
		env.ssil_intensity = 0.5
	else:
		env.ambient_light_energy = AMBIENT
		env.ssil_intensity = 0.8
	env.volumetric_fog_enabled = on
	env.volumetric_fog_density = volume_density
	# The air's own colour is near white, a touch cool, so the sun's shafts read as light and not as orange smoke.
	# The dust pockets round each break (Fx) are fog volumes of their own and keep their own dusty colour.
	env.volumetric_fog_albedo = Color(0.9, 0.93, 0.96)
	env.volumetric_fog_emission = Color(0.012, 0.014, 0.018)  # barely any glow of its own: shafts still read in shadow
	env.volumetric_fog_emission_energy = 1.0
	env.volumetric_fog_anisotropy = 0.3   # 0.65 threw a bright veil over everything when looking towards the sun
	env.volumetric_fog_length = 120   # the spec's 64 m cuts the haze off short of the far buildings
	env.volumetric_fog_detail_spread = 1.8
	env.volumetric_fog_gi_inject = 0.4
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.88
	env.fog_density = HAZE_FOG_BEYOND if on else HAZE_FOG


## The light and air settings that change with the quality preset (see Quality).
func set_quality(name: String) -> void:
	quality = name
	var q: Dictionary = Quality.PRESETS[name]
	volume_density = q.volume_density
	env.ssao_enabled = q.ssao
	env.ssil_enabled = q.ssil
	env.ssr_enabled = q.ssr
	env.ssr_max_steps = q.ssr_steps
	env.glow_intensity = q.glow
	set_beyond(beyond)


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame_draw(dt)
	Perf.add("world.draw", Time.get_ticks_usec() - t0)


func _frame_draw(dt: float) -> void:
	_settle_probes()
	if dust_haze <= 0.0005:
		return
	# Only a faint thickening of the whole sky's haze, gone in well under a minute: the dust a collapse throws up is
	# drawn where it is (Fx's puffs, banks and clouds), not as a fog laid over the whole city. (It was 45 s and up to
	# twice the haze, which read as the whole map going foggy after any blast.)
	dust_haze *= exp(-dt / 18.0)
	env.fog_density = (HAZE_FOG_BEYOND if beyond else HAZE_FOG) * (1.0 + 0.35 * dust_haze)
	env.volumetric_fog_density = volume_density * (1.0 + 0.4 * dust_haze)
	# Dust in the air takes the edge off the sun.
	sun.light_energy = SUN_ENERGY * (1.0 - 0.05 * dust_haze)


# ------------------------------------------------------------------ the ground and what stands round the block
func make_ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(900, 900)
	plane.subdivide_width = 4
	plane.subdivide_depth = 4
	var g := MeshInstance3D.new()
	g.mesh = plane
	var gm := ShaderMaterial.new()
	gm.shader = load("res://shaders/ground.gdshader")
	var s: Dictionary = surfaces.asphalt
	gm.set_shader_parameter("albedo_tex", s.albedo)
	gm.set_shader_parameter("normal_tex", s.normal)
	gm.set_shader_parameter("rough_tex", s.rough)
	gm.set_shader_parameter("metres", s.metres)
	if s.has("height"):
		gm.set_shader_parameter("height_tex", s.height)
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_VALUE_CUBIC
	noise.frequency = 1.0 / 16.0
	noise.fractal_octaves = 1
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	nt.noise = noise
	nt.normalize = true
	gm.set_shader_parameter("puddle_noise", nt)
	g.material_override = gm
	add_child(g)
	ground_mesh = g
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	body.add_child(cs)
	add_child(body)
	ground_body = body
	ground_mat = gm


var ground_body: StaticBody3D
var ground_mat: ShaderMaterial
var ground_mesh: MeshInstance3D     # the street's surface (main.gd hides it for the ground cutaway)
const MAX_PITS := 4

## Digs the map's basement pits (Rect2s, x and z) out of the street: the ground has holes there, drawn and solid, so
## what breaks through a building's lowest floor drops into its basement. With no pits the street is whole.
func dig(pits: Array) -> void:
	for c in ground_body.get_children():
		c.queue_free()
	var holes := PackedVector4Array()
	for k in MAX_PITS:
		holes.append(Vector4(0, 0, 0, 0) if k >= pits.size() else Vector4(pits[k].position.x, pits[k].position.y, pits[k].end.x, pits[k].end.y))
	ground_mat.set_shader_parameter("holes", holes)
	ground_mat.set_shader_parameter("hole_count", mini(pits.size(), MAX_PITS))
	if pits.is_empty():
		var cs := CollisionShape3D.new()
		cs.shape = WorldBoundaryShape3D.new()
		ground_body.add_child(cs)
		return
	# Slabs of ground round the pits, 4 m thick with their tops at street level.
	for r in Generator.subtract_all([Rect2(-450, -450, 900, 900)], pits.slice(0, MAX_PITS)):
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(r.size.x, 4.0, r.size.y)
		cs.shape = box
		cs.position = Vector3(r.position.x + r.size.x / 2, -2.0, r.position.y + r.size.y / 2)
		ground_body.add_child(cs)


var _ps := 4242
func pr() -> float:
	_ps = (_ps * 1664525 + 1013904223) & 0xFFFFFFFF
	return _ps / 4294967296.0


## Paving over the lots the map's buildings stand on (Rect2s on the ground, x and z), and across the square on the
## classic block. Laid again whenever the map changes.
var pavement: MultiMeshInstance3D

func pave(lots: Array, pits: Array = []) -> void:
	if pavement:
		pavement.queue_free()
	lots = Generator.subtract_all(lots, pits)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = lots.size()
	for i in lots.size():
		var r: Rect2 = lots[i]
		var c := Vector3(r.position.x + r.size.x / 2, 0.01 + i * 0.0005, r.position.y + r.size.y / 2)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(r.size.x, 0.02, r.size.y)), c))
		mm.set_instance_color(i, Color.WHITE)
		mm.set_instance_custom_data(i, Color(c.x, c.y, c.z, 0.0))
	pavement = MultiMeshInstance3D.new()
	pavement.multimesh = mm
	pavement.material_override = mats.pavers
	pavement.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pavement)


var trees: Trees
var tree_spots: Array = []
var props: StreetProps


## Puts the street furniture out for a map (see StreetProps.furnish): clear of the buildings, the basement pits, the
## power poles, the hydrants and the trees.
func furnish(structures: Array, pits: Array, poles: Array) -> int:
	var keep_out: Array = pits.duplicate()
	for s in structures:
		if s.name == "pole":
			continue
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in s.pieces:
			lo = lo.min(Vector2(p.pos.x - p.size.x / 2, p.pos.z - p.size.z / 2))
			hi = hi.max(Vector2(p.pos.x + p.size.x / 2, p.pos.z + p.size.z / 2))
		if lo.x < INF:
			keep_out.append(Rect2(lo, hi - lo).grow(1.2))
	var points: Array = poles.duplicate()
	for h in Fx.HYDRANTS:
		points.append(Vector2(h.x, h.z))
	for t in tree_spots:
		points.append(Vector2(t[0].x, t[0].z))
	return props.furnish(keep_out, points)


## The grass verges outside the block: [centre x, centre z, size x, size z] (the dressing grows tufts on them).
const VERGES := [[-46, 0, 14, 90], [48, 0, 14, 90], [-23.5, 40, 33, 12], [25.5, 40, 29, 12], [0, -46, 80, 12]]

func make_scenery() -> void:
	var decor := {}
	var put := func(s: String, x: float, y: float, z: float, sx: float, sy: float, sz: float, rot := 0.0):
		if not decor.has(s):
			decor[s] = []
		decor[s].append([Vector3(x, y, z), Vector3(sx, sy, sz), rot])
	var S: Dictionary = Buildings.SITES
	# White lines on the roads between the lots (the lots' pavement is laid by pave(), for the map in use).
	for k in range(-6, 7):
		put.call("concrete", k * 7, 0.012, -5.5, 3, 0.01, 0.18)
		put.call("concrete", 14.5, 0.012, k * 7, 0.18, 0.01, 3)
	# Grass verges outside the block, trees along them.
	for v in VERGES:
		put.call("grass", v[0], 0.015, v[1], v[2], 0.03, v[3])
	# Street trees in rows along the verges, about ten metres apart, the rows staggered on the wide verges (trees.gd).
	var spots: Array = []
	var row := func(a: Vector2, b: Vector2, gap: float, phase: float):
		var len := a.distance_to(b)
		var n := int(len / gap)
		for k in n + 1:
			var t := (k + phase) / maxf(1.0, n + phase)
			if t > 1.0:
				break
			var p := a.lerp(b, t) + Vector2(pr() - 0.5, pr() - 0.5) * 1.6
			if absf(p.x - S.church.x - 2) < 10 and p.y > 20:
				continue
			spots.append([Vector3(p.x, 0.0, p.y), int(pr() * 64), 0.85 + pr() * 0.35, pr() * TAU])
	row.call(Vector2(-42.6, -40), Vector2(-42.6, 40), 10.0, 0.0)
	row.call(Vector2(-49.5, -40), Vector2(-49.5, 40), 10.0, 0.5)
	row.call(Vector2(44.6, -40), Vector2(44.6, 40), 10.0, 0.0)
	row.call(Vector2(51.5, -40), Vector2(51.5, 40), 10.0, 0.5)
	row.call(Vector2(-40, 39.5), Vector2(40, 39.5), 10.0, 0.25)
	row.call(Vector2(-36, -45), Vector2(36, -45), 10.0, 0.0)
	row.call(Vector2(-36, -49.5), Vector2(36, -49.5), 10.0, 0.5)
	trees = Trees.new()
	# The broad and narrow kinds in runs along a verge, as a street is usually planted, with the odd other one.
	for s2 in spots:
		var p: Vector3 = s2[0]
		var kind := 0 if fposmod(p.x * 0.05 + p.z * 0.031, 1.0) < 0.6 else 1
		if pr() < 0.15:
			kind = 1 - kind
		s2[1] = kind * Trees.VARIANTS + (s2[1] % Trees.VARIANTS)
	for node in trees.plant(spots, mats.tree_bark, mats.tree_leaves):
		add_child(node)
	# A thin static trunk for each, so rubble lands against a tree instead of passing through it.
	var tb := StaticBody3D.new()
	for s2 in spots:
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = trees.shapes[s2[1]].girth * s2[2]
		cyl.height = 4.0
		cs.shape = cyl
		cs.position = s2[0] + Vector3(0, 2.0, 0)
		tb.add_child(cs)
	add_child(tb)
	tree_spots = spots
	props = StreetProps.new()
	props.setup(mats)
	add_child(props)
	# The city beyond, fading into the haze: one merged mesh, outside the play area and out of the physics (Skyline).
	add_child(Skyline.new(HAZE))
	var cube := BoxMesh.new()
	for s in decor.keys():
		var list: Array = decor[s]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = cube
		mm.instance_count = list.size()
		for i in list.size():
			var e: Array = list[i]
			var b := Basis(Vector3.UP, e[2]).scaled(e[1])
			mm.set_instance_transform(i, Transform3D(b, e[0]))
			mm.set_instance_color(i, Color.WHITE)
			mm.set_instance_custom_data(i, Color(e[0].x, e[0].y, e[0].z, 0.0))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mats[s]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if s in ["bark", "leaves"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
