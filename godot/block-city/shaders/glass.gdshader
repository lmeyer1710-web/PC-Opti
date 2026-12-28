shader_type spatial;
// Window glass: nearly clear and tinted, reflecting the sky. Lit rooms (INSTANCE_CUSTOM.w > 0) glow warm behind it,
// as in the web version where about one window in four has its lights on.
render_mode blend_mix, cull_disabled, depth_draw_opaque;
#include "res://shaders/box_mapped.gdshaderinc"
uniform float opacity = 0.42;
uniform vec3 room_light : source_color = vec3(1.0, 0.78, 0.5);
uniform float room_energy = 1.1;

varying vec2 cuv;

void vertex() {
	vec3 sz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	buv = box_uv(VERTEX, NORMAL, sz, INSTANCE_CUSTOM, TANGENT, BINORMAL);
	vec3 t2 = TANGENT;
	vec3 b2 = BINORMAL;
	cuv = box_uv(vec3(0.0), NORMAL, sz, INSTANCE_CUSTOM, t2, b2);
	glow = INSTANCE_CUSTOM.w;
}

float h1(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453);
}

// Cracked glass (damage is 1 minus the instance colour's alpha): lines running out from a point where it was hit,
// crossed by a few rings, turning white and rough where the glass is broken. More lines and rings as damage rises.
float glass_cracks(vec2 p, float dmg, vec2 seed) {
	vec2 hit = (vec2(h1(seed), h1(seed + 3.7)) - 0.5) * 0.6;
	vec2 d = p - hit;
	float r = length(d);
	float a = atan(d.y, d.x);
	float n = floor(mix(5.0, 14.0, dmg));
	float spoke = abs(fract(a * n / 6.2832 + h1(seed + 1.1) + sin(r * 7.0) * 0.03) - 0.5) * r * 6.2832 / n;
	float spokes = 1.0 - smoothstep(0.004, 0.012, spoke);
	spokes *= 1.0 - smoothstep(0.25, 0.25 + dmg * 1.8, r);
	float ring = abs(fract(r * 4.5 + h1(seed + 2.3)) - 0.5) / 4.5;
	float rings = (1.0 - smoothstep(0.003, 0.009, ring)) * step(r, dmg * 1.2) * step(0.5, h1(floor(vec2(a * 3.0, r * 4.5)) + seed));
	return max(spokes, rings);
}

void fragment() {
	// No two panes sit exactly in one plane: each is tipped a fraction of a degree its own way (picked from where its
	// centre stood), so a row of windows reflects the sky and the street in slightly broken pieces instead of as one
	// mirror.
	vec2 tip = vec2(h1(cuv * 7.1), h1(cuv * 3.3 + 5.0)) - 0.5;
	NORMAL = normalize(NORMAL + (TANGENT * tip.x + BINORMAL * tip.y) * 0.035);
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
	ALPHA = glow > 0.0 ? 0.78 : opacity;     // a lit room shows a little through: its ceiling light, its walls
	// Glass reflects more and shows less of the room behind it the more steeply it is seen (Fresnel), so a street of
	// windows seen along its length reads as reflections, and one seen face on as dark rooms.
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	ALPHA = mix(ALPHA, 0.9, fres * 0.85);
	SPECULAR = mix(0.6, 1.0, fres);
	float dmg = 1.0 - COLOR.a;
	if (dmg > 0.02) {
		float c = glass_cracks((buv - cuv) * metres, dmg, floor(cuv * 13.0));
		ALBEDO = mix(ALBEDO, vec3(0.85, 0.87, 0.88), c);
		ROUGHNESS = mix(ROUGHNESS, 0.8, c);
		ALPHA = mix(ALPHA, 0.95, c);
		EMISSION *= 1.0 - 0.6 * c;
	}
}
