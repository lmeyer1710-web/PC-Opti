shader_type spatial;
render_mode cull_disabled;
// A timber sliver: shaders/chip.gdshader with the grain along it, no specks, and both sides drawn.
// Chips, grit and slivers thrown out of a break (Fx's particle systems). Their colour is the particle's (the family's
// tint, a shade lighter or darker each); on its own that reads as smooth painted plastic, so the surface is broken up
// here as the material's inside is: sand grains and dark aggregate specks in concrete and stone, fired-clay specks in
// brick, fibres along a timber sliver. All of it from where on its own small mesh a point is and which particle it is,
// so each chip keeps its own pattern as it tumbles. Cheap: a few noise lookups on objects a few centimetres across.
uniform float grain = 1.0;          // how strongly the specks stand out
uniform float specks = 0.0;         // no aggregate in timber
uniform float fibres = 1.0;         // grain along the sliver (its x)
uniform float rough = 0.9;

varying vec3 lp;
varying float seed;

void vertex() {
	lp = VERTEX;
	seed = fract(float(INSTANCE_ID) * 0.6180339);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

float vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash33(i).x, b = hash33(i + vec3(1, 0, 0)).x, c = hash33(i + vec3(0, 1, 0)).x, d = hash33(i + vec3(1, 1, 0)).x;
	float e = hash33(i + vec3(0, 0, 1)).x, g = hash33(i + vec3(1, 0, 1)).x, h = hash33(i + vec3(0, 1, 1)).x, k = hash33(i + vec3(1, 1, 1)).x;
	return mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y), mix(mix(e, g, f.x), mix(h, k, f.x), f.y), f.z);
}

void fragment() {
	vec3 q = lp + seed * 13.7;
	vec3 sq = mix(vec3(1.0), vec3(0.05, 1.0, 1.0), fibres);
	float n = vnoise3(q * sq * 160.0) * 0.6 + vnoise3(q * sq * 380.0 + 4.1) * 0.4;
	vec3 c = COLOR.rgb * (0.84 + (n - 0.5) * 0.5 * grain);
	float dark = smoothstep(0.7, 0.78, vnoise3(q * 230.0 + 2.7)) * specks;
	c *= 1.0 - dark * 0.45;
	ALBEDO = c;
	ROUGHNESS = rough;
	// Each facet a touch different in how much light it gets, as a rough broken face is (the chips are flat-shaded).
	AO = 0.82 + 0.18 * n;
}
