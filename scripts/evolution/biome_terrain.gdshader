shader_type canvas_item;
// Biome terrain: one quad over the whole world. Per pixel it looks up the tile (cells), the smooth
// biome blend (bw) and a glow lightmap, then paints the material procedurally: loam crumbs and soft
// strata, laminated clay with rust mottles, cracked rock, speckled granite, faceted sugar, botryoidal
// iron, glowing amber. Cave corners are rounded, the back wall of tunnels gets ambient occlusion, and
// biome borders get their own transition mottling. Pixels are snapped to world pixels (pixel-art look).

uniform sampler2D cells : filter_nearest;          // R = tile id / 255
uniform sampler2D bw : filter_linear;              // RGB = biome weights
uniform sampler2D lightmap : filter_linear;        // RGB = glow light
uniform sampler2D pal : filter_nearest;            // x = tile id (14 = exposure, 15 = wall), y = biome
uniform sampler2D noise : filter_linear, repeat_enable; // R = smooth seamless noise, G = white grain
uniform vec2 grid = vec2(60.0, 220.0);
uniform float surface_y = 12.0;

varying vec2 wpos;

void vertex() {
	wpos = VERTEX;
}

int tile_at(ivec2 c) {
	if (c.x < 0 || c.x >= int(grid.x) || c.y >= int(grid.y)) return 4;
	if (c.y < 0) return 0;
	return int(texelFetch(cells, c, 0).r * 255.0 + 0.5);
}

bool op(ivec2 c) {
	return tile_at(c) == 0;
}

float nz(vec2 p) {
	return texture(noise, p / 256.0).r;
}

float grain(vec2 px) {
	return texture(noise, (px + 0.5) / 256.0).g;
}

vec3 palc(int t, vec3 w) {
	return texelFetch(pal, ivec2(t, 0), 0).rgb * w.x + texelFetch(pal, ivec2(t, 1), 0).rgb * w.y
		+ texelFetch(pal, ivec2(t, 2), 0).rgb * w.z;
}

void fragment() {
	// zoomed out: snap to whole world pixels (crisp pixel-art grain). Zoomed in (a world pixel spans
	// more than ~2 screen pixels): shapes use the continuous position so tunnel edges, rounded corners
	// and cracks stay sharp and smooth like the vector ants, and the grain becomes round crumbs.
	float fw = max(fwidth(wpos.x), 0.0001);
	float hi = clamp(1.0 / fw - 1.6, 0.0, 1.0);
	vec2 px = mix(floor(wpos), wpos - 0.5, hi);
	vec2 cf = (px + 0.5) / 12.0;
	ivec2 c = ivec2(floor(cf));
	vec2 f = fract(cf);
	int t = tile_at(c);
	vec3 w = texture(bw, cf / grid).rgb;
	w /= max(w.x + w.y + w.z, 0.001);
	float depth = cf.y - surface_y;
	bool oU = op(c + ivec2(0, -1));
	bool oD = op(c + ivec2(0, 1));
	bool oL = op(c + ivec2(-1, 0));
	bool oR = op(c + ivec2(1, 0));
	int pt = t;
	bool corner_fill = false;
	float R = 0.46;
	if (t != 0) {
		// round off outer corners of solid ground
		if ((oU && oL && f.x < R && f.y < R && length(f - vec2(R)) > R)
			|| (oU && oR && f.x > 1.0 - R && f.y < R && length(f - vec2(1.0 - R, R)) > R)
			|| (oD && oL && f.x < R && f.y > 1.0 - R && length(f - vec2(R, 1.0 - R)) > R)
			|| (oD && oR && f.x > 1.0 - R && f.y > 1.0 - R && length(f - vec2(1.0 - R)) > R)) {
			pt = 0;
		}
	} else {
		// fill concave corners of caves so tunnels look scooped, not stair-stepped
		float r2 = 0.34;
		if (!oU && !oL && !op(c + ivec2(-1, -1)) && f.x < r2 && f.y < r2 && length(f - vec2(r2)) > r2) { pt = tile_at(c + ivec2(0, -1)); corner_fill = true; }
		else if (!oU && !oR && !op(c + ivec2(1, -1)) && f.x > 1.0 - r2 && f.y < r2 && length(f - vec2(1.0 - r2, r2)) > r2) { pt = tile_at(c + ivec2(0, -1)); corner_fill = true; }
		else if (!oD && !oL && !op(c + ivec2(-1, 1)) && f.x < r2 && f.y > 1.0 - r2 && length(f - vec2(r2, 1.0 - r2)) > r2) { pt = tile_at(c + ivec2(0, 1)); corner_fill = true; }
		else if (!oD && !oR && !op(c + ivec2(1, 1)) && f.x > 1.0 - r2 && f.y > 1.0 - r2 && length(f - vec2(1.0 - r2)) > r2) { pt = tile_at(c + ivec2(0, 1)); corner_fill = true; }
	}
	// domain-warped material lookup: boundaries between two solid materials wiggle organically
	// instead of following the 12 px grid (the solid/open edge itself stays on the grid)
	if (pt != 0 && !corner_fill) {
		vec2 q = px + (vec2(nz(px * 1.7), nz(px * 1.7 + vec2(33.0, 71.0))) - 0.5) * 11.0;
		ivec2 qc = ivec2(floor(q / 12.0));
		int mt = tile_at(qc);
		if (mt != 0 && mt != 4 && abs(qc.x - c.x) <= 1 && abs(qc.y - c.y) <= 1) pt = mt;
	}
	float g = grain(floor(px + 0.5 * hi));
	if (hi > 0.0) {
		// one crumb per world pixel: a round dot instead of a square block
		float dm = 1.0 - smoothstep(0.3, 0.3 + fw * 1.5, length(fract(wpos) - 0.5));
		g = mix(g, mix(0.5, g, dm), hi);
	}
	float b = nz(px * 2.6 + vec2(17.0, 3.0));
	vec3 col;
	float emissive = 0.0;
	if (pt == 0) {
		// sky: transparent (the sky layer shows through), including rounded corners of the surface row
		if (c.y < int(surface_y) || (t != 0 && c.y <= int(surface_y) && oU)) {
			discard;
		}
		vec3 wallc = texelFetch(pal, ivec2(15, 0), 0).rgb * w.x + texelFetch(pal, ivec2(15, 1), 0).rgb * w.y
			+ texelFetch(pal, ivec2(15, 2), 0).rgb * w.z;
		float m = nz(px * 0.7 + vec2(91.0, 13.0));
		col = wallc * (0.78 + 0.4 * m + 0.1 * b);
		col *= 1.0 + 0.07 * sin(px.y * 0.25 + m * 6.0);
		if (g > 0.93) col *= 1.25;
		// ambient occlusion: distance (cell units) to the nearest solid neighbour
		float d = 1.0;
		if (t == 0) {
			if (!oU) d = min(d, f.y);
			if (!oD) d = min(d, 1.0 - f.y);
			if (!oL) d = min(d, f.x);
			if (!oR) d = min(d, 1.0 - f.x);
			if (!op(c + ivec2(-1, -1))) d = min(d, length(f));
			if (!op(c + ivec2(1, -1))) d = min(d, length(f - vec2(1.0, 0.0)));
			if (!op(c + ivec2(-1, 1))) d = min(d, length(f - vec2(0.0, 1.0)));
			if (!op(c + ivec2(1, 1))) d = min(d, length(f - vec2(1.0)));
		} else {
			d = 0.0;
		}
		col *= mix(0.42, 1.0, smoothstep(0.0, 0.8, d));
	} else {
		vec3 base = palc(pt, w);
		col = base;
		if (pt == 1) {
			// loam: crumbly blotches, soft horizontal strata, light crumbs and dark pores
			float s = nz(vec2(px.x * 0.22, px.y * 1.8) + vec2(5.0, 40.0));
			col *= 0.8 + 0.34 * b;
			col *= 1.0 + 0.22 * (s - 0.5);
			if (g > 0.9) col = mix(col, base * 1.4, 0.45);
			else if (g < 0.07) col *= 0.75;
			col *= 1.0 + 0.1 * smoothstep(0.62, 0.7, nz(px * 2.0 + vec2(60.0, 0.0)));
		} else if (pt == 2) {
			// clay: smooth, pale and fine-laminated with a soft waxy sheen - reads as a deposit, not earth
			float lam = fract((px.y + nz(px * 0.45) * 18.0) / 5.0);
			col *= 0.93 + 0.1 * b;
			if (lam < 0.2) col *= 1.07;
			else if (lam > 0.88) col *= 0.93;
			col += vec3(0.07, 0.05, 0.03) * smoothstep(0.55, 0.75, nz(px * 0.35 + vec2(12.0, 90.0)));
			// outside Rustvein a few iron mottles remain (Rootweave gley clay)
			float st = nz(px * 1.4 + vec2(40.0, 7.0));
			col = mix(col, vec3(0.66, 0.27, 0.1), smoothstep(0.62, 0.7, st) * 0.15 * (1.0 - w.y));
				} else if (pt == 3) {
			// rock: blocky blotches with dark cracks and bright flecks
			col *= 0.78 + 0.42 * b;
			float cr = abs(nz(px * 1.3 + vec2(3.0, 77.0)) - 0.5);
			if (cr < 0.02) col *= 0.55;
			else if (cr < 0.035) col *= 1.15;
			if (g > 0.9) col *= 1.3;
		} else if (pt == 9) {
			// granite: massive jointed blocks (warped courses, offset vertical joints), each block its own
			// cold tone, with a few pink feldspar crystals and pale quartz threads
			vec2 wp = px + (vec2(nz(px * 0.6 + vec2(5.0, 9.0)), nz(px * 0.6 + vec2(77.0, 31.0))) - 0.5) * 9.0;
			float rowh = 9.0;
			float row = floor(wp.y / rowh);
			float blw = 15.0 + 6.0 * texture(noise, vec2(row * 3.0 + 0.5, 7.5) / 256.0).g;
			float bx = floor((wp.x + row * 7.3) / blw);
			float bh = texture(noise, (vec2(bx * 5.0, row * 3.0) + 0.5) / 256.0).g;
			col *= 0.8 + 0.32 * bh + 0.1 * b;
			col = mix(col, col * vec3(0.9, 0.95, 1.12), 0.5 * step(0.7, bh));
			float jy = min(fract(wp.y / rowh), 1.0 - fract(wp.y / rowh)) * rowh;
			float jx = min(fract((wp.x + row * 7.3) / blw), 1.0 - fract((wp.x + row * 7.3) / blw)) * blw;
			float joint = min(jy, jx);
			col *= mix(0.5, 1.0, smoothstep(0.3, 0.3 + max(fw, 0.5) * 1.2, joint));
			col *= 1.0 + 0.12 * (1.0 - smoothstep(0.8, 2.0, jy)) * step(fract(wp.y / rowh), 0.5);
			if (g > 0.985) col = mix(col, vec3(0.78, 0.5, 0.52), 0.6);
			float q = abs(nz(px * 0.8 + vec2(11.0, 55.0)) - 0.5);
			if (q < 0.01) col = mix(col, vec3(0.82, 0.8, 0.86), 0.5);
				} else if (pt == 4) {
			col = vec3(0.08, 0.07, 0.08) * (0.8 + 0.5 * b);
		} else if (pt == 5) {
			// root cell: the host loam, darkened along the root channel (the strand is drawn on top)
			col = palc(1, w) * (0.72 + 0.26 * b);
		} else if (pt == 6) {
			// sugar: clustered crystal facets in a syrupy matrix
			// faceted crystals: cells of a coarse lattice, each facet lit by its own random tilt
			vec2 fq = px / 4.0;
			vec2 fi = floor(fq + vec2(0.0, floor(fq.x) * 0.5));
			float h1 = texture(noise, (fi * 7.0 + 0.5) / 256.0).g;
			float k = nz(px * 2.2 + vec2(9.0, 21.0));
			// the crystals sit in a honey-gold syrup that fades into the host loam: one warm golden
			// deposit, not white-on-brown blotches
			vec3 honey = mix(vec3(0.5, 0.29, 0.08), vec3(0.86, 0.6, 0.2), 0.4 + 0.5 * b);
			col = honey * (0.82 + 0.25 * smoothstep(0.2, 0.45, k));
			if (k > 0.42) {
				col = mix(vec3(0.93, 0.8, 0.5), vec3(1.0, 0.96, 0.84), h1);
				if (fract(fq.x + fq.y * 0.5) < 0.14) col = mix(col, honey, 0.55);
				col = mix(col, honey, 1.0 - smoothstep(0.42, 0.5, k));
				if (g > 0.97) col = vec3(1.0);
				emissive = 0.08;
			}
		} else if (pt == 7) {
			// iron ore: near-black rust-stained host rock studded with fat gunmetal nuggets. Each nugget
			// is shaded as a little dome lit from the top-left with a hard white specular dot, and a few
			// of them twinkle - it reads as "metal to dig out", nothing like the earth around it
			// the host is the surrounding ground, darkened and rust-stained, so a vein has no hard tile edge
			vec3 host = mix(palc(3, w) * 0.55, vec3(0.34, 0.15, 0.08), 0.55) * (0.8 + 0.35 * b);
			col = host * (0.85 + 0.3 * g);
			vec2 q = px / 6.0;
			vec2 qi = floor(q);
			float best = 9.0;
			vec2 bo = vec2(0.0);
			float bh = 0.0;
			for (int j = -1; j <= 1; j++) {
				for (int i = -1; i <= 1; i++) {
					vec2 cid = qi + vec2(float(i), float(j));
					float r1 = texture(noise, (cid * 3.0 + 0.5) / 256.0).g;
					float r2 = texture(noise, (cid * 3.0 + vec2(1.0, 0.0) + 0.5) / 256.0).g;
					vec2 o = cid + 0.22 + 0.56 * vec2(r1, r2);
					float d = length(q - o);
					if (d < best) { best = d; bo = q - o; bh = r1 * 0.6 + r2 * 0.4; }
				}
			}
			float rad = 0.22 + 0.32 * bh * bh + 0.06 * nz(px * 0.7);
			if (bh > 0.18 && best < rad) {
				float e = best / rad;
				vec3 n = normalize(vec3(bo / rad, sqrt(max(0.0, 1.0 - e * e)) + 0.2));
				vec3 L = normalize(vec3(-0.55, -0.7, 0.6));
				float dif = max(dot(n, L), 0.0);
				float spec = pow(max(dot(reflect(-L, n), vec3(0.0, 0.0, 1.0)), 0.0), 18.0);
				vec3 metal = mix(vec3(0.42, 0.4, 0.42), vec3(0.72, 0.7, 0.72), bh);
				metal = mix(metal, vec3(0.62, 0.32, 0.16), 0.35 * (1.0 - bh));   // rust-skinned lumps
				col = metal * (0.28 + 0.85 * dif) + vec3(1.0) * spec * 0.9;
				col *= mix(1.0, 0.45, smoothstep(0.78, 1.0, e));   // inked rim
				float tw = 0.5 + 0.5 * sin(TIME * 2.6 + bh * 37.0);
				if (bh > 0.82) col += vec3(0.9, 0.95, 1.0) * spec * tw * 1.4;
			} else {
				// rust bleed around each nugget
				col = mix(col, vec3(0.55, 0.22, 0.08), 0.35 * (1.0 - smoothstep(rad, rad + 0.25, best)) * step(0.18, bh));
			}
			emissive = 0.08;
				} else if (pt == 8) {
			// amber: translucent resin, glowing from within, with dark inclusions
			float k = nz(px * 1.1 + vec2(33.0, 8.0));
			float k2 = nz(px * 0.5 + vec2(3.0, 18.0) + vec2(TIME * 0.6, TIME * 0.25));
			col = mix(vec3(0.42, 0.14, 0.02), vec3(0.92, 0.55, 0.12), k);
			col += vec3(0.2, 0.09, 0.0) * smoothstep(0.55, 0.8, k2);
			if (g > 0.96) col = vec3(1.0, 0.88, 0.6);
			else if (g < 0.04) col *= 0.45;
			emissive = 0.18;
		} else if (pt == 10) {
			float row = floor(px.y / 4.0);
			float bx = fract((px.x + mod(row, 2.0) * 3.0) / 6.0);
			col *= (fract(px.y / 4.0) < 0.25 || bx < 0.17) ? 0.7 : (0.9 + 0.2 * b);
		} else if (pt == 11) {
			// fungus mat: green-grey with white hyphae
			col *= 0.82 + 0.3 * b;
			float hy = abs(nz(px * 1.8 + vec2(1.0, 99.0)) - 0.5);
			if (hy < 0.035) col = mix(col, vec3(0.92, 0.95, 0.8), 0.7);
			emissive = 0.03;
		}
		// rust halo: rock and earth next to an iron vein are stained orange, fading over ~half a tile,
		// so veins pop out of the walls; clay deposits get a soft darker rim against other ground
		if (pt != 7 && pt != 0 && !corner_fill) {
			float halo = 0.0;
			if (tile_at(c + ivec2(1, 0)) == 7) halo = max(halo, 1.0 - (1.0 - f.x) / 0.55);
			if (tile_at(c + ivec2(-1, 0)) == 7) halo = max(halo, 1.0 - f.x / 0.55);
			if (tile_at(c + ivec2(0, 1)) == 7) halo = max(halo, 1.0 - (1.0 - f.y) / 0.55);
			if (tile_at(c + ivec2(0, -1)) == 7) halo = max(halo, 1.0 - f.y / 0.55);
			halo = clamp(halo, 0.0, 1.0) * (0.55 + 0.45 * nz(px * 2.3 + vec2(8.0, 140.0)));
			col = mix(col, vec3(0.86, 0.42, 0.13), halo * 0.65);
		}
		if (pt == 2 && !corner_fill) {
			float de = 1.0;
			int tr = tile_at(c + ivec2(1, 0)); int tl = tile_at(c + ivec2(-1, 0));
			int td = tile_at(c + ivec2(0, 1)); int tu = tile_at(c + ivec2(0, -1));
			if (tr != 2 && tr != 0) de = min(de, 1.0 - f.x);
			if (tl != 2 && tl != 0) de = min(de, f.x);
			if (td != 2 && td != 0) de = min(de, 1.0 - f.y);
			if (tu != 2 && tu != 0) de = min(de, f.y);
			col *= mix(0.7, 1.0, smoothstep(0.0, 0.16, de + (nz(px * 1.7) - 0.5) * 0.12));
		}
		// border mottling: rust + grey gley blotches where Rootweave meets Rustvein,
		// dark scorch + quartz where Rustvein meets Amberdeep
		if (pt != 8 && pt != 6 && pt != 4) {
			float t1 = clamp(w.x * w.y * 4.0, 0.0, 1.0);
			float t2 = clamp(w.y * w.z * 4.0, 0.0, 1.0);
			float m = nz(px * 1.6 + vec2(200.0, 9.0));
			if (t1 > 0.02) {
				if (m > 0.62) col = mix(col, vec3(0.7, 0.36, 0.14), t1 * 0.4);
				else if (m < 0.34) col = mix(col, vec3(0.48, 0.5, 0.5), t1 * 0.25);
			}
			if (t2 > 0.02) {
				col = mix(col, col * 0.55, t2 * smoothstep(0.4, 0.7, m));
				if (abs(m - 0.5) < 0.015) col = mix(col, vec3(0.85, 0.82, 0.8), t2);
			}
		}
		// crisp dark contour where ground meets tunnel (follows the rounded outer corners), so the
		// terrain has the same inked edge as the ants
		if (!corner_fill && t != 0) {
			float de = 1.0;
			if (oU) de = min(de, f.y);
			if (oD) de = min(de, 1.0 - f.y);
			if (oL) de = min(de, f.x);
			if (oR) de = min(de, 1.0 - f.x);
			if (oU && oL && f.x < R && f.y < R) de = min(de, R - length(f - vec2(R)));
			if (oU && oR && f.x > 1.0 - R && f.y < R) de = min(de, R - length(f - vec2(1.0 - R, R)));
			if (oD && oL && f.x < R && f.y > 1.0 - R) de = min(de, R - length(f - vec2(R, 1.0 - R)));
			if (oD && oR && f.x > 1.0 - R && f.y > 1.0 - R) de = min(de, R - length(f - vec2(1.0 - R)));
			float dpx = de * 12.0;
			col *= mix(0.45, 1.0, smoothstep(0.35, 0.35 + max(fw, 0.4), dpx) * 0.6 + 0.4 * smoothstep(0.0, 2.5, dpx));
		}
		// exposed faces: sunlit lip on top, shadow under overhangs, slight side shading
		if (!corner_fill) {
			if (oU) col *= 1.0 + 0.3 * (1.0 - smoothstep(0.0, 0.22, f.y));
			if (oD) col *= 1.0 - 0.38 * (1.0 - smoothstep(0.0, 0.3, 1.0 - f.y));
			if (oL) col *= 1.0 - 0.2 * (1.0 - smoothstep(0.0, 0.18, f.x));
			if (oR) col *= 1.0 - 0.2 * (1.0 - smoothstep(0.0, 0.18, 1.0 - f.x));
		}
	}
	float expo = texelFetch(pal, ivec2(14, 0), 0).r * w.x + texelFetch(pal, ivec2(14, 1), 0).r * w.y
		+ texelFetch(pal, ivec2(14, 2), 0).r * w.z;
	float amb = expo * mix(1.0, 0.82, clamp(depth / 200.0, 0.0, 1.0));
	vec3 L = texture(lightmap, cf / grid).rgb;
	float lk = pt == 8 ? 0.35 : 1.2;
	vec3 outc = col * amb + col * L * lk + L * (pt == 0 ? 0.18 : 0.03) + col * emissive;
	COLOR = vec4(outc, 1.0);
}
