shader_type spatial;
// A billow of dust facing the camera: a ragged, lumpy outline (not a round ball) that rolls over as it ages and thins
// out into wisps before it goes. Grey-brown in the colour of what broke, darker and denser low down where it is thick,
// lighter at its thin rim where the light gets through, lit from the sun side and glowing where the sun is behind it.
// Fades where it meets a wall or the ground (over a distance that grows with its size) so it never shows a hard edge,
// and fades out when the camera is right inside it, so one sprite never fills the screen.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled, shadows_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;

varying vec3 tint;
varying float alpha;
varying float seed;
varying float age;      // 0 when thrown, 1 at the end of its life
varying float size_m;   // how wide the sprite is now, in metres

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + 1.0), f.x), f.y);
}
// Three octaves: enough for lumps on lumps, cheap enough for big overlapping sprites.
float fbm(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.1 + 3.7) * 0.3 + noise(p * 4.3 - 1.9) * 0.15;
}

void vertex() {
	// Billboard, keeping the particle's own size and spin.
	float sc = length(MODEL_MATRIX[0].xyz);
	float ang = atan(MODEL_MATRIX[0].y, MODEL_MATRIX[0].x);
	vec2 v = VERTEX.xy;
	size_m = abs(v.x) * 2.0 * sc;
	v = vec2(v.x * cos(ang) - v.y * sin(ang), v.x * sin(ang) + v.y * cos(ang));
	vec4 c = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	MODELVIEW_MATRIX = mat4(vec4(1, 0, 0, 0), vec4(0, 1, 0, 0), vec4(0, 0, 1, 0), c);
	VERTEX = vec3(v * sc, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	tint = COLOR.rgb;
	alpha = COLOR.a;
	seed = float(INSTANCE_ID % 64) * 1.37;
	age = INSTANCE_CUSTOM.y;
}

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p) * 2.0;
	// The noise rolls slowly as the dust ages, so a billow turns over instead of sitting still.
	vec2 roll = vec2(age * 0.7, -age * 1.1);
	float n = fbm(UV * 2.6 + seed + roll);
	float n2 = fbm(UV * 6.0 - seed * 1.3 - roll * 1.6);
	// A lumpy outline: the noise pushes the edge in and out, so it reads as rolling lobes, not a ball.
	float edge = 1.0 - r + (n - 0.5) * 1.1;
	float dens = smoothstep(0.0, 0.5, edge);
	// Thick knots and thin gaps inside; the gaps open up as it ages, so it thins out into wisps rather than fading
	// as one disc.
	float knots = smoothstep(0.2 + 0.35 * age, 0.85, n2 * 0.55 + n * 0.55);
	dens *= mix(0.45, 1.0, knots);
	// Darker and denser low down (where the dust is thick and shaded by itself), lighter at the thin rim.
	float low = clamp(p.y * 1.6 + 0.5, 0.0, 1.0);         // UV.y grows downwards
	float rim = 1.0 - smoothstep(0.0, 0.35, edge);
	// What broke sets the colour (brick warmer, concrete greyer, plaster whiter), pulled a little towards a dusty
	// grey-brown so even pale plaster reads as dust in the air, not as cotton wool.
	vec3 grey = vec3(dot(tint, vec3(0.3, 0.5, 0.2)));
	vec3 col = mix(tint, grey * vec3(1.02, 0.96, 0.87), 0.3);
	col *= mix(0.78, 0.5, low) * (0.85 + 0.3 * n2) * mix(1.0, 1.3, rim);
	ALBEDO = col;
	// A rounded, lumpy normal so the side towards the sun is lit and the far side falls into shadow.
	NORMAL = normalize(vec3(p.x * 1.3 + (n - 0.5) * 0.8, -p.y * 1.3 + (n2 - 0.5) * 0.8, 0.75));
	BACKLIGHT = col * 0.35;
	// A little light bounced about inside the dust, so a cloud in shade is not black smoke; kept low so it stays grey.
	EMISSION = col * 0.05;
	// Soft against whatever is behind, over a distance that grows with the sprite.
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 world = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = -world.z / world.w;
	float soft = clamp((scene_z - (-VERTEX.z)) / max(1.5, size_m * 0.3), 0.0, 1.0);
	// Gone when the camera is inside it, faint when close: a close-up sees through the near dust to what is in it.
	float near = smoothstep(0.5, 0.5 + max(2.0, size_m * 0.9), -VERTEX.z);
	ALPHA = clamp(dens * alpha * soft * near, 0.0, 1.0);
}
