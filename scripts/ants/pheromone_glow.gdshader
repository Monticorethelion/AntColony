shader_type canvas_item;
render_mode blend_mix;
// Shows the pheromone map as SCENT DOTS, not a wash: world space is split into small jittered
// cells, each holding at most one dot. A dot appears with a probability and size that grow with
// the trail strength sampled at its centre, so a route walked once is a sparse dotted line and a
// busy route becomes a dense beaded "ant highway". Food trails (laden ants heading home) are amber,
// outbound / exploration trails pale. Dots are static (scent marks don't crawl), with a slow twinkle.
uniform vec3 home_col = vec3(0.92, 0.88, 0.78);
uniform vec3 food_col = vec3(1.0, 0.72, 0.22);
uniform float gain = 1.0;
uniform float res = 0.5;        // map texels per world px (PheromoneField.RES)
uniform float spacing = 3.0;    // world px between dot sites

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 wp = UV / TEXTURE_PIXEL_SIZE / res;
	vec2 g = floor(wp / spacing);
	vec2 j = vec2(hash(g), hash(g + 17.3)) * 0.5 + 0.25;
	vec2 cpt = (g + j) * spacing;
	vec4 c = texture(TEXTURE, cpt * res * TEXTURE_PIXEL_SIZE);
	float h = 1.0 - exp(-c.r * 11.0);
	float f = 1.0 - exp(-c.g * 13.0);
	float s = max(f, h * 0.5);
	float present = step(hash(g + 5.1), s * 1.7) * step(0.03, s);
	float r = mix(0.6, 1.3, s);
	float aa = max(length(fwidth(wp)), 0.05) * 0.6;
	float dd = length(wp - cpt);
	float dot_a = (1.0 - smoothstep(r - aa, r + aa, dd)) * present;
	float tw = 0.85 + 0.15 * sin(TIME * 1.7 + hash(g + 2.0) * 6.28);
	// food highways are bold amber beads; exploration scent stays a faint pale dotting
	bool food = f >= h * 0.5;
	vec3 col = food ? food_col : home_col;
	float strength_a = food ? mix(0.5, 0.95, f) : 0.3 * h;
	// faint continuous under-glow so a strong highway also reads as one line from far away
	vec4 cs = texture(TEXTURE, UV);
	float wash = (1.0 - exp(-cs.g * 10.0)) * 0.1 + (1.0 - exp(-cs.r * 9.0)) * 0.035;
	float a = max(dot_a * strength_a * tw, wash) * gain;
	COLOR = vec4(col, clamp(a, 0.0, 0.92));
}
