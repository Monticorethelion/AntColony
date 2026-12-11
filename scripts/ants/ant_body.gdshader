shader_type canvas_item;
render_mode blend_mix;
// Procedural SIDE-VIEW (profile) ant, one quad per ant (MultiMesh). The world is a cross-section, so
// ants are drawn the way you see them through an ant-farm glass: body above, six legs below with
// their feet planted on the surface the ant clings to.
// Local units = world px at size 1; +x = forward (head), +y = DOWN toward the surface it walks on
// (the colony builds the instance basis so +y always points into the floor / wall / ceiling).
// The ground line is local y = G.
//   INSTANCE_CUSTOM.x = gait phase (radians)
//   INSTANCE_CUSTOM.y = caste index + stride amount (fract, 0..0.98)
//   INSTANCE_CUSTOM.z = carry slot + near antenna sweep (fract, encoded)
//   INSTANCE_CUSTOM.w = groom level (int 0..15) + far antenna sweep (fract, encoded)
//   COLOR.rgb         = per-ant tint (multiplies the species colour; dimmed for ants further back)
//   COLOR.a           = depth 0..1 (0 = against the glass, 1 = passing behind): hazes the colour
// Gait = alternating tripod: near-front, far-mid, near-rear swing while the other three push.
// Legs are two-bone IK with fixed segment lengths (no stretchy legs), solved per vertex.

uniform vec4 c_shape[8];   // head, mandible, gaster, leg length
uniform vec4 c_shape2[8];  // thorax, antenna length, leg thickness, gaster banding
uniform vec4 c_col[8];     // rgb = per-caste head + mesosoma colour (x species), a = sheen
uniform vec4 c_gas[8];     // rgb = per-caste gaster colour (x species), a = rim strength
uniform vec3 species = vec3(1.0);
uniform vec3 rim_col = vec3(0.98, 0.8, 0.52);
uniform vec4 carry_pal[13];
// busy deep terrain: a soft dark pool behind each ant (0 = off) and a stronger light rim, so the
// colony reads against bright ore speckle (the main game raises these with depth)
uniform float halo = 0.0;
uniform float rim_boost = 0.0;
// deep down (near-black rock): each ant carries a faint bioluminescent lantern, a soft cool-green
// light pool round it, and its rim takes the same cool glow, so the colony reads at phone size
uniform float lantern = 0.0;
uniform vec3 lantern_col = vec3(0.5, 1.0, 0.82);

varying vec2 lp;
varying flat vec4 v_a;     // caste, groom, carry slot, stride
varying flat vec4 v_tint;
varying flat vec4 v_ann;   // near antenna elbow.xy, tip.xy
varying flat vec4 v_anf;   // far antenna
varying flat vec4 v_n0;    // near legs (front, mid, rear): knee.xy, foot.xy
varying flat vec4 v_n1;
varying flat vec4 v_n2;
varying flat vec4 v_f0;    // far legs
varying flat vec4 v_f1;
varying flat vec4 v_f2;

const float G = 2.9;       // ground line (feet), local y
const float A = 1.8;       // foot reach fore/aft of its rest spot (stride = 4A per gait cycle)

// hips (near side); far hips sit a touch further forward + higher (seen through the body)
const vec2 HF = vec2(1.05, -0.35);
const vec2 HM = vec2(0.15, -0.3);
const vec2 HR = vec2(-0.65, -0.35);
const vec2 FAR_OFF = vec2(0.3, -0.25);

float head_x(vec4 s) { return 2.0 + 1.25 * s.x; }

// two-bone leg: hip -> knee -> foot with femur l1, tibia l2; bend = +1 knee forward-up, -1 back-up
vec2 knee_of(vec2 hip, vec2 foot, float l1, float l2, float bend) {
	vec2 d = foot - hip;
	float D = clamp(length(d), 0.3, (l1 + l2) * 0.985);
	vec2 u = normalize(d);
	float a = (l1 * l1 - l2 * l2 + D * D) / (2.0 * D);
	float h = sqrt(max(l1 * l1 - a * a, 0.0));
	vec2 perp = vec2(u.y, -u.x) * bend;   // for a leg pointing down: (+) = forward-up
	return hip + u * a + perp * h;
}

vec4 solve_leg(float phase, float off, vec2 hip, float rest_x, float l1, float l2, float bend, float stride, float ll, float g) {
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
	vec2 foot = vec2(rest_x * ll + x * stride * ll, g - lift * 1.1 * stride);
	return vec4(knee_of(hip, foot, l1 * ll, l2 * ll, bend), foot);
}

// elbowed antenna: scape up from the head, funiculus forward; sweep 0 = raised, ~1.2 = tapping the ground
vec4 solve_antenna(vec2 base, float sweep, float len) {
	float th1 = -1.2 + 0.22 * sweep;
	vec2 e = base + 1.6 * len * vec2(cos(th1), sin(th1));
	float th2 = -0.55 + 0.8 * sweep;
	vec2 t = e + 2.5 * len * vec2(cos(th2), sin(th2));
	t.y = min(t.y, G - 0.2);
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
	vec2 hf = HF * vec2(tx, 1.0);
	vec2 hm = HM * vec2(tx, 1.0);
	vec2 hr = HR * vec2(tx, 1.0);
	float gf = G - 0.35;   // far feet stand a little "higher" (further back on the floor)
	// tripod A = near-front, far-mid, near-rear (offset 0); tripod B = the other three (offset 0.5)
	v_n0 = solve_leg(phase, 0.0, hf, 3.0, 1.8, 3.25, 1.0, stride, ll, G);
	v_n1 = solve_leg(phase, 0.5, hm, 0.35, 1.6, 2.6, 1.0, stride, ll, G);
	v_n2 = solve_leg(phase, 0.0, hr, -3.1, 2.0, 3.6, -1.0, stride, ll, G);
	v_f0 = solve_leg(phase, 0.5, hf + FAR_OFF, 3.3, 1.8, 3.25, 1.0, stride, ll, gf);
	v_f1 = solve_leg(phase, 0.0, hm + FAR_OFF, 0.6, 1.6, 2.6, 1.0, stride, ll, gf);
	v_f2 = solve_leg(phase, 0.5, hr + FAR_OFF, -2.8, 2.0, 3.6, -1.0, stride, ll, gf);
	float hx = head_x(s);
	// grooming: the near foreleg comes up under the head and draws the lowered antenna through the
	// mouthparts (the strigil), stroke after stroke
	float gw = sin(TIME * 9.0 + cu.x) * 0.5 * groom;
	vec4 gl = vec4(hx - 0.5, 0.5, hx + 0.9 * s.x + gw, -0.7 * s.x);
	v_n0 = mix(v_n0, gl, groom);
	vec2 ab = vec2(hx + 0.55 * s.x, -1.75 * s.x);
	v_ann = solve_antenna(ab, an_n + groom * 0.9, s2.y);
	v_anf = solve_antenna(ab + vec2(-0.3, -0.15), an_f + groom * 0.4, s2.y);
}

float sd_cap(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h) - r;
}

// tapered capsule: radius ra at a, rb at b
float sd_tcap(vec2 p, vec2 a, vec2 b, float ra, float rb) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h) - mix(ra, rb, h);
}

float sd_ell(vec2 p, vec2 c, vec2 r) {
	vec2 q = (p - c) / r;
	return (length(q) - 1.0) * min(r.x, r.y);
}

// rounded segment seen side-on, lit from above-front: a bright dorsal highlight, darker belly
vec3 shade(vec2 p, vec2 c, vec2 r, vec3 base, float sheen) {
	vec2 q = (p - c) / r;
	float z = sqrt(max(0.0, 1.0 - dot(q, q)));
	vec3 n = normalize(vec3(q * 0.95, z));
	vec3 L = normalize(vec3(-0.3, -0.75, 0.6));
	float d = max(dot(n, L), 0.0);
	float sp = pow(max(dot(reflect(-L, n), vec3(0.0, 0.0, 1.0)), 0.0), 16.0);
	return base * (0.5 + 0.75 * d) + vec3(sp * sheen);
}

float cov(float sd, float aa) { return clamp(0.5 - sd / aa, 0.0, 1.0); }

void paint(inout vec4 acc, vec3 c, float a) {
	acc.rgb = acc.rgb * (1.0 - a) + c * a;
	acc.a = acc.a + a * (1.0 - acc.a);
}

// dark outline band so the silhouette reads at small zoom on any background
vec3 edge(vec3 c, float sd, float aa) {
	return c * mix(0.35, 1.0, smoothstep(-0.35 - 1.1 * aa, -0.05, sd));
}

// leg: thick femur (body colour) -> slimmer, darker tibia -> fine dark tarsus lying on the ground
void leg(inout vec4 acc, vec2 p, vec2 hip, vec4 l, float th, vec3 col, float aa) {
	vec2 knee = l.xy;
	vec2 foot = l.zw;
	vec2 tdir = normalize(foot - knee);
	vec2 ank = foot - tdir * 0.75;
	float df = sd_tcap(p, hip, knee, max(0.42 * th, 0.42 * aa), max(0.27 * th, 0.36 * aa));
	float dtb = sd_tcap(p, knee, ank, max(0.24 * th, 0.34 * aa), max(0.13 * th, 0.28 * aa));
	// tarsus: bends to run along the floor, ending in a claw
	vec2 toe = foot + vec2(sign(foot.x - hip.x + 0.001) * 0.7, 0.0);
	float dts = min(sd_cap(p, ank, foot, max(0.11 * th, 0.25 * aa)), sd_cap(p, foot, toe, max(0.08 * th, 0.22 * aa)));
	paint(acc, col, cov(df, aa));
	paint(acc, col * 0.62, cov(dtb, aa));
	paint(acc, col * 0.4, cov(dts, aa));
	// knee joint
	paint(acc, col * 0.8, cov(length(p - knee) - max(0.3 * th, 0.36 * aa), aa));
}

void antenna(inout vec4 acc, vec2 p, vec2 base, vec4 an, float len, vec3 col, float aa) {
	float r = max(0.2, 0.36 * aa);
	float d1 = sd_tcap(p, base, an.xy, r * 1.15, r);
	float d2 = sd_tcap(p, an.xy, an.zw, r * 0.85, r * 0.75);
	paint(acc, col, cov(d1, aa));
	paint(acc, col * 0.72, cov(d2, aa));
	// clubbed tip
	paint(acc, col * 0.6, cov(length(p - an.zw) - max(0.33 * len, 0.4 * aa), aa));
}

// signed distance to a whole leg / antenna (for the silhouette rim)
float leg_sd(vec2 p, vec2 hip, vec4 l, float th, float aa) {
	vec2 tdir = normalize(l.zw - l.xy);
	vec2 ank = l.zw - tdir * 0.75;
	float d = sd_tcap(p, hip, l.xy, max(0.42 * th, 0.42 * aa), max(0.27 * th, 0.36 * aa));
	d = min(d, sd_tcap(p, l.xy, ank, max(0.24 * th, 0.34 * aa), max(0.13 * th, 0.28 * aa)));
	return min(d, sd_cap(p, ank, l.zw, max(0.11 * th, 0.25 * aa)));
}

float ant_sd(vec2 p, vec2 base, vec4 an, float aa) {
	float r = max(0.2, 0.36 * aa);
	return min(sd_cap(p, base, an.xy, r * 1.15), sd_cap(p, an.xy, an.zw, r * 0.85));
}

void carried(inout vec4 acc, vec2 p, vec2 c, float slot, vec3 ic, float aa) {
	int k = int(slot + 0.5);
	if (k == 1) {
		// sugar: a faceted crystal gripped by a corner
		vec2 q = p - c - vec2(0.25, -0.55);
		vec2 qr = mat2(vec2(0.9, 0.44), vec2(-0.44, 0.9)) * q;
		// a cube seen corner-on: three faces (bright top, mid left, shadowed right) + dark rim
		float d = max(abs(qr.x) * 0.866 + abs(qr.y) * 0.5, abs(qr.y)) - 1.35;
		float top = step(qr.y, -abs(qr.x) * 0.577);
		float face = mix(qr.x < 0.0 ? 1.0 : 0.8, 1.15, top);
		vec3 col = min(ic * face * 1.08, vec3(1.0));
		col *= mix(0.55, 1.0, smoothstep(-0.3, -0.08, d));
		paint(acc, col, cov(d, aa));
		paint(acc, vec3(1.0), cov(length(qr - vec2(-0.35, -0.75)) - 0.25, aa) * 0.95);
	} else if (k == 10 || k == 5) {
		// leaf / fibre: held up over the head like a sail
		vec2 lc = c + vec2(-0.6, -2.9);
		vec2 q = p - lc;
		vec2 qr = mat2(vec2(0.94, -0.34), vec2(0.34, 0.94)) * q;
		float d = sd_ell(qr, vec2(0.0), vec2(1.5, 3.0));
		vec3 col = shade(qr, vec2(0.0), vec2(1.5, 3.0), ic, 0.15);
		col *= 1.0 - 0.35 * (1.0 - smoothstep(0.08, 0.2, abs(qr.x)));   // midrib
		paint(acc, edge(col, d, aa), cov(d, aa));
		paint(acc, ic * 0.5, cov(sd_cap(p, c, lc + vec2(0.4, 2.4), 0.18), aa));
	} else if (k == 12) {
		// egg: smooth, pearly, carried lengthways
		vec2 r = vec2(1.6, 1.05);
		float d = sd_ell(p, c, r);
		paint(acc, edge(shade(p, c, r, ic, 0.5), d, aa), cov(d, aa));
	} else if (k == 9) {
		vec2 r = vec2(1.7, 1.1);
		float d = sd_ell(p, c, r);
		vec3 col = shade(p, c, r, ic, 0.3) * (1.0 - 0.3 * smoothstep(0.1, 0.0, abs(p.y - c.y + 0.1)));
		paint(acc, edge(col, d, aa), cov(d, aa));
	} else {
		// crumb / clod: lumpy, rough-edged
		vec2 q = p - c;
		float ang = atan(q.y, q.x);
		float rr = 1.35 + 0.22 * sin(ang * 3.0 + slot) + 0.14 * sin(ang * 5.0 + slot * 2.3);
		float d = length(q) - rr;
		vec3 col = shade(p, c, vec2(rr), ic, 0.12);
		col *= 0.85 + 0.25 * fract(sin(dot(floor(q * 2.5), vec2(12.9, 78.2))) * 43758.5);
		paint(acc, edge(col, d, aa), cov(d, aa));
	}
}

void fragment() {
	vec2 p = lp;
	float aa = max(length(fwidth(p)), 0.02) * 0.9;
	int ci = int(v_a.x + 0.5);
	vec4 s = c_shape[ci];
	vec4 s2 = c_shape2[ci];
	vec4 cc = c_col[ci];
	float depth = v_tint.a;
	vec3 base = species * cc.rgb * v_tint.rgb;
	vec4 cg = c_gas[ci];
	vec3 gbase = species * cg.rgb * mix(vec3(1.0), v_tint.rgb, 0.6);   // dark glossy gaster
	// JOB COLOUR: a bright, saturated tint (the jobs piece washes working ants in their job colour,
	// components >= 1) also dyes the abdomen and the silhouette rim, so a digger reads orange and a
	// hauler blue at play zoom with no badge over it. Plain ants (grey tints, or dark tints < 1 such as
	// a demo's species colour) are untouched.
	float tmax = max(max(v_tint.r, v_tint.g), v_tint.b);
	float tmin = min(min(v_tint.r, v_tint.g), v_tint.b);
	float jsat = clamp((tmax - tmin) * 1.8 - 0.1, 0.0, 1.0) * step(0.99, tmax);
	vec3 jobc = v_tint.rgb / max(tmax, 0.001);
	gbase = mix(gbase, jobc * 0.62, jsat * 0.85);
	float sheen = cc.a;
	float tx = s2.x;
	float gs = s.z;
	float hs = s.x;
	float th = s2.z;
	vec4 acc = vec4(0.0);
	float hx = head_x(s);

	// contact shadow on the surface under the body
	float shd = sd_ell(p, vec2(-1.0 - 0.8 * gs, G + 0.15), vec2(4.6 + 1.6 * gs, 0.75));
	acc.a = clamp(0.5 - shd / 1.4, 0.0, 1.0) * 0.38 * (1.0 - depth * 0.6);
	if (halo > 0.001) {
		float hq = length((p - vec2(0.5, -1.3)) / vec2(11.0, 6.1));
		acc.a = max(acc.a, halo * 0.6 * (1.0 - smoothstep(0.3, 1.0, hq)) * (1.0 - depth * 0.5) * (1.0 - 0.7 * lantern));
	}
	if (lantern > 0.001) {
		float lq = length((p - vec2(0.3, -1.4)) / vec2(11.2, 6.4));
		float pool = (1.0 - smoothstep(0.15, 1.0, lq));
		paint(acc, lantern_col * 0.55, pool * pool * 0.42 * lantern * (1.0 - depth * 0.5));
	}

	vec3 leg_c = base * 0.78;
	vec3 far_c = base * 0.42;

	vec2 ab = vec2(hx + 0.55 * hs, -1.75 * hs);

	// --- gaster (abdomen): big glossy teardrop, tilted tail-down, with tergite bands
	vec2 gr = vec2(2.45, 1.6) * gs;
	vec2 gc = vec2(-1.5 * tx - gr.x + 0.25, -0.5 - 0.3 * gs);
	vec2 gq0 = p - gc;
	vec2 gp = mat2(vec2(0.97, 0.24), vec2(-0.24, 0.97)) * gq0;   // ~14 deg nose-up tilt of the abdomen
	float dg = sd_ell(gp, vec2(0.0), gr);
	vec3 gcol = shade(gp, vec2(0.0), gr, gbase, sheen + 0.3);
	float band = smoothstep(0.55, 0.95, sin((gp.x / gr.x) * 7.5 + 1.2) * 0.5 + 0.5);
	gcol *= 1.0 - s2.w * 0.5 * band;

	// --- petiole: the narrow waist with its upright scale
	vec2 pc = vec2(-1.35 * tx, -0.7);
	float dp = min(sd_ell(p, pc, vec2(0.45, 0.7) * tx), sd_cap(p, pc + vec2(0.0, 0.2), vec2(-0.6 * tx, -0.5), 0.32));

	// --- mesosoma: pronotum hump in front, saddle, propodeum sloping to the waist
	vec2 tc = vec2(0.15 * tx, -0.8);
	vec2 tr = vec2(1.45, 0.78) * tx;
	float dt = min(sd_ell(p, tc, tr), sd_ell(p, vec2(0.95 * tx, -1.0), vec2(0.95, 0.8) * tx));
	dt = min(dt, sd_ell(p, vec2(-0.85 * tx, -0.9), vec2(0.65, 0.55) * tx));

	// --- head: oval, jaw forward; neck joins the pronotum
	vec2 hc = vec2(hx, -1.25 * hs);
	vec2 hr = vec2(1.35, 1.05) * hs;
	float dh = min(sd_ell(p, hc, hr), sd_cap(p, vec2(1.6 * tx, -1.0), hc, 0.45));

	// --- mandibles (shape needed early for the silhouette)
	float ms = s.y;
	vec2 mb = hc + vec2(0.95 * hs, 0.45 * hs);
	vec2 m1 = mb + vec2(0.85 * ms, 0.25 * ms);
	vec2 m2 = mb + vec2(1.35 * ms, -0.05 * ms);
	float dm = min(sd_tcap(p, mb, m1, 0.42 * sqrt(ms), 0.3 * sqrt(ms)), sd_tcap(p, m1, m2, 0.3 * sqrt(ms), 0.12));
	float slot = v_a.z;

	// whole silhouette (body, jaws, six legs, both antennae, cargo): a LIGHT RIM ~1 screen px wide
	// with a dark fringe outside it. At play zoom a dark ant then reads on dark tunnel AND on lit
	// soil, legs and all; up close the rim thins to a fine highlight.
	float body = min(min(dg, dp), min(dt, dh));
	float sil = min(body, dm);
	if (slot > 0.5) {
		sil = min(sil, length(p - m2 - vec2(1.05, 0.15)) - 1.5);
	}
	// limbs get a thinner rim than the body, so legs stay dark and fine, not cream sticks
	float lim = leg_sd(p, HF * vec2(tx, 1.0), v_n0, th, aa);
	lim = min(lim, leg_sd(p, HM * vec2(tx, 1.0), v_n1, th, aa));
	lim = min(lim, leg_sd(p, HR * vec2(tx, 1.0), v_n2, th, aa));
	lim = min(lim, leg_sd(p, HF * vec2(tx, 1.0) + FAR_OFF, v_f0, th * 0.9, aa));
	lim = min(lim, leg_sd(p, HM * vec2(tx, 1.0) + FAR_OFF, v_f1, th * 0.9, aa));
	lim = min(lim, leg_sd(p, HR * vec2(tx, 1.0) + FAR_OFF, v_f2, th * 0.9, aa));
	lim = min(lim, ant_sd(p, ab, v_ann, aa));
	lim = min(lim, ant_sd(p, ab + vec2(-0.3, -0.15), v_anf, aa));
	float zoomed_out = smoothstep(0.06, 0.3, aa);
	float rim_w = 0.1 + (0.95 + 0.6 * rim_boost) * aa;
	float out_sd = min(sil - rim_w, lim - 0.04 - 0.5 * aa);
	float rim_a = cg.a * mix(0.4, 0.9, zoomed_out) * (1.0 - 0.45 * depth);
	paint(acc, vec3(0.03, 0.02, 0.015), cov(out_sd - 1.1 * aa, aa) * 0.5 * zoomed_out * (1.0 - 0.5 * depth));
	vec3 rim_c = mix(mix(rim_col, lantern_col, 0.6 * lantern), mix(jobc, vec3(1.0), 0.2), jsat);
	rim_a = min(1.0, rim_a * (1.0 + 0.6 * jsat) * (1.0 + rim_boost));
	paint(acc, rim_c, cov(out_sd, aa) * rim_a);

	// --- far side: antenna + legs, behind the body (inside the rim)
	antenna(acc, p, ab + vec2(-0.3, -0.15), v_anf, s2.y, far_c, aa);
	leg(acc, p, HF * vec2(tx, 1.0) + FAR_OFF, v_f0, th * 0.9, far_c, aa);
	leg(acc, p, HM * vec2(tx, 1.0) + FAR_OFF, v_f1, th * 0.9, far_c, aa);
	leg(acc, p, HR * vec2(tx, 1.0) + FAR_OFF, v_f2, th * 0.9, far_c, aa);

	paint(acc, edge(gcol, dg, aa), cov(dg, aa));
	paint(acc, edge(shade(p, pc, vec2(0.6, 0.8) * tx, base * 0.75, sheen), dp, aa), cov(dp, aa));
	paint(acc, edge(shade(p, tc + vec2(0.3, -0.2), tr + vec2(0.5, 0.3), base, sheen), dt, aa), cov(dt, aa));

	// --- mandibles: curved hooks forward-down from the front of the head
	paint(acc, edge(base * 0.45, dm, aa), cov(dm, aa));

	// --- carried item in the jaws
	if (slot > 0.5) {
		vec4 ic = carry_pal[int(slot + 0.5)];
		carried(acc, p, m2 + vec2(1.05, 0.15), slot, ic.rgb, aa);
	}

	// --- head over the jaw roots, compound eye, mouthparts
	vec3 hcol = shade(p, hc, hr, base * (ci == 1 || ci == 2 ? 0.85 : 0.97), sheen);
	paint(acc, edge(hcol, dh, aa), cov(dh, aa));
	vec2 ec = hc + vec2(0.25, -0.2) * hs;
	paint(acc, vec3(0.03, 0.025, 0.03), cov(sd_ell(p, ec, vec2(0.5, 0.4) * hs), aa) * 0.95);
	paint(acc, vec3(0.92), cov(length(p - ec - vec2(-0.12, -0.14) * hs) - max(0.13 * hs, 0.16 * aa), aa) * 0.7);

	// --- near side: legs over the body, antenna on top
	leg(acc, p, HR * vec2(tx, 1.0), v_n2, th, leg_c, aa);
	leg(acc, p, HM * vec2(tx, 1.0), v_n1, th, leg_c, aa);
	leg(acc, p, HF * vec2(tx, 1.0), v_n0, th, leg_c, aa);
	antenna(acc, p, ab, v_ann, s2.y, base * 0.7, aa);

	if (acc.a < 0.003) {
		discard;
	}
	vec3 rgb = acc.rgb / acc.a;
	// ants further back (passing behind the queen, the brood or another ant) sit in the nest's haze
	rgb = mix(rgb, vec3(0.16, 0.1, 0.07), depth * 0.24);
	COLOR = vec4(rgb, acc.a);
}
