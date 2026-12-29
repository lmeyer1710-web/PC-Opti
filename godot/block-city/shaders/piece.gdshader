shader_type spatial;
// Opaque building pieces and scenery boxes. COLOR is a per-piece shade (0.88 to 1.1) or a painted colour.
// INSTANCE_CUSTOM.w is the building's weathering (0.25 to 1, one value per building; 0 for scenery), which also picks
// its slight shift of colour, so two buildings of the same brick don't look poured from one tin.
#include "res://shaders/box_mapped.gdshaderinc"

// Breaking up the repeat. Every surface is one painted tile, so on a long wall the same blotch comes back every few
// metres. Three things hide that, all worked out from where the piece stood (so the pattern stays put on a falling
// piece and reads as one surface across many pieces):
// - anti_tile: a second copy of the texture at another scale and offset, blended in patches (two more samples; only on
//   textures with no regular pattern to misalign: concrete, stone).
// - macro_strength: broad light and dark patches tens of metres across, and a slight warm or cool cast.
// - grime_strength: dirt splashed up the bottom metre or so, rain streaks down walls, dust on the tops of ledges, scaled
//   by the building's weathering.
uniform float anti_tile = 0.0;
uniform float macro_strength = 0.1;
uniform float grime_strength = 0.0;
// metal_map 1 reads metalness from the red channel of rough_tex (bare metal where paint is chipped or scratched)
// instead of the even metallic value.
uniform float metal_map = 0.0;
// Parallax from the height in rough_tex's alpha: deep mortar joints and stone faces shift with the view as real
// relief does. One extra sample, faded out with distance. 0 turns it off.
uniform float parallax_depth = 0.0;
// Rounded arrises. Every piece is a sharp box, which is what makes a building read as a stack of flat boxes. Within
// bevel_width metres of a face's edge the shading normal tips over towards the next face, as on a real arris worn round,
// so a corner, a sill or the end of a beam catches a line of light on one side and falls into shade on the other. Where
// pieces sit flush in one wall the two rounded edges meet as a fine joint, as between panels or blocks. No geometry
// changes and nothing is added to the physics; the band fades out once it is narrower than a pixel. 0 turns it off.
uniform float bevel_width = 0.0;
// Runs of dirty water down a wall from the top of each tall piece (under a sill, a band, a lintel, the parapet's coping)
// and soot from the street in the bottom few metres, both scaled with grime_strength and the building's weathering.
uniform float drip_strength = 1.0;
uniform float soot_strength = 1.0;
// A slight warm or cool cast per piece (a few per cent), so panels and blocks from different batches don't match
// exactly. Works on outdoor surfaces only (those with grime).
uniform float piece_tone = 0.03;

// grain_long: the texture's u runs along the length of each side face (timber, whose painted grain runs along u), so
// a post's grain runs up it instead of round it. gswap is 1 on a side face that was turned that way.
uniform bool grain_long = false;
varying float gswap;

varying vec3 rest_pos;
varying vec3 rest_n;
varying float vsign;
// Where on its own box this point is, in metres from the centre, and half the box's size.
varying vec3 box_p;
varying vec3 box_half;
varying float piece_hash;
// Where the cracks gather on a damaged piece (see PieceWorld.hot_at): -1 for nowhere in particular, else how far along
// its longest side (0 to 1). Packed into INSTANCE_CUSTOM.w above the weathering, as weathering + 2 * (1 + 31 * place).
varying float hot_t;
// A broken end or other mesh drawn on its own rather than as a box from a multimesh (Fragments.local_break): CUSTOM0.xyz
// is where its frame's origin stood as built, for the texture, and CUSTOM0.w is 1. The box-based touches (rounded
// arrises, drips from the top of the box) are left off it. Zero for the pieces themselves.
varying float loose;

void vertex() {
	vec3 sz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec4 custom = INSTANCE_CUSTOM + vec4(CUSTOM0.xyz, 0.0);
	loose = CUSTOM0.w;
	float packed = floor(custom.w * 0.5);
	hot_t = packed >= 1.0 ? (packed - 1.0) / 31.0 : -1.0;
	custom.w -= packed * 2.0;
	buv = box_uv(VERTEX, NORMAL, sz, custom, TANGENT, BINORMAL);
	gswap = 0.0;
	if (grain_long && abs(NORMAL.y) <= 0.5 && sz.y > (abs(NORMAL.x) > 0.5 ? sz.z : sz.x)) {
		// Swap the face's two directions: u now runs up the face and v across it, the same way round as before.
		buv = vec2(-buv.y, -buv.x);
		vec3 t = TANGENT;
		TANGENT = BINORMAL;
		BINORMAL = t;
		gswap = 1.0;
	}
	glow = custom.w;
	rest_pos = VERTEX * sz + custom.xyz;
	rest_n = NORMAL;
	// The texture's rows run against the binormal on walls and with it on floors and roofs (see box_uv).
	vsign = abs(NORMAL.y) > 0.5 ? 1.0 : -1.0;
	box_p = VERTEX * sz;
	box_half = sz * 0.5;
	piece_hash = fract(sin(dot(custom.xyz, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

// Damage (1 minus the instance colour's alpha): 0 untouched, 1 about to give. Cracks open from a little damage up,
// wider and darker as it rises; past about 0.6 the surface spalls in patches. Only worked out on damaged pieces.
uniform float crack_cell = 0.55;   // metres between crack lines
// Brick cracks the way brick does: along the mortar, in steps, following a diagonal through the courses, instead of
// across the bricks. brick_size is one brick and its joint as painted (a 1 m tile of 4 by 16).
uniform bool mortar_cracks = false;
uniform vec2 brick_size = vec2(0.25, 0.0625);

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

// How far into the mortar joint round a cracked brick this point is (0 on the joint's centre line, large inside a
// brick that is not on a crack), for damage dmg.
float mortar_crack(vec2 p, float dmg, float width) {
	float row = floor(p.y / brick_size.y);
	float off = mod(row, 2.0) * 0.5;
	float col = floor(p.x / brick_size.x + off);
	vec2 local = vec2((p.x / brick_size.x + off - col) * brick_size.x, (p.y / brick_size.y - row) * brick_size.y);
	float edge = min(min(local.x, brick_size.x - local.x), min(local.y, brick_size.y - local.y));
	vec2 centre = vec2((col + 0.5 - off) * brick_size.x, (row + 0.5) * brick_size.y);
	float best = 0.0;
	// A crack line through each 1.2 m cell and its neighbours: a diagonal (the way load cracks run through brickwork)
	// through a random point. A brick whose centre lies on it opens all round.
	vec2 cell = floor(centre / 1.2);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 c = cell + vec2(float(i), float(j));
			vec2 h = hash2(c);
			if (hash2(c + 7.0).x > dmg * 1.3) continue;
			float slope = (h.x < 0.5 ? -1.0 : 1.0) * (0.7 + h.y * 0.7);
			vec2 o = (c + hash2(c + 3.1)) * 1.2;
			float d = abs((centre.y - o.y) - slope * (centre.x - o.x)) / sqrt(1.0 + slope * slope);
			best = max(best, 1.0 - step(brick_size.y * 0.95, d));
		}
	}
	return best * (1.0 - smoothstep(width * 0.4, width, edge));
}

float fbm3(vec2 p) {
	return vnoise(p) * 0.5 + vnoise(p * 2.03 + 1.7) * 0.3 + vnoise(p * 4.01 + 3.1) * 0.2;
}

void fragment() {
	float dist = -VERTEX.z;
	vec2 uv = buv;
	if (parallax_depth > 0.0) {
		float fade = 1.0 - smoothstep(6.0, 18.0, dist);
		if (fade > 0.0) {
			vec3 tv = vec3(dot(VIEW, TANGENT), dot(VIEW, BINORMAL), dot(VIEW, NORMAL));
			float h = texture(rough_tex, uv).a;
			vec2 off = tv.xy / max(tv.z, 0.3) * (h - 0.5) * parallax_depth * fade / metres;
			uv += vec2(off.x, off.y * vsign);
		}
	}
	// The rounded arris (see bevel_width): how far into the edge band this point is along each of the face's two axes,
	// in the same order as the face's tangent and binormal (see box_uv), 0 inside the band and 1 on the edge itself.
	vec2 edge = vec2(0.0);
	vec2 edge_side = vec2(0.0);
	if (bevel_width > 0.0 && loose < 0.5) {
		vec3 an = abs(rest_n);
		vec2 p2;
		vec2 h2;
		if (an.x > 0.5) {
			p2 = box_p.zy;
			h2 = box_half.zy;
		} else if (an.y > 0.5) {
			p2 = vec2(box_p.x, -box_p.z);
			h2 = box_half.xz;
		} else {
			p2 = box_p.xy;
			h2 = box_half.xy;
		}
		if (gswap > 0.5) {
			p2 = p2.yx;
			h2 = h2.yx;
		}
		float w = min(bevel_width, min(h2.x, h2.y) * 0.5);
		float px = length(fwidth(p2));
		float fade = 1.0 - smoothstep(w * 0.35, w * 1.2, px);
		if (fade > 0.0) {
			edge = (1.0 - clamp((h2 - abs(p2)) / w, 0.0, 1.0)) * fade;
			edge_side = sign(p2);
			// Tip the normal towards the edge, more steeply the nearer it is, to about 45 degrees on the edge.
			vec2 e2 = edge * edge;
			NORMAL = normalize(NORMAL + (TANGENT * edge_side.x * e2.x + BINORMAL * edge_side.y * e2.y) * 1.1);
		}
	}
	vec3 alb = texture(albedo_tex, uv).rgb;
	vec4 rs = texture(rough_tex, uv);           // metal in red, roughness in green, sky occlusion in blue, height in alpha
	vec3 nm = detailed_normal(normal_tex, uv, dist);
	if (anti_tile > 0.0) {
		float w = smoothstep(0.38, 0.62, fbm3(rest_pos.xz * 0.09 + vec2(rest_pos.y * 0.11, rest_pos.y * 0.07))) * anti_tile;
		if (w > 0.01) {
			vec2 uv2 = uv * 0.71 + vec2(0.37, 0.19);
			alb = mix(alb, texture(albedo_tex, uv2).rgb, w);
			rs = mix(rs, texture(rough_tex, uv2), w);
			nm = mix(nm, texture(normal_tex, uv2).rgb, w);
		}
	}
	float bw = glow;
	vec3 building = bw > 0.0 ? mix(vec3(0.95, 0.98, 1.03), vec3(1.05, 1.0, 0.93), fract(bw * 13.7)) * (0.93 + 0.14 * fract(bw * 29.1)) : vec3(1.0);
	float m = fbm3(rest_pos.xz * 0.045 + vec2(rest_pos.y * 0.03, 0.0));
	float m2 = vnoise(rest_pos.xz * 0.021 + vec2(5.3, rest_pos.y * 0.02));
	vec3 macro = vec3(1.0 + (m - 0.5) * 2.0 * macro_strength) * mix(vec3(0.97, 0.99, 1.03), vec3(1.03, 1.0, 0.96), m2);
	ALBEDO = alb * tint.rgb * COLOR.rgb * building * macro;
	ROUGHNESS = clamp(rs.g * rough_scale, 0.02, 1.0);
	AO = rs.b;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = normal_strength;
	if (grime_strength > 0.0) {
		float wear = bw > 0.0 ? bw : 0.5;
		float across = abs(rest_n.x) > 0.5 ? rest_pos.z : rest_pos.x;
		float upright = 1.0 - step(0.5, abs(rest_n.y));
		// Dirt splashed up from the street, with a ragged top edge.
		float splash = (1.0 - smoothstep(0.1, 1.3 + vnoise(rest_pos.xz * 1.7 + rest_pos.yy) * 0.6, rest_pos.y)) * upright;
		// Rain streaks: thin vertical runs that come and go along the wall.
		float streak = smoothstep(0.62, 0.88, vnoise(vec2(across * 3.3, rest_pos.y * 0.22))) * smoothstep(0.35, 0.7, vnoise(vec2(across * 0.4, rest_pos.y * 0.15 + 2.0))) * upright;
		// Dust and soot settled on the tops of ledges, sills and parapets.
		float settled = step(0.5, rest_n.y) * smoothstep(0.3, 0.7, vnoise(rest_pos.xz * 0.9));
		// Water that runs off the top of a tall piece (a sill wall under its window, a pier under a band, the parapet
		// under its coping) and down the face below, in thin runs of different lengths, darkest just under the top.
		float below = box_half.y - box_p.y;
		float tall = smoothstep(0.45, 0.8, box_half.y * 2.0);
		float run_len = 0.35 + vnoise(vec2(across * 2.1, piece_hash * 17.0)) * 1.4;
		float runs = smoothstep(0.45, 0.8, vnoise(vec2(across * 7.0 + piece_hash * 31.0, below * 0.6)));
		float drip = (1.0 - smoothstep(0.0, run_len, below)) * (runs * 0.8 + 0.2 * (1.0 - smoothstep(0.0, 0.12, below))) * tall * upright * drip_strength * (1.0 - loose);
		float grime = clamp((splash * 0.55 + streak * 0.5 + settled * 0.45 + drip * 0.5) * wear * grime_strength, 0.0, 0.75);
		ALBEDO = mix(ALBEDO, ALBEDO * vec3(0.6, 0.56, 0.5), grime);
		ROUGHNESS = mix(ROUGHNESS, min(1.0, ROUGHNESS + 0.12), grime);
		AO *= 1.0 - grime * 0.15;
		// Soot from the street: a grey film thickest at the foot of the wall and gone by four metres or so, patchy, and
		// heavier on more weathered buildings (above ground only; basement walls never saw traffic).
		float soot = (1.0 - smoothstep(0.3, 3.5 + fbm3(rest_pos.xz * 0.3) * 2.0, rest_pos.y)) * step(-0.2, rest_pos.y);
		soot *= (0.55 + 0.45 * fbm3(vec2(across * 0.7, rest_pos.y * 1.3))) * wear * grime_strength * soot_strength * 0.35;
		ALBEDO = mix(ALBEDO, ALBEDO * vec3(0.66, 0.66, 0.68), soot);
		// The slight cast per piece.
		ALBEDO *= 1.0 + vec3(1.0, 0.2, -0.8) * (piece_hash - 0.5) * 2.0 * piece_tone;
	}
	// A worn arris is a little lighter than the face (rubbed clean, dust caught on it) and rougher.
	float arris = max(edge.x, edge.y);
	ALBEDO *= 1.0 + arris * arris * 0.08;
	ROUGHNESS = min(1.0, ROUGHNESS + arris * 0.08);
	float dmg = 1.0 - COLOR.a;
	if (hot_t >= 0.0 && dmg > 0.02) {
		// Gathered round the spot where it is giving: a third again as cracked there, fading to a quarter a metre or so away.
		vec3 bh = box_half;
		float L = max(bh.x, max(bh.y, bh.z));
		float along = bh.x >= L ? box_p.x : (bh.y >= L ? box_p.y : box_p.z);
		float d = abs(along - (hot_t - 0.5) * 2.0 * L);
		d += (vnoise(rest_pos.xz * 4.0 + rest_pos.yy * 3.0) - 0.5) * 0.25;
		dmg = clamp(dmg * mix(1.35, 0.25, smoothstep(0.1, 1.1, d)), 0.0, 0.92);
	}
	if (dmg > 0.02) {
		vec2 cp = uv * metres / crack_cell;
		// A little wobble so the cracks don't run dead straight.
		cp += vec2(vnoise(cp * 3.1), vnoise(cp * 3.1 + 7.3)) * 0.18;
		float width = mix(0.006, 0.05, dmg);
		float crack;
		if (mortar_cracks) {
			crack = mortar_crack(uv * metres, dmg, mix(0.006, 0.016, dmg));
		} else {
			vec3 ce = crack_edge(cp);
			float open = step(ce.y, dmg * 1.3);
			crack = (1.0 - smoothstep(width * 0.4, width, ce.x)) * open;
		}
		float spall = smoothstep(0.58, 0.64, vnoise(cp * 1.7 + 3.0)) * smoothstep(0.55, 0.95, dmg);
		ALBEDO = mix(ALBEDO, ALBEDO * 0.55 + vec3(0.035), spall);
		ALBEDO *= 1.0 - crack * 0.8;
		ROUGHNESS = mix(ROUGHNESS, 1.0, max(crack, spall * 0.6));
		AO *= 1.0 - crack * 0.85 - spall * 0.25;
		NORMAL_MAP_DEPTH = normal_strength * (1.0 + spall * 1.5);
	}
	METALLIC = mix(metallic, rs.r, metal_map);
	SPECULAR = specular_level;
}
