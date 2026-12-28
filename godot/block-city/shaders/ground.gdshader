shader_type spatial;
// The street: old asphalt laid by where it is in the world, wet in puddles and damp in between (as the web version's
// wet-ground reflections). Puddles are smooth and dark, so screen-space reflections show the buildings in them.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D puddle_noise : filter_linear_mipmap, repeat_enable;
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

void fragment() {
	for (int k = 0; k < hole_count; k++) {
		vec4 h = holes[k];
		if (wpos.x > h.x && wpos.x < h.z && wpos.z > h.y && wpos.z < h.w) {
			discard;
		}
	}
	vec2 uv = vec2(wpos.x, -wpos.z) / metres;
	vec3 a = texture(albedo_tex, uv).rgb;
	vec4 rs = texture(rough_tex, uv);
	// Where water lies: puddles only gather in a few low patches of the street (the slow noise picks them), so most of
	// the road is damp but not flooded. Their edges follow the stones of the asphalt (the painted height), so a
	// puddle's rim is ragged at the scale of the aggregate, not a smooth blob, and round each one is a darker ring of
	// wet road that has not dried yet.
	float low = texture(puddle_noise, wpos.xz * 0.07 / 16.0 + vec2(0.31, 0.17)).r;
	float p = texture(puddle_noise, wpos.xz * 0.45 / 16.0).r * 0.85 + texture(puddle_noise, wpos.xz * 1.6 / 16.0).r * 0.15;
	p += (low - 0.6) * 0.3 + (rs.a - 0.5) * 0.05;
	float wet = smoothstep(0.765, 0.775, p) * wetness;
	float rim = smoothstep(0.72, 0.765, p) * wetness;
	float damp = 0.3 * wetness;
	// Wet asphalt goes darker and a little more saturated; standing water darker still, but the road shows through it.
	vec3 dampened = a * (1.0 - damp * 0.3);
	vec3 soaked = pow(a, vec3(1.15)) * 0.72;
	ALBEDO = mix(mix(dampened, soaked, rim), soaked * 0.85, wet);
	float r = rs.g;
	ROUGHNESS = mix(mix(r * (1.0 - damp * 0.3), r * 0.55, rim), 0.03, wet);
	NORMAL_MAP = mix(texture(normal_tex, uv).rgb, vec3(0.5, 0.5, 1.0), wet * 0.95);
	NORMAL_MAP_DEPTH = 1.2;
	AO = mix(rs.b, 1.0, wet);
	SPECULAR = mix(0.5, 0.65, max(wet, rim * 0.5));
}
