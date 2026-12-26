shader_type sky;
// The sky of the web version: haze at the horizon running to a pale warm blue overhead, with the low sun's glow in it.
uniform vec3 haze : source_color = vec3(0.788, 0.678, 0.525);
uniform vec3 top : source_color = vec3(0.498, 0.576, 0.651);
uniform vec3 glow : source_color = vec3(1.0, 0.886, 0.69);
uniform float energy = 1.0;
uniform float sun_energy = 14.0;

void sky() {
	vec3 d = EYEDIR;
	float up = max(0.0, d.y);
	vec3 c = mix(haze, top, pow(up, 0.55));
	float s = max(0.0, dot(d, LIGHT0_DIRECTION));
	c = mix(c, glow, pow(s, 12.0) * 0.9 + pow(s, 3.0) * 0.15);
	// The sun's disc (about 1.4 degrees across, as the web version's), soft at the rim.
	float disc = smoothstep(0.99965, 0.99985, s);
	c += vec3(1.0, 0.95, 0.82) * disc * sun_energy;
	// Below the horizon the haze darkens a little towards the ground.
	if (d.y < 0.0) c = mix(haze, haze * 0.7, clamp(-d.y * 3.0, 0.0, 1.0));
	COLOR = c * energy;
}
