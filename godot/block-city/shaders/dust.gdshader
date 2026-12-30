shader_type spatial;
// A puff of demolition dust facing the camera. Not a round blob: a lumpy, cauliflower-edged billow with folds of its
// own, lit from the sun's side and darker in its thick, self-shadowed middle, glowing a little where the sun is behind
// it. It starts dense and lobed and thins into wisps as it ages (the particle's age, INSTANCE_CUSTOM.y). Fades where
// it meets a wall or the ground so it never shows a hard edge.
//
// All its noise comes from one small tiling texture (billow_tex, made once by Fx) rather than being worked out per
// pixel: a dust cloud is many large overlapping quads, so the cost that matters is per pixel, and a texture read is
// the cheapest noise there is.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled, shadows_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D billow_tex : filter_linear_mipmap, repeat_enable;
// Below 1 the puff is drawn lower than it is wide: the rolling dust along the ground is a flat, wide bank.
uniform float squash = 1.0;
// Metres (at the particle's starting size) the quad is lifted, so a bank sitting on the ground shows above it
// instead of half its height being buried in the street.
uniform float lift = 0.0;
// How far the puff's colour is pulled down in its thick, shaded middle.
uniform float core_shade = 0.3;
// A puff right in front of the camera fades out between these distances (m). From inside a cloud, the puffs nearest
// the eye are each a quad filling the screen, and a few dozen of them drawn over one another were most of the cost of
// a frame full of dust, while what they showed was a flat grey veil: the volumetric fog round the camera already does
// that, and the billows a few metres off are what reads as a dust cloud.
uniform float near_fade_from = 1.2;
uniform float near_fade_to = 4.5;

varying vec3 tint;
varying float alpha;
varying float seed;
varying float life;

float fbm(vec2 uv) {
	return texture(billow_tex, uv).r * 0.6 + texture(billow_tex, uv * 2.03 + 0.37).r * 0.4;
}

void vertex() {
	// Billboard, keeping the particle's own size; its spin goes into the noise, so a squashed bank stays flat.
	float sc = length(MODEL_MATRIX[0].xyz);
	float ang = atan(MODEL_MATRIX[0].y, MODEL_MATRIX[0].x);
	vec4 c = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	MODELVIEW_MATRIX = mat4(vec4(1, 0, 0, 0), vec4(0, 1, 0, 0), vec4(0, 0, 1, 0), c);
	vec2 v = VERTEX.xy;
	v.y = v.y * squash + lift;
	tint = COLOR.rgb;
	// Faded by how far its centre is in front of the camera; a puff wholly faded is folded to a point, so the graphics
	// card draws none of its pixels at all.
	alpha = COLOR.a * smoothstep(near_fade_from, near_fade_to, -c.z);
	VERTEX = vec3(v * sc * step(0.002, alpha), 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	seed = float(INSTANCE_ID % 61) * 0.173 + ang * 0.05;
	life = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	vec2 dir = p / max(length(p), 1e-4);
	// Lobed outline: big bulges round the edge (noise taken along the direction from the centre, so it has no seam),
	// slowly rolling as the puff ages.
	float lobe = texture(billow_tex, dir * 0.23 + vec2(seed, seed * 0.7) + life * 0.05).r;
	float edge = 0.62 + 0.5 * lobe;
	// Outside its lobed edge the puff shows nothing: stop here, before the rest of its texture reads and its lighting
	// (about two pixels in five of every quad).
	if (r >= edge) {
		discard;
	}
	// Folds inside, drifting a little over its life so it churns rather than sits still.
	vec2 q = UV * 0.55 + vec2(seed * 1.9, seed * 1.3) + vec2(life * 0.06, -life * 0.09);
	float n = fbm(q);
	float d = r / edge;
	// Young dust is dense with a crisp lumpy edge; old dust is thin and ragged, eaten away from the edges in.
	float inner = mix(0.3, 0.0, life);
	float shape = 1.0 - smoothstep(inner, 1.0, d);
	shape *= smoothstep(0.05 + 0.3 * life, 0.62, n + 0.4 * (1.0 - d));
	if (shape * alpha < 0.004) {
		discard;
	}
	// Soft against whatever is behind.
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 world = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = -world.z / world.w;
	float soft = clamp((scene_z - (-VERTEX.z)) / 1.2, 0.0, 1.0);
	// Light: a rounded normal for the puff as a whole, bent by the folds (from the slope of the noise), so each bulge
	// catches the sun on one side and shades on the other.
	float e = 0.02;
	vec2 grad = vec2(fbm(q + vec2(e, 0.0)) - n, fbm(q + vec2(0.0, e)) - n) / e;
	NORMAL = normalize(vec3(p.x * 1.3 - grad.x * 0.05, -p.y * 1.3 + grad.y * 0.05, 0.75));
	// Thick middle shaded (light doesn't get through it), thin edges brighter.
	float thick = clamp(1.0 - d, 0.0, 1.0) * (0.5 + 0.5 * n);
	ALBEDO = tint * (0.62 + 0.25 * n) * (1.0 - core_shade * thick * (1.0 - life * 0.5));
	BACKLIGHT = tint * 0.18;
	// A little light bounced about inside the dust, so a cloud in shade is grey-brown, not black smoke, and not white.
	EMISSION = tint * 0.1 * (0.6 + 0.4 * n);
	ALPHA = clamp(shape * alpha * soft, 0.0, 1.0);
}
