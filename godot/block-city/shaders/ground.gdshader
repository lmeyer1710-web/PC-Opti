shader_type spatial;
// The street: old asphalt laid by where it is in the world, wet in puddles and damp in between (as the web version's
// wet-ground reflections). Puddles are smooth and dark, so screen-space reflections show the buildings in them.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D puddle_noise : filter_linear_mipmap, repeat_enable;
// The painted height (red), for parallax occlusion: the stones stand proud of the worn binder and a crack is a real
// groove. Up to parallax_steps steps within parallax_near metres, none past parallax_far; under standing water the
// relief is filled in, so there are none there either.
uniform sampler2D height_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float parallax_depth = 0.012;
uniform float parallax_near = 4.0;
uniform float parallax_far = 14.0;
uniform int parallax_steps = 16;
// Breaking up the repeat: a second copy of the asphalt, turned and at another scale, blended in broad patches (the
// road has no pattern for it to misalign), and broad patches of newer, darker and smoother surface and older, paler and
// rougher, tens of metres across.
uniform float anti_tile = 1.0;
uniform float macro_strength = 0.12;
uniform float metres = 4.0;
uniform float wetness = 1.0;
// Basement pits dug out of the street (x0, z0, x1, z1): no ground drawn there.
uniform vec4 holes[4];
uniform int hole_count = 0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 0.0, -1.0);
}

// The uv the view ray meets in the height field (see box_mapped.gdshaderinc's parallax_uv, which this follows; the
// road's binormal runs with the texture's rows).
vec2 ground_parallax(vec2 uv, vec3 tv, float dist, float depth, vec2 dx, vec2 dy) {
	float fade = 1.0 - smoothstep(parallax_near, parallax_far, dist);
	if (fade <= 0.0 || depth <= 0.0) {
		return uv;
	}
	float tz = max(tv.z, 0.25);
	vec2 d = tv.xy / tz * depth * fade / metres;
	float n = clamp(floor(mix(float(parallax_steps) * 0.3, float(parallax_steps), 1.0 - tz) * mix(0.5, 1.0, fade)), 3.0, 32.0);
	float layer = 1.0 / n;
	vec2 step_uv = d * layer;
	vec2 p = uv + d * 0.5;
	float ld = 0.0;
	float hd = 1.0 - textureGrad(height_tex, p, dx, dy).r;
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
		hd = 1.0 - textureGrad(height_tex, p, dx, dy).r;
	}
	if (ld <= 0.0) {
		return p;
	}
	float above = prev_hd - prev_ld;
	float below = ld - hd;
	return p + step_uv * (below / max(above + below, 1e-5));
}

void fragment() {
	for (int k = 0; k < hole_count; k++) {
		vec4 h = holes[k];
		if (wpos.x > h.x && wpos.x < h.z && wpos.z > h.y && wpos.z < h.w) {
			discard;
		}
	}
	vec2 uv0 = vec2(wpos.x, -wpos.z) / metres;
	vec2 dx = dFdx(uv0);
	vec2 dy = dFdy(uv0);
	float low = texture(puddle_noise, wpos.xz * 0.07 / 16.0 + vec2(0.31, 0.17)).r;
	float p = texture(puddle_noise, wpos.xz * 0.45 / 16.0).r * 0.85 + texture(puddle_noise, wpos.xz * 1.6 / 16.0).r * 0.15;
	p += (low - 0.6) * 0.3;
	// Standing water fills the relief in, so the steps are skipped under a puddle.
	float flood = smoothstep(0.73, 0.775, p) * wetness;
	vec3 tv = vec3(dot(VIEW, TANGENT), dot(VIEW, BINORMAL), dot(VIEW, NORMAL));
	vec2 uv = ground_parallax(uv0, tv, -VERTEX.z, parallax_depth * (1.0 - flood), dx, dy);
	vec3 a = textureGrad(albedo_tex, uv, dx, dy).rgb;
	vec4 rs = textureGrad(rough_tex, uv, dx, dy);
	vec3 nm = textureGrad(normal_tex, uv, dx, dy).rgb;
	if (anti_tile > 0.0) {
		// The second copy: turned 0.83 rad and 0.61 times the scale, so its repeat never lines up with the first's.
		float w = smoothstep(0.35, 0.65, texture(puddle_noise, wpos.xz * 0.11 / 16.0 + vec2(0.71, 0.43)).r) * anti_tile;
		if (w > 0.01) {
			float c = cos(0.83);
			float s = sin(0.83);
			mat2 r = mat2(vec2(c, -s), vec2(s, c));
			vec2 uv2 = r * uv * 0.61 + vec2(0.29, 0.57);
			vec2 dx2 = r * dx * 0.61;
			vec2 dy2 = r * dy * 0.61;
			a = mix(a, textureGrad(albedo_tex, uv2, dx2, dy2).rgb, w);
			rs = mix(rs, textureGrad(rough_tex, uv2, dx2, dy2), w);
			// Turn the second copy's slopes back into the road's frame (through r's transpose).
			vec3 n2 = textureGrad(normal_tex, uv2, dx2, dy2).rgb * 2.0 - 1.0;
			n2 = vec3(c * n2.x - s * n2.y, s * n2.x + c * n2.y, n2.z);
			nm = mix(nm, n2 * 0.5 + 0.5, w);
		}
	}
	// Newer and older patches of surface: newer is darker, a little warmer and smoother.
	float age = smoothstep(0.25, 0.75, low * 0.6 + texture(puddle_noise, wpos.xz * 0.025 / 16.0 + vec2(0.13, 0.89)).r * 0.4);
	a *= mix(vec3(0.9, 0.9, 0.92), vec3(1.06, 1.05, 1.02), age) * (1.0 + (age - 0.5) * macro_strength);
	rs.g = clamp(rs.g * (1.0 + (age - 0.5) * macro_strength * 1.2), 0.05, 1.0);
	// Where water lies: puddles only gather in a few low patches of the street (the slow noise picks them), so most of
	// the road is damp but not flooded. Their edges follow the stones of the asphalt (the painted height), so a
	// puddle's rim is ragged at the scale of the aggregate, not a smooth blob, and round each one is a darker ring of
	// wet road that has not dried yet.
	p += (rs.a - 0.5) * 0.05;
	float wet = smoothstep(0.765, 0.775, p) * wetness;
	float rim = smoothstep(0.72, 0.765, p) * wetness;
	float damp = 0.3 * wetness;
	// Wet asphalt goes darker and a little more saturated; standing water darker still, but the road shows through it.
	vec3 dampened = a * (1.0 - damp * 0.3);
	vec3 soaked = pow(a, vec3(1.15)) * 0.72;
	ALBEDO = mix(mix(dampened, soaked, rim), soaked * 0.85, wet);
	float r = rs.g;
	ROUGHNESS = mix(mix(r * (1.0 - damp * 0.3), r * 0.55, rim), 0.03, wet);
	NORMAL_MAP = mix(nm, vec3(0.5, 0.5, 1.0), wet * 0.95);
	// The stones stand only a millimetre or two proud of the binder: enough to catch the low sun, not a field of bumps.
	NORMAL_MAP_DEPTH = 0.9;
	AO = mix(rs.b, 1.0, wet);
	SPECULAR = mix(0.5, 0.65, max(wet, rim * 0.5));
}
