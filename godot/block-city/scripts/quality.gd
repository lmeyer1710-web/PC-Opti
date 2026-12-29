class_name Quality
## Low, Medium and High: every graphics setting that changes with quality, in one table, so a run can say exactly
## what it was drawn with (the preset goes into every bench record, and a run whose preset changed part way is marked
## so it can't be compared with others). High is the default for now. Values follow the photorealism spec.
##
## Pick one with --preset low|medium|high on the command line, or cycle with F2 while playing.
##
## Where this differs from the spec, on purpose: lit-haze density. The spec's 0.008 / 0.015 / 0.02 turn this
## already-hazy block grey and flat (see block-city-godot/photoreal-1/look-variants.jpg). Dec 28 thinned it again, to a
## clear day: just enough for the sun's shafts and the dust pockets round each break, which are fog volumes of their own.

const ORDER := ["low", "medium", "high"]

const PRESETS := {
	"low": {
		"msaa": Viewport.MSAA_DISABLED,
		"screen_aa": Viewport.SCREEN_SPACE_AA_FXAA,
		"taa": false,
		"shadow_size": 2048,
		"soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		"ssao": true,
		"ssil": false,
		"ssr": false,
		"ssr_steps": 32,
		"volume_density": 0.0008,
		"glow": 0.04,
		"particles": 2000,
		"sdfgi_cell": 0.3,
	},
	"medium": {
		"msaa": Viewport.MSAA_2X,
		"screen_aa": Viewport.SCREEN_SPACE_AA_SMAA,
		"taa": false,
		"shadow_size": 4096,
		"soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
		"ssao": true,
		"ssil": true,
		"ssr": true,
		"ssr_steps": 64,
		"volume_density": 0.001,
		"glow": 0.08,
		"particles": 5000,
		"sdfgi_cell": 0.2,
	},
	"high": {
		"msaa": Viewport.MSAA_4X,
		"screen_aa": Viewport.SCREEN_SPACE_AA_SMAA,
		"taa": false,
		"shadow_size": 8192,
		"soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"ssao": true,
		"ssil": true,
		"ssr": true,
		"ssr_steps": 128,
		"volume_density": 0.001,
		"glow": 0.25,
		"particles": 8000,
		"sdfgi_cell": 0.15,
	},
}


static func valid(name: String) -> bool:
	return PRESETS.has(name)


static func next(name: String) -> String:
	return ORDER[(ORDER.find(name) + 1) % ORDER.size()]


## Sets the window's own settings (anti-aliasing, debanding, shadow map size and softness). The world's light and air
## and the particle budget are set by World.set_quality and Fx.set_budget from the same table.
static func apply_viewport(vp: Viewport, name: String) -> void:
	var q: Dictionary = PRESETS[name]
	vp.msaa_3d = q.msaa
	vp.screen_space_aa = q.screen_aa
	vp.use_taa = q.taa
	vp.use_debanding = true
	RenderingServer.directional_shadow_atlas_set_size(q.shadow_size, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(q.soft_shadows)
	RenderingServer.positional_soft_shadow_filter_set_quality(q.soft_shadows)
