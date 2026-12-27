shader_type spatial;
// A puff of dust facing the camera: soft and billowy, lit by the sun from the side it faces and glowing where the sun
// is behind it (light scattering forward through the dust), darker in its thick middle. Fades where it meets a wall
// or the ground so it never shows a hard edge.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled, shadows_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;

varying vec3 tint;
varying float alpha;
varying float seed;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + 1.0), f.x), f.y);
}

void vertex() {
	// Billboard, keeping the particle's own size and spin.
	mat4 mv = VIEW_MATRIX * MODEL_MATRIX;
	float sc = length(MODEL_MATRIX[0].xyz);
	float ang = atan(MODEL_MATRIX[0].y, MODEL_MATRIX[0].x);
	vec2 v = VERTEX.xy;
	v = vec2(v.x * cos(ang) - v.y * sin(ang), v.x * sin(ang) + v.y * cos(ang));
	vec4 c = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	MODELVIEW_MATRIX = mat4(vec4(1, 0, 0, 0), vec4(0, 1, 0, 0), vec4(0, 0, 1, 0), c);
	VERTEX = vec3(v * sc, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	tint = COLOR.rgb;
	alpha = COLOR.a;
	seed = float(INSTANCE_ID % 64) * 1.37;
}

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	float n = noise(UV * 5.0 + seed) * 0.6 + noise(UV * 11.0 - seed) * 0.4;
	float shape = clamp(1.0 - r, 0.0, 1.0);
	shape = smoothstep(0.0, 0.9, shape) * (0.55 + 0.6 * n);
	// Soft against whatever is behind.
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 world = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = -world.z / world.w;
	float soft = clamp((scene_z - (-VERTEX.z)) / 1.5, 0.0, 1.0);
	ALBEDO = tint * (0.55 + 0.25 * n);
	// A rounded normal so the side towards the sun is lit and the far side falls into shadow.
	NORMAL = normalize(vec3(p.x * 1.4, -p.y * 1.4, 0.7));
	BACKLIGHT = tint * 0.25;
	// Light bounced about inside the dust and off the street: a cloud in shade still reads pale, not as dark smoke.
	EMISSION = tint * 0.14 * (0.6 + 0.4 * n);
	ALPHA = clamp(shape * alpha * soft, 0.0, 1.0);
}
