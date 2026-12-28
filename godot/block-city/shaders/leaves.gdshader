shader_type spatial;
render_mode cull_disabled;
// The trees' leaves (street_props.gd): crossed cards cut out of a painted leaf texture, swaying in the wind more the
// higher and further out they are, and letting the low sun through from behind.
uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float wind = 1.0;
uniform vec3 back_light : source_color = vec3(0.42, 0.5, 0.16);

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float phase = root.x * 0.37 + root.z * 0.23;
	// How far up and out of the trunk this corner sits: the crown moves, the leaves at the ends move most.
	float k = clamp(VERTEX.y / 6.0, 0.0, 1.0) * (0.6 + 0.4 * clamp(length(VERTEX.xz) / 3.0, 0.0, 1.0));
	float sway = sin(TIME * 1.1 + phase) * 0.6 + sin(TIME * 2.3 + phase * 1.7) * 0.25;
	float flutter = sin(TIME * 7.0 + dot(VERTEX, vec3(3.1, 2.3, 4.7))) * 0.03;
	VERTEX.x += (sway * 0.08 * k + flutter) * wind;
	VERTEX.z += (sway * 0.05 * k - flutter) * wind;
	VERTEX.y += flutter * 0.5 * wind;
}

void fragment() {
	vec4 t = texture(leaf_tex, UV);
	ALBEDO = t.rgb * COLOR.rgb;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.7;
	SPECULAR = 0.35;
	BACKLIGHT = back_light;
}
