shader_type canvas_item;
render_mode blend_mix;
// Displays the pheromone map as a faint, soft scent wash over the tunnel surfaces. Food trails
// (laden ants heading home) are warm gold, outbound/exploration trails a pale haze. Blurred with a
// few taps so the low-res map never shows texels or stair steps; strength saturates gently.
uniform vec3 home_col = vec3(0.86, 0.84, 0.70);
uniform vec3 food_col = vec3(1.0, 0.76, 0.30);
uniform float gain = 1.0;

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec4 c = texture(TEXTURE, UV) * 0.4;
	c += texture(TEXTURE, UV + vec2(px.x, 0.0)) * 0.15;
	c += texture(TEXTURE, UV - vec2(px.x, 0.0)) * 0.15;
	c += texture(TEXTURE, UV + vec2(0.0, px.y)) * 0.15;
	c += texture(TEXTURE, UV - vec2(0.0, px.y)) * 0.15;
	float h = 1.0 - exp(-c.r * 3.0);
	float f = 1.0 - exp(-c.g * 3.0);
	// slow travelling shimmer along strong trails: hints that scent is "live"
	float pulse = 0.85 + 0.15 * sin(TIME * 2.2 - (UV.x / px.x + UV.y / px.y) * 0.35);
	float a = (f * 0.42 * pulse + h * 0.16) * gain;
	vec3 col = mix(home_col, food_col, f / max(f + h * 0.5, 0.001));
	COLOR = vec4(col, clamp(a, 0.0, 0.4));
}
