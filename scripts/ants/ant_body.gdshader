shader_type canvas_item;
render_mode blend_mix;
// Procedural TOP-DOWN ant, one quad per ant (MultiMesh). One drawing for every heading: the colony
// rotates the instance continuously, so the ant never swaps between pre-drawn poses.
// Local units = world px at size 1; x = forward (head), y = the ant's right side.
//   INSTANCE_CUSTOM.x = gait phase (radians)
//   INSTANCE_CUSTOM.y = caste index + stride amount (fract, 0..0.98)
//   INSTANCE_CUSTOM.z = carry slot + left antenna sweep (fract, encoded)
//   INSTANCE_CUSTOM.w = groom level (int 0..15) + right antenna sweep (fract, encoded)
//   COLOR.rgb         = per-ant tint (multiplies the species colour)
//   COLOR.a           = climb height 0..1 (ant walking over another: bigger shadow, offset)
// Gait = alternating tripod: L1 R2 L3 swing while R1 L2 R3 push, then swap. Joints are solved per
// vertex and passed to the fragment as flat varyings.

uniform vec4 c_shape[8];   // head, mandible, gaster, leg length
uniform vec4 c_shape2[8];  // thorax, antenna length, leg thickness, gaster banding
uniform vec4 c_col[8];     // rgb = subtle per-caste brightness on the ONE species colour, a = sheen
uniform vec3 species = vec3(0.70, 0.29, 0.13);  // rust-red wood ant (head + thorax)
uniform vec4 carry_pal[13];

varying vec2 lp;
varying flat vec4 v_a;     // caste, groom, carry slot, stride
varying flat vec4 v_tint;
varying flat vec4 v_anl;   // left antenna elbow.xy, tip.xy
varying flat vec4 v_anr;
varying flat vec4 v_l0;    // left legs (front, mid, rear): knee.xy, foot.xy
varying flat vec4 v_l1;
varying flat vec4 v_l2;
varying flat vec4 v_r0;    // right legs
varying flat vec4 v_r1;
varying flat vec4 v_r2;

const float A = 2.1;       // foot reach fore/aft of its rest spot (stride = 4A per gait cycle)

const vec2 KF = vec2(-0.6, -0.8);
const vec2 KM = vec2(0.8, -0.35);
const vec2 KR = vec2(0.75, -0.8);

float head_x(vec4 s) { return 2.35 + 1.3 * s.x; }

// side = -1 left, +1 right. rest = foot rest spot for the LEFT side (y negative).
vec4 solve_leg(float phase, float off, vec2 hip, vec2 rest, vec2 kn, float side, float stride, float ll) {
	float u = fract(phase / 6.2831853 + off);
	float x;
	float lift;
	if (u < 0.5) {
		x = A - u * 4.0 * A;              // stance: planted foot slides back as the body passes
		lift = 0.0;
	} else {
		float v = (u - 0.5) * 2.0;        // swing: lift and reach forward
		x = -A + smoothstep(0.0, 1.0, v) * 2.0 * A;
		lift = sin(v * 3.14159);
	}
	vec2 h = vec2(hip.x, hip.y * side);
	// a lifted foot is drawn tucked a little toward the body (seen from above)
	vec2 foot = vec2(rest.x * ll + x * stride * ll, side * (abs(rest.y) * ll - lift * 0.7 * stride));
	// knee: off the hip-foot midpoint (kn is given for the left side; mirrored for the right)
	vec2 knee = (h + foot) * 0.5 + vec2(kn.x, -kn.y * side) * ll;
	return vec4(knee, foot);
}

vec4 solve_antenna(vec2 base, float sweep, float side, float len) {
	// scape: out to the side and forward; funiculus: elbowed forward, sweeping
	float th = side * (1.05 - sweep * 0.35);
	vec2 e = base + 1.65 * len * vec2(cos(th), sin(th));
	float th2 = side * (0.15 + sweep * 0.55);
	vec2 t = e + 2.35 * len * vec2(cos(th2), sin(th2));
	return vec4(e, t);
}

void vertex() {
	lp = VERTEX;
	vec4 cu = INSTANCE_CUSTOM;
	float phase = cu.x;
	int ci = clamp(int(floor(cu.y)), 0, 7);
	float stride = fract(cu.y) / 0.98;
	float slot = floor(cu.z);
	float an_l = fract(cu.z) * 3.2 - 1.2;
	float groom = floor(cu.w) / 15.0;
	float an_r = fract(cu.w) * 3.2 - 1.2;
	v_a = vec4(float(ci), groom, slot, stride);
	v_tint = COLOR;
	vec4 s = c_shape[ci];
	vec4 s2 = c_shape2[ci];
	float ll = s.w;
	float tx = s2.x;
	vec2 hf = vec2(1.25 * tx, 0.55 * tx);
	vec2 hm = vec2(0.45 * tx, 0.7 * tx);
	vec2 hr = vec2(-0.35 * tx, 0.6 * tx);
	// tripod A = L-front, R-mid, L-rear (offset 0); tripod B = the other three (offset 0.5)
	v_l0 = solve_leg(phase, 0.0, hf, vec2(3.7, -3.0), KF, -1.0, stride, ll);
	v_l1 = solve_leg(phase, 0.5, hm, vec2(0.5, -3.9), KM, -1.0, stride, ll);
	v_l2 = solve_leg(phase, 0.0, hr, vec2(-3.5, -3.5), KR, -1.0, stride, ll);
	v_r0 = solve_leg(phase, 0.5, hf, vec2(3.7, -3.0), KF, 1.0, stride, ll);
	v_r1 = solve_leg(phase, 0.0, hm, vec2(0.5, -3.9), KM, 1.0, stride, ll);
	v_r2 = solve_leg(phase, 0.5, hr, vec2(-3.5, -3.5), KR, 1.0, stride, ll);
	float hx = head_x(s);
	// grooming: both forelegs reach up to the head and stroke the antennae
	float gw = sin(TIME * 11.0 + cu.x) * 0.5 * groom;
	vec4 gl = vec4(hx - 0.6, -2.0, hx + 0.5 + gw, -0.9);
	vec4 gr = vec4(hx - 0.6, 2.0, hx + 0.5 - gw, 0.9);
	v_l0 = mix(v_l0, gl, groom);
	v_r0 = mix(v_r0, gr, groom);
	vec2 ab = vec2(hx + 0.85 * s.x, 0.0);
	v_anl = solve_antenna(ab + vec2(0.0, -0.55 * s.x), an_l - groom * 0.9, -1.0, s2.y);
	v_anr = solve_antenna(ab + vec2(0.0, 0.55 * s.x), an_r - groom * 0.9, 1.0, s2.y);
}

float sd_cap(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h) - r;
}

float sd_ell(vec2 p, vec2 c, vec2 r) {
	vec2 q = (p - c) / r;
	return (length(q) - 1.0) * min(r.x, r.y);
}

// ellipsoid seen from above: lit from the screen (z), with a glossy ridge highlight along the spine
vec3 shade(vec2 p, vec2 c, vec2 r, vec3 base, float sheen) {
	vec2 q = (p - c) / r;
	float z = sqrt(max(0.0, 1.0 - dot(q, q)));
	vec3 n = normalize(vec3(q * 0.95, z));
	vec3 L = normalize(vec3(-0.25, -0.35, 0.9));
	float d = max(dot(n, L), 0.0);
	float sp = pow(max(dot(reflect(-L, n), vec3(0.0, 0.0, 1.0)), 0.0), 18.0);
	return base * (0.35 + 0.85 * d) + vec3(sp * sheen);
}

float cov(float sd, float aa) { return clamp(0.5 - sd / aa, 0.0, 1.0); }

void paint(inout vec4 acc, vec3 c, float a) {
	acc.rgb = acc.rgb * (1.0 - a) + c * a;   // premultiplied "over"
	acc.a = acc.a + a * (1.0 - acc.a);
}

// thick dark outline band so the silhouette reads at small zoom on any background
vec3 edge(vec3 c, float sd, float aa) {
	return c * mix(0.45, 1.0, smoothstep(-0.45 - 0.9 * aa, -0.1, sd));
}

void leg(inout vec4 acc, vec2 p, vec2 hip, vec4 l, float th, vec3 col, float aa) {
	// femur thicker than tibia; tarsus a short fine hook
	float r1 = max(0.42 * th, 0.5 * aa);
	float r2 = max(0.28 * th, 0.42 * aa);
	float d = min(sd_cap(p, hip, l.xy, r1), sd_cap(p, l.xy, l.zw, r2));
	vec2 tdir = normalize(l.zw - l.xy);
	d = min(d, sd_cap(p, l.zw, l.zw + tdir * 0.8, max(0.18 * th, 0.35 * aa)));
	// knee joint dot
	d = min(d, length(p - l.xy) - max(0.45 * th, 0.5 * aa));
	paint(acc, col, cov(d, aa));
}

void antenna(inout vec4 acc, vec2 p, vec2 base, vec4 an, float len, vec3 col, float aa) {
	float r = max(0.22, 0.38 * aa);
	float d = min(sd_cap(p, base, an.xy, r), sd_cap(p, an.xy, an.zw, r * 0.9));
	d = min(d, length(p - an.zw) - max(0.38 * len, 0.45 * aa));  // clubbed tip
	paint(acc, col, cov(d, aa));
}

void fragment() {
	vec2 p = lp;
	float aa = max(length(fwidth(p)), 0.02) * 0.9;
	int ci = int(v_a.x + 0.5);
	vec4 s = c_shape[ci];
	vec4 s2 = c_shape2[ci];
	vec4 cc = c_col[ci];
	float aa0 = max(length(fwidth(lp)), 0.02) * 0.9;
	// darker, richer body when seen small (overview), full rust-red detail up close
	vec3 base = species * cc.rgb * v_tint.rgb * mix(1.0, 0.72, smoothstep(0.16, 0.42, aa0));
	vec3 gbase = base * vec3(0.58, 0.47, 0.45);   // same species: darker glossy chestnut gaster
	float hgt = v_tint.a;
	float sheen = cc.a;
	float tx = s2.x;
	float gs = s.z;
	float hs = s.x;
	float th = s2.z;
	vec4 acc = vec4(0.0);

	// soft drop shadow under the body (offset down-right, as if lit from the viewer's upper left)
	vec2 sp = p - vec2(0.5, 0.7) - vec2(1.6, 2.2) * hgt;   // climbing ants cast a longer, offset shadow
	float shd = min(sd_ell(sp, vec2(-1.6 - 1.6 * gs, 0.0), vec2(3.0 * gs, 2.4 * gs)), sd_ell(sp, vec2(1.6, 0.0), vec2(4.0 * hs, 1.9 * hs)));
	acc.a = clamp(0.5 - shd / (1.6 + hgt), 0.0, 1.0) * (0.4 + 0.15 * hgt);

	vec3 leg_c = base * 0.62;
	float hx = head_x(s);

	// --- legs (under the body)
	leg(acc, p, vec2(1.25 * tx, -0.55 * tx), v_l0, th, leg_c, aa);
	leg(acc, p, vec2(0.45 * tx, -0.7 * tx), v_l1, th, leg_c, aa);
	leg(acc, p, vec2(-0.35 * tx, -0.6 * tx), v_l2, th, leg_c, aa);
	leg(acc, p, vec2(1.25 * tx, 0.55 * tx), v_r0, th, leg_c, aa);
	leg(acc, p, vec2(0.45 * tx, 0.7 * tx), v_r1, th, leg_c, aa);
	leg(acc, p, vec2(-0.35 * tx, 0.6 * tx), v_r2, th, leg_c, aa);

	// --- gaster (abdomen) with tergite bands
	vec2 gr = vec2(2.55, 2.0) * gs;
	vec2 gc = vec2(-1.75 * tx - gr.x + 0.2, 0.0);
	float dg = sd_ell(p, gc, gr);

	// pale rim light around the body silhouette, faded in as the camera zooms out: at overview zoom
	// the dark ant then pops off the reddish earth instead of melting into it (aa ~ world px/pixel)
	float rim_k = smoothstep(0.16, 0.42, aa);
	if (rim_k > 0.0) {
		vec2 hc0 = vec2(hx, 0.0);
		float db = min(dg, sd_ell(p, vec2(0.35 * tx, 0.0), vec2(1.55, 0.78) * tx));
		db = min(db, sd_ell(p, hc0, vec2(1.45, 1.3) * hs));
		db = min(db, sd_ell(p, vec2(-1.3 * tx, 0.0), vec2(0.6, 0.55) * tx));
		float rw = clamp(aa * 0.8, 0.2, 0.55);
		paint(acc, vec3(0.95, 0.78, 0.55), cov(db - rw, aa * 0.7) * rim_k * 0.42);
	}
	vec3 gcol = shade(p, gc, gr, gbase, sheen + 0.25);
	vec2 gq = (p - gc) / gr;
	gcol *= 1.0 - s2.w * 0.45 * smoothstep(0.6, 0.95, sin(gq.x * 7.0 + 1.0) * 0.5 + 0.5);
	paint(acc, edge(gcol, dg, aa), cov(dg, aa));

	// --- petiole node (the "waist")
	vec2 pc = vec2(-1.3 * tx, 0.0);
	float dp = min(sd_ell(p, pc, vec2(0.6, 0.55) * tx), sd_cap(p, pc, vec2(-0.4 * tx, 0.0), 0.3));
	paint(acc, edge(shade(p, pc, vec2(0.6) * tx, base * 0.8, sheen), dp, aa), cov(dp, aa));

	// --- mesosoma (thorax): pronotum bulge + narrower rear
	vec2 tc = vec2(0.35 * tx, 0.0);
	vec2 tr = vec2(1.55, 0.78) * tx;
	float dt = min(sd_ell(p, tc, tr), sd_ell(p, vec2(1.2 * tx, 0.0), vec2(0.85, 0.95) * tx));
	paint(acc, edge(shade(p, tc + vec2(0.4, 0.0), tr + vec2(0.4, 0.2), base, sheen), dt, aa), cov(dt, aa));

	// --- mandibles (curved, closing toward the midline)
	float ms = s.y;
	vec2 mb = vec2(hx + 1.0 * hs, 0.0);
	float dm = 1e5;
	for (int k = 0; k < 2; k++) {
		float sd = k == 0 ? -1.0 : 1.0;
		vec2 a0 = mb + vec2(0.0, sd * 0.75 * hs);
		vec2 a1 = mb + vec2(0.9 * ms, sd * 0.85 * hs);
		vec2 a2 = mb + vec2(1.55 * ms, sd * 0.25 * ms);
		dm = min(dm, min(sd_cap(p, a0, a1, 0.36 * sqrt(ms)), sd_cap(p, a1, a2, 0.22 * sqrt(ms))));
	}
	paint(acc, edge(base * 0.55, dm, aa), cov(dm, aa));

	// --- carried item gripped in the jaws
	float slot = v_a.z;
	if (slot > 0.5) {
		vec4 ic = carry_pal[int(slot + 0.5)];
		vec2 cpos = mb + vec2(1.3 * ms + 1.0, 0.0);
		// big and bright, with a dark rim, so "laden in / empty out" reads at overview zoom
		float cr = 2.05;
		vec2 cpos2 = cpos + vec2(0.35, 0.0);
		float dc = sd_ell(p, cpos2, vec2(cr, cr * 0.88));
		vec3 icol = mix(ic.rgb, shade(p, cpos2, vec2(cr), ic.rgb, 0.6), 0.45);
		paint(acc, icol * mix(0.4, 1.05, smoothstep(-0.5, -0.2, dc)), cov(dc, aa));
	}

	// --- head: slightly heart-shaped (wider at the back), eyes on the sides
	vec2 hc = vec2(hx, 0.0);
	vec2 hr = vec2(1.45, 1.3) * hs;
	float dh = min(sd_ell(p, hc, hr), sd_ell(p, hc - vec2(0.45 * hs, 0.0), vec2(0.95, 1.38) * hs));
	vec3 hcol = shade(p, hc, hr, base * (ci == 1 || ci == 2 ? 0.86 : 0.95), sheen);
	paint(acc, edge(hcol, dh, aa), cov(dh, aa));
	for (int k = 0; k < 2; k++) {
		float sd = k == 0 ? -1.0 : 1.0;
		vec2 ec = hc + vec2(0.15, sd * 0.95) * hs;
		float de = sd_ell(p, ec, vec2(0.42, 0.32) * hs);
		paint(acc, vec3(0.03, 0.03, 0.035), cov(de, aa) * 0.95);
		float dgl = length(p - ec - vec2(-0.1, -0.08) * hs) - max(0.12 * hs, 0.18 * aa);
		paint(acc, vec3(0.9), cov(dgl, aa) * 0.6);
	}

	// --- antennae over everything
	vec2 ab = vec2(hx + 0.85 * hs, 0.0);
	vec3 an_c = base * 0.62;
	antenna(acc, p, ab + vec2(0.0, -0.55 * hs), v_anl, s2.y, an_c, aa);
	antenna(acc, p, ab + vec2(0.0, 0.55 * hs), v_anr, s2.y, an_c, aa);

	if (acc.a < 0.003) {
		discard;
	}
	COLOR = vec4(acc.rgb / acc.a, acc.a);
}
