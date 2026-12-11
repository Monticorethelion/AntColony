shader_type canvas_item;
render_mode blend_add;
// Shows the pheromone map as SCENT TRAILS: a stream of tiny glistening droplets along the ground
// (not a continuous line, which read as a UI selection border), over a faint haze. The map is
// stamped every few px of an ant's walk, so each route is a soft band in the texture; here a
// jittered droplet grid samples it: a route walked once is a sparse dotted thread, a busy forager
// highway a dense, bright bead chain. Food trails (laden ants heading home) are a mint-green scent
// (it stands apart from the rust earth and the orange/blue UI); exploration trails a faint lilac.
uniform vec3 home_col = vec3(0.55, 0.55, 0.95);
uniform vec3 food_col = vec3(0.55, 1.0, 0.45);
uniform float gain = 1.0;
const float CS = 3.2;   // droplet grid, world px

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec2 wp = UV / px;
	float tpp = length(fwidth(wp));            // world px per screen px
	// soft glow band from the blurred map: ties the droplets into one route (no crisp edge, so it
	// never reads as a UI outline)
	vec4 c = texture(TEXTURE, UV) * 0.32;
	c += texture(TEXTURE, UV + vec2(2.5, 0.0) * px) * 0.17;
	c += texture(TEXTURE, UV - vec2(2.5, 0.0) * px) * 0.17;
	c += texture(TEXTURE, UV + vec2(0.0, 2.5) * px) * 0.17;
	c += texture(TEXTURE, UV - vec2(0.0, 2.5) * px) * 0.17;
	float f = 1.0 - exp(-c.g * 6.0);
	float h = 1.0 - exp(-c.r * 4.0);
	vec3 col = food_col * smoothstep(0.03, 0.8, f) * 0.13 + home_col * smoothstep(0.05, 0.7, h) * 0.05;
	// droplets: check this grid cell and its neighbours (a droplet may straddle a cell edge);
	// no scent nearby (most of the screen): skip the droplet taps
	vec2 cell = floor(wp / CS);
	int span = c.g + c.r < 0.003 ? -2 : 1;
	for (int dy = -1; dy <= span; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			vec2 cc = cell + vec2(float(dx), float(dy));
			vec2 ctr = (cc + 0.2 + 0.6 * hash2(cc)) * CS;
			vec4 m = texture(TEXTURE, ctr * px);
			float ff = 1.0 - exp(-m.g * 6.0);
			float hh = 1.0 - exp(-m.r * 4.0);
			float s = max(ff, hh * 0.6);
			if (s < 0.12) {
				continue;
			}
			// a lone thread shows only some droplets; a highway nearly all of them
			float keep = step(hash2(cc + 17.0).x, s * 1.4);
			// droplets keep a roughly constant on-screen size: ~2-3 px at play zoom, fine specks up close
			float r = (0.45 + 0.7 * s) * mix(0.3, 1.0, smoothstep(0.08, 0.45, tpp));
			float d = length(wp - ctr);
			float aa = max(tpp, 0.15);
			float dot_a = (1.0 - smoothstep(r - aa * 0.5, r + aa * 0.5, d)) * keep;
			float tw = 0.75 + 0.25 * sin(TIME * 3.0 + hash2(cc).x * 40.0);   // glisten
			vec3 dc = ff >= hh * 0.6 ? food_col : home_col * 0.6;
			col += dc * dot_a * (0.45 + 0.55 * s) * tw;
		}
	}
	// up close the scent is a faint film of droplets on the floor, not a neon string
	col *= mix(0.45, 1.0, smoothstep(0.08, 0.35, tpp));
	COLOR = vec4(col * gain, 1.0);
}
