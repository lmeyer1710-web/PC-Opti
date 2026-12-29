// Lays a material's painted textures on boxes by their size in metres (the web version's boxMapped "rest" mapping):
// INSTANCE_CUSTOM.xyz is where the box's centre stood before anything moved, so a wall made of many pieces reads as one
// wall, and the texture stays put on a piece when it falls. The box's size is the scale in its instance transform.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float metres = 1.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform float metallic = 0.0;
uniform float normal_strength = 1.2;
uniform float rough_scale = 1.0;
uniform float specular_level = 0.5;
// Close up, a finer copy of the surface's own bumps (the texture again at detail_scale times smaller) so a wall seen from
// a metre away still has grain. It fades out by detail_fade metres away, where it would only shimmer.
uniform float detail_strength = 0.0;
uniform float detail_scale = 14.0;
uniform float detail_fade = 9.0;
// With detail_grit, the detail layer is the painted grit map (fine pits, grains and scratches) instead of the surface's
// own bumps again; detail_scale is then how many grit tiles go across one of the surface's tiles.
uniform sampler2D detail_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool detail_grit = false;

// The painted height alone (red channel, see paint_textures.ts's HEIGHT), for the parallax steps below. Surfaces
// without one leave it white (flat, and the steps stop at once).
uniform sampler2D height_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Parallax occlusion: within parallax_near metres the view ray steps down through the height field up to
// parallax_steps times (fewer seen square on, where the shift is small) and the last two steps are interpolated, so a
// mortar joint or a tie hole is a real recess that hides its own far side; the steps and the depth fade out by
// parallax_far, past which nothing is sampled at all.
uniform float parallax_near = 5.0;
uniform float parallax_far = 16.0;
uniform int parallax_steps = 16;
// Shuffling a patterned surface's tile. Brick, blocks and slabs can't take a second copy of the texture blended over
// the first (the joints would no longer meet), but each unit can read its face from another unit of the tile: every
// brick picks, by where it is in the world, a whole number of bricks across and an even number of courses down to
// borrow from, so the joints and the bond still line up and the same run of shades never comes round twice.
// shuffle_cells is how many units across and courses down one tile holds (0 turns it off); shuffle_bond is how far
// alternate courses are shifted (0.5 for a running bond).
uniform vec2 shuffle_cells = vec2(0.0);
uniform float shuffle_bond = 0.0;
// Broad changes of roughness over tens of metres (a wall polished smoother by rain in one place, duller and dustier
// in another), so a whole face doesn't catch the light as one even sheet. 0 turns it off.
uniform float macro_rough_strength = 0.0;
// The detail layer's second copy: at detail_scale times detail_scale2, turned by detail_turn radians, and blended with
// the first in broad patches. Neither scale is a whole multiple of the other and the turn is not a right angle, so the
// two repeats never fall into step.
uniform float detail_scale2 = 0.43;
uniform float detail_turn = 0.61;

float bm_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float bm_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(bm_hash(i), bm_hash(i + vec2(1.0, 0.0)), f.x), mix(bm_hash(i + vec2(0.0, 1.0)), bm_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Where in the tile this unit borrows its face from (see shuffle_cells). The result jumps at every joint, so sample
// with it through textureGrad and the derivatives of the unshuffled uv, or the joints draw a line of the smallest mip.
vec2 shuffle_uv(vec2 uv) {
	if (shuffle_cells.x <= 0.0) {
		return uv;
	}
	float row = floor(uv.y * shuffle_cells.y);
	float col = floor(uv.x * shuffle_cells.x + mod(row, 2.0) * shuffle_bond);
	vec2 h = vec2(bm_hash(vec2(col, row)), bm_hash(vec2(row + 17.3, col - 5.1)));
	return uv + vec2(floor(h.x * shuffle_cells.x) / shuffle_cells.x, floor(h.y * shuffle_cells.y * 0.5) * 2.0 / shuffle_cells.y);
}

float bm_height(vec2 uv, vec2 dx, vec2 dy) {
	return textureGrad(height_tex, shuffle_uv(uv), dx, dy).r;
}

// The uv the view ray really meets, for a face seen along tv (the view direction in the face's tangent, binormal and
// normal) from dist metres, with relief depth metres deep. vs is the sign of the binormal against the texture's rows
// (see box_uv). The height's middle (0.5) stays where it was drawn, so as the steps fade out with distance the surface
// eases back to the plain texture without a jump.
vec2 parallax_uv(vec2 uv, vec3 tv, float vs, float dist, vec2 dx, vec2 dy, float depth) {
	float fade = 1.0 - smoothstep(parallax_near, parallax_far, dist);
	if (fade <= 0.0 || depth <= 0.0) {
		return uv;
	}
	float tz = max(tv.z, 0.25);
	// The shift across the whole depth, in uv.
	vec2 d = tv.xy / tz * depth * fade / metres;
	d.y *= vs;
	float n = clamp(floor(mix(float(parallax_steps) * 0.3, float(parallax_steps), 1.0 - tz) * mix(0.5, 1.0, fade)), 3.0, 32.0);
	float layer = 1.0 / n;
	vec2 step_uv = d * layer;
	vec2 p = uv + d * 0.5;
	float ld = 0.0;
	float hd = 1.0 - bm_height(p, dx, dy);
	float prev_ld = 0.0;
	float prev_hd = hd;
	for (int i = 0; i < 32; i++) {
		if (ld >= hd || float(i) >= n) {
			break;
		}
		prev_ld = ld;
		prev_hd = hd;
		p -= step_uv;
		ld += layer;
		hd = 1.0 - bm_height(p, dx, dy);
	}
	if (ld <= 0.0) {
		return p;
	}
	// Between the last step above the surface and the first below it, where the ray crossed.
	float above = prev_hd - prev_ld;
	float below = ld - hd;
	return p + step_uv * (below / max(above + below, 1e-5));
}

// A tangent-space normal sampled at r * uv (r as built in detailed_normal_grad, from angle a) turned back into the
// face's own frame: slopes go back through r's transpose.
vec3 bm_turn(vec3 n, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(c * n.x - s * n.y, s * n.x + c * n.y, n.z);
}

// The surface's normal map at suv (its shuffled uv) with the detail layer laid over it, for a surface seen from
// `dist` metres; uv is the unshuffled uv and dx, dy its derivatives.
vec3 detailed_normal_grad(sampler2D tex, vec2 suv, vec2 uv, vec2 dx, vec2 dy, float dist) {
	vec3 base = textureGrad(tex, suv, dx, dy).rgb;
	float k = detail_strength * (1.0 - smoothstep(detail_fade * 0.5, detail_fade, dist));
	if (k <= 0.001) {
		return base;
	}
	vec3 a = base * 2.0 - 1.0;
	vec2 u1 = uv * detail_scale + vec2(0.37, 0.61);
	vec3 b = (detail_grit ? textureGrad(detail_tex, u1, dx * detail_scale, dy * detail_scale).rgb : textureGrad(tex, u1, dx * detail_scale, dy * detail_scale).rgb) * 2.0 - 1.0;
	if (detail_scale2 > 0.0) {
		// The second copy, turned and at another scale, where the broad patches say so.
		float c = cos(detail_turn);
		float s = sin(detail_turn);
		mat2 r = mat2(vec2(c, -s), vec2(s, c));
		float sc = detail_scale * detail_scale2;
		vec2 u2 = r * uv * sc + vec2(0.71, 0.13);
		vec3 b2 = (detail_grit ? textureGrad(detail_tex, u2, r * dx * sc, r * dy * sc).rgb : textureGrad(tex, u2, r * dx * sc, r * dy * sc).rgb) * 2.0 - 1.0;
		b2 = bm_turn(b2, detail_turn);
		float w = smoothstep(0.3, 0.7, bm_noise(uv * 1.7 + vec2(3.1, 7.7)));
		b = normalize(mix(b, b2, w * 0.7 + 0.15));
	}
	// Whiteout blend: add the slopes, multiply the up components.
	vec3 n = normalize(vec3(a.xy + b.xy * k, a.z * mix(1.0, b.z, k)));
	return n * 0.5 + 0.5;
}

// The surface's normal map with the detail layer laid over it, for a surface seen from `dist` metres.
vec3 detailed_normal(sampler2D tex, vec2 uv, float dist) {
	return detailed_normal_grad(tex, uv, uv, dFdx(uv), dFdy(uv), dist);
}

// A multiplier for roughness from where the surface stood (see macro_rough_strength).
float macro_rough(vec3 p) {
	if (macro_rough_strength <= 0.0) {
		return 1.0;
	}
	float m = bm_noise(p.xz * 0.06 + vec2(p.y * 0.05, 1.3)) * 0.65 + bm_noise(p.xz * 0.19 + vec2(4.7, p.y * 0.17)) * 0.35;
	return 1.0 + (m - 0.5) * 2.0 * macro_rough_strength;
}

varying vec2 buv;
varying float glow;

vec2 box_uv(vec3 vertex, vec3 normal, vec3 sz, vec4 custom, inout vec3 tangent, inout vec3 binormal) {
	vec2 uv;
	vec3 lp = vertex * sz + custom.xyz;
	vec3 an = abs(normal);
	if (an.x > 0.5) {
		uv = vec2(lp.z, lp.y);
		tangent = vec3(0.0, 0.0, 1.0);
		binormal = vec3(0.0, 1.0, 0.0);
	} else if (an.y > 0.5) {
		uv = vec2(lp.x, lp.z);
		tangent = vec3(1.0, 0.0, 0.0);
		binormal = vec3(0.0, 0.0, -1.0);
	} else {
		uv = vec2(lp.x, lp.y);
		tangent = vec3(1.0, 0.0, 0.0);
		binormal = vec3(0.0, 1.0, 0.0);
	}
	// Godot's texture rows run down; the web version's run up.
	return vec2(uv.x, -uv.y) / metres;
}
