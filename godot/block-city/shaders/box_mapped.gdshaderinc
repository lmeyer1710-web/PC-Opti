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
