shader_type spatial;
// A street tree's trunk and branches (see trees.gd), wrapped in the painted bark: UV.x goes round the wood and UV.y up
// it, both about 0.6 m to a tile. A greenish film on the shaded side low down, and the bark darker and smoother at
// the foot where it has been rubbed.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(0.9, 0.86, 0.8);
varying vec3 wpos;
varying vec3 wnrm;
varying float tone;
varying float base_y;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	tone = INSTANCE_CUSTOM.w;
	base_y = INSTANCE_CUSTOM.y;
}

void fragment() {
	vec2 uv = UV * vec2(0.6, 0.6);
	vec3 a = texture(albedo_tex, uv).rgb;
	vec4 r = texture(rough_tex, uv);
	float h = wpos.y - base_y;
	// The sun is to the south-west and low; the far side of the trunk, low down, stays damp and green.
	float shade = clamp(dot(wnrm, normalize(vec3(0.35, 0.0, 0.86))), 0.0, 1.0);
	float moss = shade * (1.0 - smoothstep(0.3, 2.2, h)) * 0.55;
	vec3 c = a * tint * (0.9 + tone * 0.2);
	c = mix(c, c * vec3(0.7, 0.9, 0.55), moss);
	ALBEDO = c;
	ROUGHNESS = clamp(r.g, 0.6, 1.0);
	AO = r.b;
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = 1.6;
	SPECULAR = 0.3;
}
