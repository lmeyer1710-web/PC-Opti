shader_type spatial;
// A billow of a fireball (Fire.fireball): a lumpy ball of flame that blazes white-yellow as it is thrown out, burns
// through orange to dull red as it slows and swells, and is left as dark rolling soot that thins away. Its age
// (INSTANCE_CUSTOM.y) drives it; COLOR.r is how hot this billow started (the hottest stay alight longest), COLOR.g a
// seed. Drawn blended, not added, so the soot can darken what is behind it; the flame part is bright enough (above 1)
// to bloom in the glow.
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D billow_tex : filter_linear_mipmap, repeat_enable;
uniform float flame_bright = 4.0;

varying float life;
varying float seed;
varying float hot;

void vertex() {
	float sc = length(MODEL_MATRIX[0].xyz);
	float ang = atan(MODEL_MATRIX[0].y, MODEL_MATRIX[0].x);
	vec4 c = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	MODELVIEW_MATRIX = mat4(vec4(1, 0, 0, 0), vec4(0, 1, 0, 0), vec4(0, 0, 1, 0), c);
	VERTEX = vec3(VERTEX.xy * sc, 0.0);
	life = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	seed = COLOR.g * 13.1 + ang * 0.1;
	hot = clamp(COLOR.r, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	vec2 dir = p / max(length(p), 1e-4);
	float lobe = texture(billow_tex, dir * 0.25 + vec2(seed, seed * 0.6) + life * 0.08).r;
	vec2 q = UV * 0.6 + vec2(seed * 1.7, seed) + vec2(life * 0.1, -life * 0.25);
	float n = texture(billow_tex, q).r * 0.6 + texture(billow_tex, q * 2.2 + 0.4).r * 0.4;
	float d = r / (0.6 + 0.5 * lobe);
	float shape = (1.0 - smoothstep(mix(0.35, 0.0, life), 1.0, d)) * smoothstep(0.08 + 0.35 * life, 0.6, n + 0.4 * (1.0 - d));
	// How much of it is still burning: the core longest, the edges and the cooler billows first.
	float burn = clamp((hot * 1.25 - life * 1.9) + (1.0 - d) * 0.5 + (n - 0.5) * 0.6, 0.0, 1.0);
	vec3 flame = mix(vec3(0.55, 0.06, 0.01), vec3(1.0, 0.4, 0.06), smoothstep(0.1, 0.5, burn));
	flame = mix(flame, vec3(1.0, 0.85, 0.5), smoothstep(0.55, 0.95, burn));
	float s = 0.05 + 0.08 * n;
	vec3 soot = vec3(s, s * 0.95, s * 0.9) * (1.0 + 0.6 * life);
	vec3 col = mix(soot, flame * flame_bright, smoothstep(0.05, 0.35, burn));
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 world = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float soft = clamp((-world.z / world.w - (-VERTEX.z)) / 1.0, 0.0, 1.0);
	ALBEDO = col;
	ALPHA = clamp(shape * soft * (1.0 - smoothstep(0.55, 1.0, life)) * mix(0.85, 1.0, burn), 0.0, 1.0);
}
