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
	float p = texture(puddle_noise, wpos.xz * 0.22 / 16.0).r * 0.65 + texture(puddle_noise, wpos.xz * 0.9 / 16.0).r * 0.35;
	float wet = smoothstep(0.64, 0.7, p) * wetness;
	float damp = 0.35 * wetness;
	vec3 a = texture(albedo_tex, uv).rgb;
	ALBEDO = a * mix(1.0 - damp * 0.35, 0.55, wet);
	float r = texture(rough_tex, uv).g;
	ROUGHNESS = mix(r * (1.0 - damp * 0.3), 0.04, wet);
	NORMAL_MAP = mix(texture(normal_tex, uv).rgb, vec3(0.5, 0.5, 1.0), wet);
	NORMAL_MAP_DEPTH = 1.2;
	SPECULAR = mix(0.5, 0.7, wet);
}
