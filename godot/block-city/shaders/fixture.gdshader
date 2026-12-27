shader_type spatial;
// Light fixtures: a pale metal housing with a diffuser on its underside, which glows while the fixture's circuit has
// power. INSTANCE_CUSTOM.w is how bright it is: 1 lit, 0 dark, in between while it flickers out.
uniform vec3 lamp : source_color = vec3(1.0, 0.87, 0.68);
uniform float energy = 5.0;

varying float glow;
varying vec3 face;

void vertex() {
	glow = INSTANCE_CUSTOM.w;
	face = NORMAL;          // in the fixture's own frame, so the diffuser stays on its underside as it falls
}

void fragment() {
	float diffuser = step(0.5, -face.y);
	ALBEDO = mix(vec3(0.78, 0.78, 0.76), vec3(0.94, 0.94, 0.92), diffuser) * COLOR.rgb;
	ROUGHNESS = mix(0.45, 0.3, diffuser);
	METALLIC = 0.4 * (1.0 - diffuser);
	EMISSION = lamp * energy * glow * mix(0.06, 1.0, diffuser);
}
