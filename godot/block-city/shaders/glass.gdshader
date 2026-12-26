shader_type spatial;
// Window glass: nearly clear and tinted, reflecting the sky. Lit rooms (INSTANCE_CUSTOM.w > 0) glow warm behind it,
// as in the web version where about one window in four has its lights on.
render_mode blend_mix, cull_disabled, depth_draw_opaque;
#include "res://shaders/box_mapped.gdshaderinc"
uniform float opacity = 0.42;
uniform vec3 room_light : source_color = vec3(1.0, 0.78, 0.5);
uniform float room_energy = 1.1;

void vertex() {
	vec3 sz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	buv = box_uv(VERTEX, NORMAL, sz, INSTANCE_CUSTOM, TANGENT, BINORMAL);
	glow = INSTANCE_CUSTOM.w;
}

void fragment() {
	vec3 a = texture(albedo_tex, buv).rgb * tint.rgb;
	float r = texture(rough_tex, buv).g;
	ALBEDO = mix(a, vec3(0.05, 0.045, 0.04), glow > 0.0 ? 0.6 : 0.0);
	ROUGHNESS = clamp(r * rough_scale, 0.02, 1.0);
	METALLIC = metallic;
	SPECULAR = 0.6;
	// A lit room: warm light with a soft falloff towards the edges of the pane, as if from a lamp inside.
	vec2 c = fract(buv * metres * 0.5) - 0.5;
	float lamp = 1.0 - smoothstep(0.1, 0.7, length(c));
	EMISSION = glow * room_light * room_energy * (0.55 + 0.45 * lamp);
	ALPHA = glow > 0.0 ? 0.92 : opacity;
}
