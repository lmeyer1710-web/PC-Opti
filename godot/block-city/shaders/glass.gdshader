shader_type spatial;
// Window glass: clear, faintly tinted and dim, so the rooms behind it (their partitions, ceilings, furniture and light
// fixtures) show through, and reflecting the sky more the more steeply it is seen. A lit room (INSTANCE_CUSTOM.w > 0,
// set by wiring.gd) is lit by its own fixtures and the real lights among them, not by the pane: close to, the glass
// only takes a soft warm cast that falls off from the head of the window downwards. Farther off, where the real room
// is a few pixels, an imagined room behind the pane (interior mapping: walls, floor and ceiling lit from a lamp in the
// middle of its ceiling) stands in for it, so a lit window still reads as a room and not a flat cream panel.
// The reflection (from the street's reflection probes, world.place_probes, or the sky) is added at full strength over
// what shows through: premultiplied blending, so only the glass's own faint diffuse and the rooms' light are scaled by
// how much of the pane is "there" (ALPHA). With plain alpha blending the reflection was scaled down with the rest, to
// a fifth face on, and the glass read as a milky grey sheet. Transparent surfaces get no screen-space reflections, so
// the probes are what a window shows.
render_mode blend_premul_alpha, cull_disabled, depth_draw_opaque;
#include "res://shaders/box_mapped.gdshaderinc"
uniform float opacity = 0.2;
uniform vec3 room_light : source_color = vec3(1.0, 0.78, 0.5);
uniform float room_energy = 1.6;
uniform float near_cast = 0.25;            // strength of the warm cast on lit glass seen close to
uniform float room_from = 18.0;            // m: the imagined room fades in from here...
uniform float room_full = 45.0;            // ...and has fully taken over here
uniform float glass_rough_min = 0.02;      // polished float glass: a near-perfect mirror...
uniform float glass_rough_max = 0.05;      // ...a little softer where the painted roughness map has dirt and wear
uniform float glass_specular = 0.7;        // F0 seen face on (0.5 is the usual 4%); rises to 1 at grazing angles

varying vec2 cuv;
varying vec3 lpos;      // this point of the pane in its own frame, metres from its centre
varying vec3 lcam;      // the camera in the same frame
varying vec3 psize;     // the pane's size, metres

void vertex() {
	vec3 sz = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	buv = box_uv(VERTEX, NORMAL, sz, INSTANCE_CUSTOM, TANGENT, BINORMAL);
	vec3 t2 = TANGENT;
	vec3 b2 = BINORMAL;
	cuv = box_uv(vec3(0.0), NORMAL, sz, INSTANCE_CUSTOM, t2, b2);
	glow = INSTANCE_CUSTOM.w;
	lpos = VERTEX * sz;
	lcam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz * sz;
	psize = sz;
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

// The imagined room behind a pane `w` wide and `h` high: a ray from point p on the pane (x along, y up, z = 0) going
// d (d.z > 0, into the room). Returns the light reaching the eye from where the ray meets the room's walls, floor or
// ceiling, lit from a lamp under the middle of its ceiling. seed picks the room's depth, colours and furnishing.
vec3 room(vec3 p, vec3 d, float w, float h, float seed) {
	float hw = w * 0.5 + 0.8 + h1(vec2(seed, 1.0)) * 1.2;
	float fl = -h * 0.5 - 0.9;                    // floor: sills stand about 0.9 m up
	float ce = h * 0.5 + 0.35;                    // ceiling, a little above the window head
	float dep = 3.5 + h1(vec2(seed, 2.0)) * 3.0;
	float tx = ((d.x > 0.0 ? hw : -hw) - p.x) / (abs(d.x) > 1e-4 ? d.x : 1e-4);
	float ty = ((d.y > 0.0 ? ce : fl) - p.y) / (abs(d.y) > 1e-4 ? d.y : 1e-4);
	float tz = dep / max(d.z, 1e-4);
	float t = min(tx, min(ty, tz));
	vec3 q = p + d * t;
	vec3 lamp = vec3(0.0, ce - 0.1, dep * 0.45);
	vec3 wallc = mix(vec3(0.62, 0.57, 0.5), vec3(0.5, 0.52, 0.5), h1(vec2(seed, 3.0)));
	vec3 c;
	float face;
	if (t == ty && d.y > 0.0) {
		c = vec3(0.7, 0.69, 0.66);                // ceiling tiles: lit only by what the floor throws back
		face = 0.25;
	} else if (t == ty) {
		c = mix(vec3(0.3, 0.22, 0.15), vec3(0.28, 0.28, 0.3), h1(vec2(seed, 4.0)));   // timber floor or carpet
		face = 1.0;
	} else if (t == tz) {
		c = wallc;
		face = 0.75;
		// Something standing against the back wall (a cupboard, a sofa, a desk): darker, a band above the floor.
		float x0 = (h1(vec2(seed, 5.0)) - 0.5) * hw;
		float top = fl + 0.75 + h1(vec2(seed, 6.0)) * 1.1;
		if (abs(q.x - x0) < 0.5 + h1(vec2(seed, 7.0)) * 0.9 && q.y < top) {
			c = mix(vec3(0.2, 0.15, 0.11), vec3(0.32, 0.3, 0.28), h1(vec2(seed, 8.0)));
		}
	} else {
		c = wallc * 0.92;
		face = 0.6;
	}
	float r = length(q - lamp);
	float light = face / (1.0 + 0.18 * r * r);
	return c * light;
}

void fragment() {
	// No two panes sit exactly in one plane: each is tipped a fraction of a degree its own way (picked from where its
	// centre stood), so a row of windows reflects the sky and the street in slightly broken pieces instead of as one
	// mirror.
	vec2 tip = vec2(h1(cuv * 7.1), h1(cuv * 3.3 + 5.0)) - 0.5;
	NORMAL = normalize(NORMAL + (TANGENT * tip.x + BINORMAL * tip.y) * 0.035);
	vec3 a = texture(albedo_tex, buv).rgb * tint.rgb;
	float r = texture(rough_tex, buv).g;
	// Dim glass: most of the light that reaches the eye is what comes from the room behind, or the reflection.
	ALBEDO = a * 0.35;
	ROUGHNESS = mix(glass_rough_min, glass_rough_max, r);
	METALLIC = metallic;
	SPECULAR = glass_specular;
	ALPHA = opacity;
	float dist = length(lpos - lcam);
	float far = smoothstep(room_from, room_full, dist);
	// The pane's own frame: x along it, y up, z through it, away from the eye. Only upright panes look into rooms.
	vec3 v = normalize(lpos - lcam);
	vec3 p;
	vec3 d;
	vec2 wh;
	bool upright = psize.y > min(psize.x, psize.z) * 2.0;
	if (psize.x < psize.z) {
		p = vec3(lpos.z, lpos.y, 0.0);
		d = vec3(v.z, v.y, abs(v.x));
		wh = vec2(psize.z, psize.y);
	} else {
		p = vec3(lpos.x, lpos.y, 0.0);
		d = vec3(v.x, v.y, abs(v.z));
		wh = vec2(psize.x, psize.y);
	}
	float seed = floor(h1(cuv * 1.7 + 0.3) * 997.0);
	vec3 lit_room = vec3(0.0);
	if (glow > 0.0) {
		// Close to: a soft warm cast, strongest under the window head (the ceiling light behind it) and falling off
		// down the pane and towards its sides, over the real lit room showing through.
		vec2 pp = vec2(p.x / max(wh.x, 0.1), p.y / max(wh.y, 0.1));
		float spill = (0.35 + 0.65 * smoothstep(-0.5, 0.5, pp.y)) * (1.0 - smoothstep(0.2, 0.75, abs(pp.x)));
		lit_room = room_light * spill * near_cast;
		if (upright && far > 0.0) {
			lit_room = mix(lit_room, room_light * room(p, normalize(d), wh.x, wh.y, seed) * 2.2, far);
		}
		EMISSION = glow * room_energy * lit_room;
		ALPHA = mix(opacity, 0.9, far);
	} else if (upright && far > 0.0) {
		// An unlit room far off, in daylight: dim, darkest at the back. Only a hint, so the facade reads as having
		// depth behind the glass rather than as flat tinted panels.
		vec3 day = room(p, normalize(d), wh.x, wh.y, seed) * vec3(0.55, 0.58, 0.62) * 0.35;
		EMISSION = day * far;
		ALPHA = mix(opacity, 0.75, far);
	}
	// Glass reflects more and lets less through the more steeply it is seen (Fresnel; the engine raises the reflection
	// itself from SPECULAR), so a street of windows seen along its length reads as reflections and one seen face on as
	// the rooms behind. What it lets through falls off with it: the pane covers more of what is behind it (ALPHA), but
	// its own diffuse stays as it was (shown), so steep glass turns into a mirror of the street, not a grey sheet.
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	float shown = ALPHA;
	ALPHA = mix(ALPHA, 0.95, fres * 0.85);
	SPECULAR = mix(glass_specular, 1.0, fres);
	EMISSION *= 1.0 - fres * 0.7;
	float dmg = 1.0 - COLOR.a;
	if (dmg > 0.02) {
		float c = glass_cracks((buv - cuv) * metres, dmg, floor(cuv * 13.0));
		ALBEDO = mix(ALBEDO, vec3(0.85, 0.87, 0.88), c);
		ROUGHNESS = mix(ROUGHNESS, 0.8, c);
		ALPHA = mix(ALPHA, 0.95, c);
		shown = mix(shown, 0.95, c);
		EMISSION *= 1.0 - 0.6 * c;
	}
	// Premultiplied: the diffuse light is scaled by PREMUL_ALPHA_FACTOR, the emission (the rooms' light) by hand, so
	// both come out as they did with plain blending; the reflection is left whole.
	PREMUL_ALPHA_FACTOR = shown;
	EMISSION *= ALPHA;
}
