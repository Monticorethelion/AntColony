shader_type canvas_item;
render_mode blend_add;
// Displays the pheromone map as a faint, softly shimmering glow (additive over the terrain).
uniform vec3 home_col = vec3(0.30, 0.78, 1.0);
uniform vec3 food_col = vec3(1.0, 0.70, 0.22);
uniform float gain = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec4 c = texture(TEXTURE, UV);
	float h = 1.0 - exp(-c.r * 4.0);
	float f = 1.0 - exp(-c.g * 4.0);
	// speckled, slowly drifting shimmer so trails read as scent marks rather than paint
	vec2 wp = UV / px;
	float speck = 0.45 + 0.75 * vnoise(wp * 0.9 + vec2(TIME * 0.35, -TIME * 0.2));
	float sh = (0.75 + 0.25 * sin(TIME * 1.7 + wp.x * 0.21 + wp.y * 0.13)) * speck;
	vec3 col = (home_col * h * 0.42 + food_col * f * 0.6) * sh * gain;
	COLOR = vec4(col, 1.0);
}
