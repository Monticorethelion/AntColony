shader_type canvas_item;
render_mode blend_add;
// Shows the pheromone map as CONTINUOUS GLOWING TRAIL LINES. The map is stamped every few px of an
// ant's walk, so each route is already a soft band in the texture; here it is lightly blurred and
// shaped into a bright core with a soft halo. Strength grows with traffic: a route walked once is a
// faint thread, a busy forager highway a bright amber line. Food trails (laden ants heading home)
// are amber, outbound / exploration trails a faint pale line. A slow shimmer runs along the lines.
uniform vec3 home_col = vec3(0.55, 0.5, 0.42);
uniform vec3 food_col = vec3(1.0, 0.68, 0.2);
uniform float gain = 1.0;

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	// 3x3 tent blur at 1.5-texel offsets (bilinear taps): smooths stamp seams into one even band
	vec4 c = texture(TEXTURE, UV) * 0.25;
	for (int i = 0; i < 4; i++) {
		vec2 o = vec2(i == 0 ? 1.5 : (i == 1 ? -1.5 : 0.0), i == 2 ? 1.5 : (i == 3 ? -1.5 : 0.0)) * px;
		c += texture(TEXTURE, UV + o) * 0.125;
	}
	for (int i = 0; i < 4; i++) {
		vec2 o = vec2(i < 2 ? 1.5 : -1.5, (i % 2 == 0) ? 1.5 : -1.5) * px;
		c += texture(TEXTURE, UV + o) * 0.0625;
	}
	// traffic -> strength (saturating): one pass ~0.3, a busy route -> 1
	float f = 1.0 - exp(-c.g * 6.0);
	float h = 1.0 - exp(-c.r * 4.0);
	// soft halo + brighter core where the trail is strongest
	float halo = smoothstep(0.06, 0.45, f);
	float core = smoothstep(0.35, 0.85, f);
	vec2 wp = UV / px;
	float shimmer = 0.85 + 0.15 * sin(TIME * 2.2 - (wp.x + wp.y) * 0.35);
	vec3 col = food_col * (halo * 0.16 + core * 0.6) * shimmer + home_col * smoothstep(0.05, 0.6, h) * 0.16;
	// up close (many screen px per map texel) the scent is a faint film on the ground, not a neon band
	float tpp = length(fwidth(wp));
	col *= mix(0.4, 1.0, smoothstep(0.08, 0.35, tpp));
	COLOR = vec4(col * gain, 1.0);
}
