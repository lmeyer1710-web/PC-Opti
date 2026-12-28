shader_type spatial;
// The city beyond the block (scripts/skyline.gd): plain walls with rows of windows painted on, a few of them lit, and
// everything fading towards the haze the farther off it stands. UV is where on the wall a point is in metres (along,
// up from the box's foot), UV2 the building's storey height and window spacing, COLOR's alpha 1 on walls with windows.
uniform vec3 haze : source_color = vec3(0.722, 0.784, 0.855);
uniform float fade_near = 90.0;
uniform float fade_far = 320.0;
uniform float lit_share = 0.1;          // windows with their lights on
uniform vec3 room_light : source_color = vec3(1.0, 0.76, 0.48);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float h1(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453);
}

void fragment() {
	vec3 wall = COLOR.rgb;
	vec3 col = wall;
	float rough = 0.85;
	float spec = 0.3;
	vec3 emit = vec3(0.0);
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	if (COLOR.a > 0.5) {
		float storey = UV2.x;
		float bay = UV2.y;
		vec2 cell = vec2(UV.x / bay, UV.y / storey);
		vec2 id = floor(cell);
		vec2 f = fract(cell);
		// A window in each bay of each storey, above the ground floor, with a band of wall between the rows. Edges are
		// softened by the pixel's footprint so the far rows blur into a tone instead of shimmering.
		vec2 fw = fwidth(cell) * 0.8;
		float wx = smoothstep(0.18 - fw.x, 0.18 + fw.x, f.x) * (1.0 - smoothstep(0.82 - fw.x, 0.82 + fw.x, f.x));
		float wy = smoothstep(0.3 - fw.y, 0.3 + fw.y, f.y) * (1.0 - smoothstep(0.85 - fw.y, 0.85 + fw.y, f.y));
		float win = wx * wy * step(1.0, id.y);
		// The ground floor: shopfronts, a darker band of glass most of the way up.
		float shop = (1.0 - step(1.0, id.y)) * smoothstep(0.1, 0.12, f.y) * (1.0 - smoothstep(0.72, 0.74, f.y));
		win = max(win, shop * step(0.12, f.x) * (1.0 - step(0.95, f.x)));
		vec2 key = id + vec2(storey * 37.1, bay * 91.7) + floor(wpos.xz * 0.02);
		float r = h1(key);
		// Glass: dark, a little blue, catching the sky; now and then a blind pulled half down.
		vec3 glass = mix(vec3(0.08, 0.1, 0.12), vec3(0.2, 0.22, 0.24), h1(key + 4.1));
		glass = mix(glass, wall * 0.8, step(0.85, h1(key + 7.3)) * step(0.55, f.y));
		col = mix(wall, glass, win);
		rough = mix(rough, 0.15, win);
		spec = mix(spec, 0.6, win);
		// A lit room: warm, brighter towards the top of the window where the ceiling light is.
		float lit = step(r, lit_share) * win;
		emit = room_light * lit * (0.35 + 0.4 * f.y) * (0.6 + 0.8 * h1(key + 2.2));
		// Each storey's slab edge reads as a faint line.
		col *= 1.0 - 0.12 * (1.0 - smoothstep(0.0, 0.05 + fw.y, f.y)) * (1.0 - win);
	}
	// The air between: the farther the building, the more of it is haze, and the less of its detail shows.
	float k = smoothstep(fade_near, fade_far, dist);
	ALBEDO = mix(col, haze, k * 0.5);   // clearer air (Dec 28; was 0.7)
	ROUGHNESS = rough;
	SPECULAR = spec * (1.0 - k);
	EMISSION = emit * (1.0 - k * 0.6);
}
