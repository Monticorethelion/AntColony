shader_type canvas_item;
// Terrain for the ants demo. grid: 1 texel per cell, r = tile id / 255, g = open (air).
uniform vec4 tile_col[12];
uniform float surface_y = 12.0;
uniform sampler2D grid : filter_nearest;

varying vec2 cp;   // cell-space coordinate

void vertex() {
	cp = VERTEX;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float open_at(ivec2 c) {
	ivec2 sz = textureSize(grid, 0);
	if (c.y < 0) return 1.0;   // open sky above the grid
	if (c.x < 0 || c.x >= sz.x || c.y >= sz.y) return 0.0;
	return texelFetch(grid, c, 0).g;
}

vec3 sky_col(vec2 wp) {
	float t = clamp((surface_y - cp.y) / (surface_y + 30.0), 0.0, 1.0);
	vec3 sky = mix(vec3(0.80, 0.88, 0.90), vec3(0.30, 0.50, 0.80), t);
	sky += vec3(0.06) * smoothstep(0.55, 0.8, vnoise(vec2(wp.x * 0.02 + TIME * 0.01, wp.y * 0.05)));
	return sky;
}

void fragment() {
	if (cp.y < 0.0) {
		COLOR = vec4(sky_col(cp * 12.0), 1.0);
	} else {
	ivec2 ci = ivec2(floor(cp));
	vec4 tx = texelFetch(grid, ci, 0);
	int id = int(tx.r * 255.0 + 0.5);
	// smooth openness field: bilinear between cell centres -> rounded tunnel corners
	vec2 g = cp - 0.5;
	ivec2 b = ivec2(floor(g));
	vec2 f = fract(g);
	float m = mix(mix(open_at(b), open_at(b + ivec2(1, 0)), f.x), mix(open_at(b + ivec2(0, 1)), open_at(b + ivec2(1, 1)), f.x), f.y);
	float px = length(fwidth(cp));
	float openness = smoothstep(0.5 - px, 0.5 + px, m);
	vec2 wp = cp * 12.0;   // world pixels
	float depth = max(cp.y - surface_y, 0.0);
	float dark = clamp(depth / 160.0, 0.0, 0.55);

	// --- solid ground: tile colour + grain + pebbles
	int sid = id;
	if (sid == 0) {   // inside a tunnel: borrow the neighbouring soil for the back wall
		sid = int(texelFetch(grid, ci + ivec2(0, 1), 0).r * 255.0 + 0.5);
		if (sid == 0) sid = 1;
	}
	vec3 soil = tile_col[clamp(sid, 0, 11)].rgb;
	float n1 = vnoise(wp * 0.35);
	float n2 = vnoise(wp * 1.3 + 17.0);
	vec3 solid = soil * (0.78 + 0.3 * n1 + 0.14 * n2);
	float peb = step(0.86, vnoise(wp * 0.6 + 40.0)) * step(0.5, n2);
	solid = mix(solid, soil * 1.35 + 0.05, peb * 0.5);
	// lit lip where solid meets a tunnel (light from above), shadowed undersides
	float lip = smoothstep(0.12, 0.45, m) * (1.0 - openness);
	float above = open_at(ci + ivec2(0, -1));
	solid *= 1.0 + lip * (0.55 * above + 0.15);
	solid *= 1.0 - dark;

	// --- tunnel interior: dark back wall with soft occlusion toward the walls
	vec3 back = soil * 0.24 * (0.8 + 0.4 * n1) + vec3(0.02, 0.012, 0.008);
	float ao = smoothstep(0.5, 1.0, m);
	back *= 0.55 + 0.6 * ao;
	back *= 1.0 - dark * 0.6;

	// pits open to the sky (entrance crater) fade from back-wall to daylight near the surface
	if (open_at(ivec2(ci.x, int(surface_y))) > 0.5 && cp.y >= surface_y) {
		float lit = 1.0 - smoothstep(0.0, 2.6, cp.y - surface_y);
		back = mix(back, mix(back, sky_col(wp), 0.55), lit);
	}
	// --- sky above the surface
	if (cp.y < surface_y) {
		back = sky_col(wp);
		// grass tufts standing on undug ground
		float gnd = 1.0 - open_at(ivec2(ci.x, int(surface_y)));
		float col_id = floor(wp.x / 1.6);
		float hgt = (0.25 + 0.6 * hash(vec2(col_id, 3.0))) * step(0.35, hash(vec2(col_id, 9.0)));
		float sway = sin(TIME * 1.3 + wp.x * 0.05) * 0.25;
		float gy = surface_y - cp.y;
		float u = fract(wp.x / 1.6) - 0.5 - sway * gy;   // lean with the wind toward the tip
		float taper = 0.5 * (1.0 - gy / max(hgt, 0.01));
		if (gnd > 0.5 && gy < hgt && abs(u) < taper) {
			back = mix(vec3(0.20, 0.40, 0.14), vec3(0.47, 0.68, 0.26), gy / max(hgt, 0.01));
		}
	}
	vec3 col = mix(solid, back, openness);
	COLOR = vec4(col, 1.0);
	}
}
