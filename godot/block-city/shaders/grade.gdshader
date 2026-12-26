shader_type canvas_item;
// The web version's finishing grade, run on the final picture: pulls the orange haze back a little, cools the shadows
// against it and warms only the brightest light, adds a little contrast, darkens the corners and lays a fine grain.
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float amount = 1.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec3 c0 = texture(screen, SCREEN_UV).rgb;
	vec3 c = c0;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, 0.9);
	float sh = (1.0 - l) * (1.0 - l);
	c *= mix(vec3(1.0), vec3(0.93, 0.99, 1.06), sh);
	c *= mix(vec3(1.0), vec3(1.04, 1.0, 0.95), smoothstep(0.6, 1.0, l));
	c = (c - 0.5) * 1.08 + 0.5;
	vec2 d = SCREEN_UV - 0.5;
	c *= 1.0 - dot(d, d) * 0.55;
	c += (hash(SCREEN_UV * 900.0 + TIME) - 0.5) * 0.025;
	COLOR = vec4(mix(c0, clamp(c, 0.0, 1.0), amount), 1.0);
}
