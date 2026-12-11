shader_type canvas_item;
render_mode blend_mix;
// Procedural side-view ant, one quad per ant (MultiMesh). Local units = world px at size 1,
// x = forward, y = down (feet at y = GROUND). Gait / antennae / pose arrive per instance:
//   INSTANCE_CUSTOM.x = gait phase (radians)
//   INSTANCE_CUSTOM.y = caste index + stride amount (fract, 0..0.98)
//   INSTANCE_CUSTOM.z = carry slot + near antenna angle (fract, encoded)
//   INSTANCE_CUSTOM.w = groom level (int 0..15) + far antenna angle (fract, encoded)
//   COLOR             = per-ant tint (multiplies body colour)
// Legs and antennae joints are solved once per vertex and handed to the fragment as flat varyings.

uniform vec4 c_shape[8];
uniform vec4 c_shape2[8];
uniform vec4 c_col[8];
uniform vec4 carry_pal[13];

const float GROUND = 3.7;


varying vec2 lp;
varying flat vec4 v_a;     // caste, groom, carry slot, stride
varying flat vec4 v_tint;
varying flat vec4 v_an;    // near antenna elbow.xy, tip.xy
varying flat vec4 v_af;    // far antenna
varying flat vec4 v_l0;    // near legs: knee.xy, foot.xy
varying flat vec4 v_l1;
varying flat vec4 v_l2;
varying flat vec4 v_l3;    // far legs
varying flat vec4 v_l4;
varying flat vec4 v_l5;

vec2 head_c(vec4 s) { return vec2(2.0 + 1.2 * s.x, -0.6 - 0.15 * (s.x - 1.0)); }

vec4 solve_leg(float phase, float off, vec2 hip, float foot_x, vec2 kn, float stride, float ll) {
	float A = 1.4 * ll;
	float u = fract(phase / TAU + off);
	float x;
	float lift;
	if (u < 0.5) {
		x = A - (u * 2.0) * 2.0 * A;   // stance: foot slides back as the body passes over it
		lift = 0.0;
	} else {
		float v = (u - 0.5) * 2.0;     // swing: lift and reach forward
		x = -A + smoothstep(0.0, 1.0, v) * 2.0 * A;
		lift = sin(v * 3.14159) * 1.0;
	}
	vec2 foot = vec2(foot_x * ll + x * stride, GROUND - lift * stride);
	vec2 knee = hip + kn * ll + vec2(0.35 * (foot.x - foot_x * ll), -lift * 0.45 * stride);
	return vec4(knee, foot);
}

vec4 solve_antenna(vec2 base, float a, float len) {
	float th = -1.05 + a * 0.55;            // scape: up and forward
	vec2 e = base + 1.75 * len * vec2(cos(th), sin(th));
	float th2 = th + 1.35 + a * 0.45;       // funiculus: elbowed forward / down
	vec2 t = e + 2.4 * len * vec2(cos(th2), sin(th2));
	return vec4(e, t);
}

void vertex() {
	lp = VERTEX;
	vec4 cu = INSTANCE_CUSTOM;
	float phase = cu.x;
	int ci = clamp(int(floor(cu.y)), 0, 7);
	float stride = fract(cu.y) / 0.98;
	float slot = floor(cu.z);
	float an_n = fract(cu.z) * 3.2 - 1.2;
	float groom = floor(cu.w) / 15.0;
	float an_f = fract(cu.w) * 3.2 - 1.2;
	v_a = vec4(float(ci), groom, slot, stride);
	v_tint = COLOR;
	vec4 s = c_shape[ci];
	vec4 s2 = c_shape2[ci];
	float ll = s.w;
	float tx = s2.x;
	// near tripod A = front + rear, far tripod B = middle (and vice versa)
	v_l0 = solve_leg(phase, 0.0, vec2(1.15 * tx, 0.5), 4.0, vec2(1.35, -0.55), stride, ll);
	v_l1 = solve_leg(phase, 0.5, vec2(0.4 * tx, 0.62), 0.9, vec2(0.25, -0.8), stride, ll);
	v_l2 = solve_leg(phase, 0.0, vec2(-0.35 * tx, 0.55), -3.6, vec2(-1.55, -0.6), stride, ll);
	v_l3 = solve_leg(phase, 0.5, vec2(1.45 * tx, 0.35), 3.3, vec2(1.2, -0.7), stride, ll);
	v_l4 = solve_leg(phase, 0.0, vec2(0.7 * tx, 0.45), 1.7, vec2(0.35, -0.9), stride, ll);
	v_l5 = solve_leg(phase, 0.5, vec2(-0.05 * tx, 0.4), -2.8, vec2(-1.4, -0.7), stride, ll);
	vec2 hc = head_c(s);
	// grooming: near foreleg reaches up to the head and strokes the antenna
	float gw = sin(TIME * 9.0 + cu.x) * 0.35 * groom;
	vec2 gfoot = hc + vec2(0.9 + gw, 0.3 * s.x - gw);
	vec2 gknee = vec2(1.6 * tx, -1.6);
	v_l0 = mix(v_l0, vec4(gknee, gfoot), groom);
	vec2 ab = hc + vec2(0.35, -0.75) * s.x;
	v_an = solve_antenna(ab, an_n + groom * 1.2, s2.y);
	v_af = solve_antenna(ab + vec2(0.3, -0.1), an_f + groom * 1.0, s2.y);
}

float sd_cap(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h) - r;
}

vec2 rot(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * p.x + s * p.y, -s * p.x + c * p.y);
}

float sd_ell(vec2 p, vec2 c, vec2 r, float a) {
	vec2 q = rot(p - c, a) / r;
	return (length(q) - 1.0) * min(r.x, r.y);
}

// pseudo-3D shading of an ellipsoid segment, light from the ant's upper front
vec3 shade(vec2 p, vec2 c, vec2 r, float a, vec3 base, float sheen) {
	vec2 q = rot(p - c, a) / r;
	float z = sqrt(max(0.0, 1.0 - dot(q, q)));
	vec3 n = normalize(vec3(q * 0.9, z));
	vec3 L = normalize(vec3(0.35, -0.8, 0.5));
	float d = max(dot(n, L), 0.0);
	float sp = pow(max(dot(reflect(-L, n), vec3(0.0, 0.0, 1.0)), 0.0), 14.0);
	float rim = pow(1.0 - z, 3.0) * 0.25;
	return base * (0.42 + 0.8 * d) + vec3(sp * sheen * 0.85) + base * rim;
}

float cov(float sd, float aa) { return clamp(0.5 - sd / aa, 0.0, 1.0); }

void paint(inout vec4 acc, vec3 c, float a) {
	acc.rgb = acc.rgb * (1.0 - a) + c * a;   // premultiplied "over"
	acc.a = acc.a + a * (1.0 - acc.a);
}

// outline darkening so the ant reads on any background
vec3 edge(vec3 c, float sd, float aa) {
	return c * mix(0.55, 1.0, smoothstep(-1.1 * aa, -0.15 * aa - 0.25, sd));
}

void leg(inout vec4 acc, vec2 p, vec2 hip, vec4 l, float th, vec3 col, float aa) {
	float r1 = max(0.3 * th, 0.42 * aa);
	float r2 = max(0.2 * th, 0.36 * aa);
	float d = min(sd_cap(p, hip, l.xy, r1), sd_cap(p, l.xy, l.zw, r2));
	// tarsus: tiny foot pad along the ground
	d = min(d, sd_cap(p, l.zw, l.zw + vec2(0.55, 0.0), max(0.17 * th, 0.3 * aa)));
	paint(acc, col, cov(d, aa));
}

void antenna(inout vec4 acc, vec2 p, vec2 base, vec4 an, float len, vec3 col, float aa) {
	float r = max(0.2, 0.32 * aa);
	float d = min(sd_cap(p, base, an.xy, r), sd_cap(p, an.xy, an.zw, r * 0.9));
	d = min(d, length(p - an.zw) - max(0.36 * len, 0.4 * aa));  // clubbed tip
	paint(acc, col, cov(d, aa));
}

void fragment() {
	vec2 p = lp;
	float aa = max(length(fwidth(p)), 0.02) * 0.9;
	int ci = int(v_a.x + 0.5);
	vec4 s = c_shape[ci];
	vec4 s2 = c_shape2[ci];
	vec4 cc = c_col[ci];
	vec3 base = cc.rgb * v_tint.rgb;
	float sheen = cc.a;
	float tx = s2.x;
	float gs = s.z;
	float hs = s.x;
	float th = s2.z;
	vec4 acc = vec4(0.0);

	// contact shadow on the surface under the ant
	float sh = sd_ell(p, vec2(-0.6 - gs, GROUND + 0.35), vec2(4.6 + 1.6 * gs, 0.75), 0.0);
	acc.a = clamp(0.5 - sh / 1.2, 0.0, 1.0) * 0.32;

	vec3 far_c = base * 0.42;
	vec3 near_c = base * 0.78;
	vec2 hc = head_c(s);
	vec2 hr = vec2(1.4, 1.02) * hs;
	vec2 ab = hc + vec2(0.35, -0.75) * hs;

	// --- far side (behind body)
	leg(acc, p, vec2(1.45 * tx, 0.35), v_l3, th, far_c, aa);
	leg(acc, p, vec2(0.7 * tx, 0.45), v_l4, th, far_c, aa);
	leg(acc, p, vec2(-0.05 * tx, 0.4), v_l5, th, far_c, aa);
	antenna(acc, p, ab + vec2(0.3, -0.1), v_af, s2.y, far_c, aa);
	vec2 mb = hc + vec2(0.75, 0.75) * hs;   // mandible base
	float ms = s.y;
	float mt = sqrt(ms);
	// mandible: stout base, curved tapering blade with a hooked tip
	vec2 m1 = mb + vec2(1.1, -0.05) * ms;
	vec2 m2 = mb + vec2(1.75, 0.35) * ms;
	vec2 m3 = mb + vec2(1.85, 0.8) * ms;
	vec2 fo = vec2(0.25, -0.15);
	float dmf = min(min(sd_cap(p, mb + fo, m1 + fo, 0.34 * mt), sd_cap(p, m1 + fo, m2 + fo, 0.24 * mt)), sd_cap(p, m2 + fo, m3 + fo, 0.13 * mt));
	paint(acc, far_c * 1.1, cov(dmf, aa));

	// --- body segments, rear to front
	vec2 gc = vec2(-2.15 - 2.35 * gs, 0.05 + 0.25 * (gs - 1.0));
	vec2 gr = vec2(2.45, 1.8) * gs;
	float ga = -0.12;
	float dg = sd_ell(p, gc, gr, ga);
	vec3 gcol = shade(p, gc, gr, ga, base, sheen);
	// faint tergite banding on the gaster
	vec2 gq = rot(p - gc, ga) / gr;
	gcol *= 1.0 - s2.w * 0.35 * smoothstep(0.55, 0.95, sin(gq.x * 7.5 + 1.2) * 0.5 + 0.5);
	paint(acc, edge(gcol, dg, aa), cov(dg, aa));

	vec2 pc = vec2(-1.55 * tx, 0.05);
	float dp = min(length(p - pc) - 0.62, sd_cap(p, pc, vec2(-0.9 * tx, -0.1), 0.36));
	paint(acc, edge(shade(p, pc, vec2(0.7), 0.0, base, sheen), dp, aa), cov(dp, aa));

	vec2 tc = vec2(0.25 * tx, -0.25);
	vec2 tr = vec2(1.75 * tx, 1.0 * (0.85 + 0.15 * tx));
	float ta = -0.18;
	float dt = sd_ell(p, tc, tr, ta);
	// propodeum bump at the back of the thorax
	dt = min(dt, length(p - vec2(-0.95 * tx, -0.55)) - 0.62 * tx);
	paint(acc, edge(shade(p, tc, tr, ta, base, sheen), dt, aa), cov(dt, aa));

	float ha = 0.5;
	float dh = sd_ell(p, hc, hr, ha);
	vec3 hcol = shade(p, hc, hr, ha, base * (ci == 1 ? 0.8 : 1.0), sheen);
	paint(acc, edge(hcol, dh, aa), cov(dh, aa));
	// compound eye with a glint
	vec2 ec = hc + vec2(0.3, -0.25) * hs;
	float de = length(p - ec) - max(0.38 * hs, 0.35 * aa);
	paint(acc, vec3(0.05, 0.04, 0.04), cov(de, aa) * 0.9);
	float dgl = length(p - ec - vec2(0.12, -0.12) * hs) - max(0.12 * hs, 0.2 * aa);
	paint(acc, vec3(0.95), cov(dgl, aa) * 0.75);

	// carried item, gripped between the mandibles
	float slot = v_a.z;
	if (slot > 0.5) {
		vec4 ic = carry_pal[int(slot + 0.5)];
		vec2 cpos = mb + vec2(1.3, 0.45) * ms + vec2(1.0, 0.45);
		float cr = 1.35;
		float dc = length(p - cpos) - cr;
		vec3 icol = shade(p, cpos, vec2(cr), 0.0, ic.rgb, 0.6);
		paint(acc, edge(icol, dc, aa), cov(dc, aa));
	}
	// near mandible
	float dmn = min(min(sd_cap(p, mb, m1, 0.36 * mt), sd_cap(p, m1, m2, 0.26 * mt)), sd_cap(p, m2, m3, 0.14 * mt));
	paint(acc, edge(base * 0.95 + 0.04, dmn, aa), cov(dmn, aa));

	// --- near side (over body)
	leg(acc, p, vec2(1.15 * tx, 0.5), v_l0, th, near_c, aa);
	leg(acc, p, vec2(0.4 * tx, 0.62), v_l1, th, near_c, aa);
	leg(acc, p, vec2(-0.35 * tx, 0.55), v_l2, th, near_c, aa);
	antenna(acc, p, ab, v_an, s2.y, near_c * 1.1, aa);

	if (acc.a < 0.003) {
		discard;
	}
	COLOR = vec4(acc.rgb / acc.a, acc.a);
}
