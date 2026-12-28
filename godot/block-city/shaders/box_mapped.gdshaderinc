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

// The surface's normal map with the detail layer laid over it, for a surface seen from `dist` metres.
vec3 detailed_normal(sampler2D tex, vec2 uv, float dist) {
	vec3 base = texture(tex, uv).rgb;
	float k = detail_strength * (1.0 - smoothstep(detail_fade * 0.5, detail_fade, dist));
	if (k <= 0.001) {
		return base;
	}
	vec3 a = base * 2.0 - 1.0;
	vec3 b = (detail_grit ? texture(detail_tex, uv * detail_scale + vec2(0.37, 0.61)).rgb : texture(tex, uv * detail_scale + vec2(0.37, 0.61)).rgb) * 2.0 - 1.0;
	// Whiteout blend: add the slopes, multiply the up components.
	vec3 n = normalize(vec3(a.xy + b.xy * k, a.z * mix(1.0, b.z, k)));
	return n * 0.5 + 0.5;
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
