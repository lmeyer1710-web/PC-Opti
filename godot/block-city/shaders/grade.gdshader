shader_type canvas_item;
// The finishing grade, run on the final picture: neutral, with no colour cast of its own (it once pulled an orange
// haze back; with clear air there is none to pull). It adds a little contrast round the middle grey, darkens the
// corners slightly and lays a fine grain.
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float amount = 1.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec3 c0 = texture(screen, SCREEN_UV).rgb;
	vec3 c = c0;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	// Contrast as a gentle S round middle grey, applied to brightness so colours keep their hue.
	float l2 = clamp(l, 0.0, 1.0);
	float s_curve = l2 - 0.03 * sin(6.2831853 * l2);
	c *= (l > 0.0005) ? s_curve / l : 1.0;
	vec2 d = SCREEN_UV - 0.5;
	c *= 1.0 - dot(d, d) * 0.35;
	c += (hash(SCREEN_UV * 900.0 + TIME) - 0.5) * 0.025;
	COLOR = vec4(mix(c0, clamp(c, 0.0, 1.0), amount), 1.0);
}
