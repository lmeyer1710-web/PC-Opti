shader_type spatial;
// Opaque building pieces and scenery boxes. COLOR is a per-piece shade (0.88 to 1.1) or a painted colour.
#include "res://shaders/box_mapped.gdshaderinc"

void vertex() {
	vec3 sz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	buv = box_uv(VERTEX, NORMAL, sz, INSTANCE_CUSTOM, TANGENT, BINORMAL);
	glow = INSTANCE_CUSTOM.w;
}

// Damage (1 minus the instance colour's alpha): 0 untouched, 1 about to give. Cracks open from a little damage up,
// wider and darker as it rises; past about 0.6 the surface spalls in patches. Only worked out on damaged pieces.
uniform float crack_cell = 0.55;   // metres between crack lines

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash2(i).x, b = hash2(i + vec2(1, 0)).x, c = hash2(i + vec2(0, 1)).x, d = hash2(i + vec2(1, 1)).x;
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Distance to the nearest edge of a Voronoi pattern (cracks run along the edges), and the cell, for picking which
// cracks have opened yet.
vec3 crack_edge(vec2 x) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	vec2 mg = vec2(0.0);
	vec2 mr = vec2(0.0);
	float md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 r = g + hash2(n + g) - f;
			float d = dot(r, r);
			if (d < md) { md = d; mr = r; mg = g; }
		}
	}
	md = 8.0;
	vec2 other = vec2(0.0);
	for (int j = -2; j <= 2; j++) {
		for (int i = -2; i <= 2; i++) {
			vec2 g = mg + vec2(float(i), float(j));
			vec2 r = g + hash2(n + g) - f;
			if (dot(mr - r, mr - r) > 0.00001) {
				float e = dot(0.5 * (mr + r), normalize(r - mr));
				if (e < md) { md = e; other = n + g; }
			}
		}
	}
	return vec3(md, hash2(n + mg + other).x, 0.0);
}

void fragment() {
	ALBEDO = texture(albedo_tex, buv).rgb * tint.rgb * COLOR.rgb;
	vec3 rs = texture(rough_tex, buv).rgb;     // roughness in green, occlusion of the sky's light in blue
	ROUGHNESS = clamp(rs.g * rough_scale, 0.02, 1.0);
	AO = rs.b;
	NORMAL_MAP = detailed_normal(normal_tex, buv, -VERTEX.z);
	NORMAL_MAP_DEPTH = normal_strength;
	float dmg = 1.0 - COLOR.a;
	if (dmg > 0.02) {
		vec2 cp = buv * metres / crack_cell;
		// A little wobble so the cracks don't run dead straight.
		cp += vec2(vnoise(cp * 3.1), vnoise(cp * 3.1 + 7.3)) * 0.18;
		vec3 ce = crack_edge(cp);
		float width = mix(0.006, 0.05, dmg);
		float open = step(ce.y, dmg * 1.3);
		float crack = (1.0 - smoothstep(width * 0.4, width, ce.x)) * open;
		float spall = smoothstep(0.58, 0.64, vnoise(cp * 1.7 + 3.0)) * smoothstep(0.55, 0.95, dmg);
		ALBEDO = mix(ALBEDO, ALBEDO * 0.55 + vec3(0.035), spall);
		ALBEDO *= 1.0 - crack * 0.8;
		ROUGHNESS = mix(ROUGHNESS, 1.0, max(crack, spall * 0.6));
		AO = rs.b * (1.0 - crack * 0.85 - spall * 0.25);
		NORMAL_MAP_DEPTH = normal_strength * (1.0 + spall * 1.5);
	}
	METALLIC = metallic;
	SPECULAR = specular_level;
}
