shader_type spatial;
// Opaque building pieces and scenery boxes. COLOR is a per-piece shade (0.88 to 1.1) or a painted colour.
#include "res://shaders/box_mapped.gdshaderinc"

void vertex() {
	vec3 sz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	buv = box_uv(VERTEX, NORMAL, sz, INSTANCE_CUSTOM, TANGENT, BINORMAL);
	glow = INSTANCE_CUSTOM.w;
}

void fragment() {
	ALBEDO = texture(albedo_tex, buv).rgb * tint.rgb * COLOR.rgb;
	ROUGHNESS = clamp(texture(rough_tex, buv).g * rough_scale, 0.02, 1.0);
	NORMAL_MAP = texture(normal_tex, buv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	METALLIC = metallic;
	SPECULAR = specular_level;
}
