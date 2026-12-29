shader_type sky;
// A clear afternoon sky: pale, almost white blue at the horizon (haze) deepening to a fuller blue overhead (top), with
// a soft bright glow round the sun. World sets the colours.
uniform vec3 haze : source_color = vec3(0.776, 0.824, 0.871);
uniform vec3 top : source_color = vec3(0.243, 0.431, 0.706);
uniform vec3 glow : source_color = vec3(1.0, 0.941, 0.839);
uniform float energy = 1.0;
uniform float sun_energy = 14.0;
// Fair-weather cloud: broken patches on a flat layer high over the city, lit warm on the side towards the low sun and
// greyer underneath, thinning into the haze towards the horizon. cloud_cover is how much of the sky they cover (0 none).
// Nothing here moves with time, so the sky and the light it gives are worked out once, not every frame.
uniform float cloud_cover = 0.35;
uniform float cloud_opacity = 0.85;

float sky_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float sky_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(sky_hash(i), sky_hash(i + vec2(1.0, 0.0)), f.x), mix(sky_hash(i + vec2(0.0, 1.0)), sky_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float sky_fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += sky_noise(p) * a;
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = EYEDIR;
	float up = max(0.0, d.y);
	// Pale only in a band just over the horizon, then blue quickly, as the real sky thins out with height.
	vec3 c = mix(haze, top, pow(up, 0.4));
	float s = max(0.0, dot(d, LIGHT0_DIRECTION));
	// A tight bright glow round the sun and only a faint wide one, so the start view, which looks towards the sun,
	// still shows blue sky rather than a pale wash.
	c = mix(c, glow, pow(s, 48.0) * 0.75 + pow(s, 6.0) * 0.1);
	if (d.y > 0.0 && cloud_cover > 0.0) {
		// Where this ray meets the cloud layer, stretched a little along the wind so the patches lie in streets.
		vec2 p = d.xz / (d.y + 0.06) * vec2(1.1, 1.7);
		float n = sky_fbm(p + vec2(3.1, 1.7));
		float cover = smoothstep(1.0 - cloud_cover - 0.12, 1.0 - cloud_cover + 0.18, n);
		cover *= smoothstep(0.02, 0.2, d.y);
		// The sun stands in a gap, so its light on the block and its disc in the sky agree.
		cover *= 1.0 - smoothstep(0.97, 0.995, s);
		// Thicker cloud between this point and the sun is greyer: a step towards the sun through the noise.
		float towards = sky_fbm(p + vec2(3.1, 1.7) + normalize(LIGHT0_DIRECTION.xz + vec2(0.0001)) * 0.18);
		float shade = clamp((towards - n) * 4.0 + 0.5, 0.0, 1.0);
		vec3 lit = mix(vec3(1.0, 0.98, 0.95), glow * 1.1, pow(s, 3.0));
		vec3 cloud = mix(lit, mix(haze, top, 0.3) * 0.8, shade * 0.7);
		// Far off, the cloud sinks into the haze.
		cloud = mix(cloud, haze, 1.0 - smoothstep(0.0, 0.35, d.y));
		c = mix(c, cloud, cover * cloud_opacity);
	}
	// The sun's disc (about 1.4 degrees across, as the web version's), soft at the rim.
	float disc = smoothstep(0.99965, 0.99985, s);
	c += vec3(1.0, 0.97, 0.9) * disc * sun_energy;
	// Below the horizon: a neutral grey-brown ground, so the light the sky gives from below is bounce off the street
	// and not more blue.
	if (d.y < 0.0) c = mix(haze * vec3(0.85, 0.82, 0.78), vec3(0.32, 0.3, 0.28), clamp(-d.y * 3.0, 0.0, 1.0));
	COLOR = c * energy;
}
