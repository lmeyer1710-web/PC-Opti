shader_type spatial;
// The street: old asphalt laid by where it is in the world, wet in puddles and damp in between (as the web version's
// wet-ground reflections). Puddles are few, smooth-edged and flat, gathered in the low spots along the kerbs; they are
// only a little darker than the damp asphalt round them and nearly mirror-smooth, so screen-space reflections show
// the buildings in them.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D puddle_noise : filter_linear_mipmap, repeat_enable;
uniform float metres = 4.0;
uniform float wetness = 1.0;
// Basement pits dug out of the street (x0, z0, x1, z1): no ground drawn there.
uniform vec4 holes[4];
uniform int hole_count = 0;
// The kerbs round the block where the verges start (x of the west and east, z of the north and south: street_props.gd),
// where the road falls to its gutters and water gathers.
uniform vec4 kerbs = vec4(-39.0, 41.0, -40.0, 34.0);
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
	// One broad, smooth layer of noise for where the low spots are, and how near the nearest kerb is (within 2.5 m of
	// a kerb, on the road side, puddles are common; out in the road they are rare).
	float p = texture(puddle_noise, wpos.xz * 0.35 / 16.0).r;
	float dk = min(min(abs(wpos.x - kerbs.x), abs(wpos.x - kerbs.y)), min(abs(wpos.z - kerbs.z), abs(wpos.z - kerbs.w)));
	float gutter = 1.0 - smoothstep(0.6, 2.6, dk);
	float wet = smoothstep(0.66, 0.74, p + gutter * 0.22 - 0.12) * wetness;
	float damp = 0.3 * wetness;
	vec3 a = texture(albedo_tex, uv).rgb;
	ALBEDO = a * mix(1.0 - damp * 0.35, 0.8, wet);
	float r = texture(rough_tex, uv).g;
	ROUGHNESS = mix(r * (1.0 - damp * 0.3), 0.03, wet);
	NORMAL_MAP = mix(texture(normal_tex, uv).rgb, vec3(0.5, 0.5, 1.0), wet);
	NORMAL_MAP_DEPTH = 1.2;
	SPECULAR = mix(0.5, 0.7, wet);
}
