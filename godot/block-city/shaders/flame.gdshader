shader_type spatial;
// A tongue of flame off something burning (Fire): a tall, flickering teardrop facing the camera, white-yellow at its
// root, orange through its body, red and thin at its ragged tip, licked by noise that runs upward through it. Added
// light (blend_add), so overlapping tongues build into a bright fire. It brightens and shrinks with its age
// (INSTANCE_CUSTOM.y): a young tongue is bright and full, an old one a red wisp. COLOR.r is the fire's strength (a
// small fire burns redder), COLOR.g a random seed per tongue.
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D billow_tex : filter_linear_mipmap, repeat_enable;
uniform float brightness = 3.2;

varying float life;
varying float seed;
varying float strength;

void vertex() {
	float sc = length(MODEL_MATRIX[0].xyz);
	vec4 c = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	MODELVIEW_MATRIX = mat4(vec4(1, 0, 0, 0), vec4(0, 1, 0, 0), vec4(0, 0, 1, 0), c);
	VERTEX = vec3(VERTEX.xy * sc, 0.0);
	life = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	seed = COLOR.g * 17.3 + float(INSTANCE_ID % 37) * 0.31;
	strength = clamp(COLOR.r, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV - vec2(0.5, 0.75);   // root low in the quad, the tongue reaching up
	float up = clamp(-p.y / 0.75 * 0.5 + 0.5, 0.0, 1.0);    // 0 at the bottom edge, 1 at the top
	// Noise rising through the flame, more and faster toward the tip, bending it side to side.
	vec2 q = vec2(UV.x * 0.9 + seed, UV.y * 0.7 + TIME * 1.6 + seed * 0.37);
	float n = texture(billow_tex, q).r * 0.65 + texture(billow_tex, q * 2.1 + vec2(0.3, TIME * 0.9)).r * 0.35;
	p.x += (n - 0.5) * 0.45 * up;
	// Teardrop: round at the root, narrowing to a point; the noise eats ragged gaps out of the upper half.
	float width = mix(0.36, 0.04, pow(up, 0.85));
	float body = 1.0 - smoothstep(width * 0.5, width, abs(p.x));
	body *= smoothstep(0.0, 0.12, UV.y) * (1.0 - smoothstep(0.02, 0.3, max(-p.y - 0.62, 0.0) + max(p.y - 0.18, 0.0)));
	body *= smoothstep(0.2 + up * 0.45, 0.55 + up * 0.3, n + 0.35 * (1.0 - up));
	// Hot root, cooler tip; a weak or ageing flame is redder.
	float heat = clamp((1.0 - up) * (0.55 + 0.45 * strength) * (1.15 - life * 0.9) + n * 0.15, 0.0, 1.0);
	vec3 col = mix(vec3(0.7, 0.08, 0.01), vec3(1.0, 0.38, 0.05), smoothstep(0.0, 0.45, heat));
	col = mix(col, vec3(1.0, 0.78, 0.35), smoothstep(0.45, 0.8, heat));
	col = mix(col, vec3(1.0, 0.95, 0.8), smoothstep(0.8, 1.0, heat));
	float fade = smoothstep(0.0, 0.08, life) * (1.0 - smoothstep(0.55, 1.0, life));
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 world = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float soft = clamp((-world.z / world.w - (-VERTEX.z)) / 0.4, 0.0, 1.0);
	ALBEDO = col * brightness * body * fade * soft;
	ALPHA = 1.0;
}
