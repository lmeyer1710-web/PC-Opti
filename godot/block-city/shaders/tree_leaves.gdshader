shader_type spatial;
render_mode cull_disabled;
// A street tree's leaves (see trees.gd): each card is a clump of leaves cut out of a square, with a ragged round outline
// so the cards never show their edges. The leaf shapes are worked out here, so they stay sharp however close you get;
// far off, where single leaves would only flicker, the clump fades to a soft round mass.
// UV2.x is a random number per card, UV2.y how deep in the crown the card sits (0 at the middle, 1 at the edge).
// INSTANCE_CUSTOM.xyz is where the tree stands (its phase in the wind) and .w its tint (0 to 1).
uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 green_dark : source_color = vec3(0.13, 0.2, 0.07);
uniform vec3 green_light : source_color = vec3(0.42, 0.5, 0.17);
uniform vec3 autumn : source_color = vec3(0.55, 0.43, 0.14);
uniform float wind = 1.0;

varying vec2 card;
varying float depth;
varying float tint;
varying float view_dist;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

void vertex() {
	card = UV2;
	depth = UV2.y;
	tint = INSTANCE_CUSTOM.w;
	vec3 at = INSTANCE_CUSTOM.xyz;
	float t = TIME * wind;
	// The whole crown leans a little with the gusts, more the higher up; each card flutters on its own.
	float h = max(VERTEX.y - 2.5, 0.0);
	float gust = sin(t * 0.7 + at.x * 0.13) * 0.6 + sin(t * 1.9 + at.z * 0.21) * 0.25;
	VERTEX.x += gust * 0.012 * h;
	VERTEX.z += gust * 0.008 * h;
	float flutter = sin(t * 5.3 + UV2.x * 40.0 + at.x) * 0.025 * depth;
	VERTEX += NORMAL * flutter;
	view_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

// How much of a leaf covers point q of the card (0 or 1, softened by aa), and which leaf it is.
vec2 leaves(vec2 q, float seed, float aa) {
	vec2 g = q * 4.0;
	vec2 n = floor(g);
	float cover = 0.0;
	float id = 0.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 c = n + vec2(float(i), float(j));
			vec2 r = hash2(c + seed * 91.7);
			vec2 centre = c + 0.2 + r * 0.6;
			// Leaves near the card's edge are left out, more often the further out, so the clump is ragged and round.
			vec2 rel = centre / 4.0 - 0.5;
			if (length(rel) + (r.x - 0.5) * 0.25 > 0.47) continue;
			float ang = r.y * 6.2831 + seed * 3.0;
			vec2 d = g - centre;
			vec2 l = vec2(cos(ang) * d.x + sin(ang) * d.y, -sin(ang) * d.x + cos(ang) * d.y);
			float len = 0.62 + r.x * 0.25;
			float x = l.x / len;
			// A pointed oval: widest a little behind the middle, narrowing to a tip.
			float w = 0.36 * pow(max(1.0 - x * x, 0.0), 0.75) * (1.0 - 0.25 * x);
			float edge = w - abs(l.y);
			float k = smoothstep(-aa, aa, edge) * step(abs(x), 1.0);
			if (k > cover) {
				cover = k;
				id = fract(r.x * 13.1 + r.y * 7.7);
			}
		}
	}
	return vec2(cover, id);
}

void fragment() {
	// The card's normals point out from the crown's middle on both faces, so undo the flip on the back.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	float aa = max(length(fwidth(UV * 4.0)) * 0.7, 0.02);
	vec2 lf = leaves(UV, card.x, aa);
	// Far off, the clump becomes a soft round mass.
	float far = smoothstep(30.0, 80.0, view_dist);
	float disc = smoothstep(0.5, 0.36, length(UV - 0.5) + (hash2(floor(UV * 6.0) + card.x).x - 0.5) * 0.12);
	float alpha = mix(lf.x, disc, far);
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA_ANTIALIASING_EDGE = 0.4;
	float id = mix(lf.y, card.x, far);
	vec3 base = mix(green_dark, green_light, 0.35 + id * 0.5);
	// A tree or two going over to autumn, and a few yellowed leaves on every tree.
	base = mix(base, autumn, smoothstep(0.86, 1.0, tint) * 0.6 + step(0.93, id) * 0.5);
	base *= 0.85 + tint * 0.3;
	vec3 tex = texture(leaf_tex, UV * 0.6 + card.x).rgb;
	ALBEDO = base * (0.75 + tex * 0.9);
	// Inside the crown the leaves are in each other's shade.
	AO = mix(0.35, 1.0, smoothstep(0.2, 1.0, depth));
	AO_LIGHT_AFFECT = 0.4;
	ROUGHNESS = 0.62;
	SPECULAR = 0.35;
	// The low sun shining through from behind.
	BACKLIGHT = ALBEDO * vec3(0.7, 0.85, 0.35) * 0.6;
}
