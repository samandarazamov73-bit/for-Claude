// Worn city asphalt. lane.x = metres from the left kerb (< 0: no lane information), lane.y = metres along the block.
// age 0 = freshly rolled, 1 = old, grey and repaired.
void asphalt(vec2 tx, vec2 lane, float lw, float width, vec2 park, float lanes, float age, float d, inout vec3 c, inout float rough, out float grain) {
	float near = 1.0 - smoothstep(25.0, 140.0, d), mid = 1.0 - smoothstep(150.0, 700.0, d);
	vec4 n0 = texture(noise_tex, tx * 0.017), n1 = texture(noise_tex, tx * 0.083 + 0.37), n2 = texture(noise_tex, tx * 0.61);
	c = mix(vec3(0.040, 0.040, 0.041), vec3(0.108, 0.105, 0.100), age);
	c *= mix(0.80, 1.22, n0.r) * mix(0.88, 1.12, n1.g);
	rough = mix(0.78, 0.92, age); grain = 1.0;
	float fw = max(fwidth(tx.x), fwidth(tx.y));
	if (lane.x >= 0.0) {
		float x = lane.x - park.x * 2.1, k = x / lw, f = fract(k), inl = step(0.0, k) * step(k, lanes);
		float wander = (texture(noise_tex, vec2(0.13, lane.y * 0.006)).r - 0.5) * 0.12;
		float t = abs(abs(f - 0.5 + wander) * lw - 0.86);                               // two wheel paths, polished paler
		float track = (1.0 - smoothstep(0.12, 0.46, t)) * inl;
		float drip = (1.0 - smoothstep(0.05, 0.55, abs(f - 0.5 + wander) * lw)) * inl;    // oil between them
		c *= 1.0 + track * 0.30 * mix(0.6, 1.0, n1.r) - drip * 0.26 * mix(0.5, 1.2, n1.b); rough -= track * 0.10 + drip * 0.06;
		float seam = abs(f - step(0.5, f)) * lw; float sw = 0.022 + 0.03 * n1.a;             // paving joint, partly tarred
		float s = (1.0 - smoothstep(sw, sw + 0.02 + fw, seam)) * inl * step(0.42, n0.b) * step(0.3, age);
		c = mix(c, vec3(0.018), s * 0.75 * clamp(0.05 / (fw + 0.03), 0.0, 1.0)); rough = mix(rough, 0.45, s * 0.6);
		float e = min(lane.x, width - lane.x);                                              // gutter grit, parking-bay stains
		c = mix(c, vec3(0.075, 0.070, 0.062) * mix(0.6, 1.2, n1.g), (1.0 - smoothstep(0.1, 0.75, e)) * 0.65);
		if (x < 0.0 || k > lanes) c *= 1.0 - 0.30 * smoothstep(0.50, 0.72, n1.b);
		// utility cuts run square to the street; every one was filled by somebody else
		vec2 cs = vec2(2.6, 9.0), ci = floor(vec2(lane.x, lane.y) / cs); vec3 h = hash23(ci + age * 91.0);
		vec2 cf = vec2(lane.x, lane.y) - ci * cs, a = vec2(0.15 + h.x * 0.5, 0.4 + h.y * 2.0), b = a + vec2(0.9 + h.z * 1.0, 1.4 + h.x * 4.6);
		vec2 q = min(cf - a, b - cf); float ins = min(q.x, q.y), has = step(1.0 - 0.42 * age, h.z * 0.5 + h.y * 0.5);
		float patch_ = smoothstep(-fw, fw, ins) * has;
		c = mix(c, mix(vec3(0.026), vec3(0.070, 0.069, 0.068), h.x) * mix(0.85, 1.15, n1.r), patch_ * 0.85);
		float rim = (1.0 - smoothstep(0.025, 0.05 + fw, abs(ins))) * has; c = mix(c, vec3(0.014), rim * 0.8 * mid); rough = mix(rough, 0.42, rim * 0.7);
	}
	c *= mix(1.0, 1.06 + 0.26 * n2.g, near);
	if (mid > 0.0) {
		// sealed cracks: thin level lines of smooth noise
		vec2 cp = tx * 0.0125; float v = texture(noise_tex, cp + n1.rg * 0.006).r - 0.5, v2 = texture(noise_tex, cp.yx * 1.7 + 0.5 + n1.gb * 0.005).r - 0.47;
		float gr = max(fwidth(v), 0.00001) / max(fw, 0.0001), gr2 = max(fwidth(v2), 0.00001) / max(fw, 0.0001);
		float dist = min(abs(v) / gr, abs(v2) / gr2);
		float ck = (1.0 - smoothstep(0.03, 0.055 + fw, dist)) * step(0.45, age) * step(0.40, n0.g) * clamp(0.10 / (fw + 0.05), 0.0, 1.0);
		c = mix(c, vec3(0.012, 0.012, 0.013), ck * 0.85 * mid); rough = mix(rough, 0.38, ck * 0.8);
		float hair = 1.0 - smoothstep(0.004, 0.02 + fw, abs(n2.r - 0.5) * 0.9); c *= 1.0 - 0.35 * hair * near * smoothstep(0.6, 1.0, age) * step(0.52, n0.a);
		vec2 qm = floor(tx / 17.0), o = (hash23(qm).xy * 0.7 + 0.15) * 17.0, e2 = tx - qm * 17.0 - o; float r = length(e2), on = step(0.45, hash21(qm + 9.0));   // manholes in their concrete collar
		c = mix(c, vec3(0.10, 0.097, 0.09), (1.0 - smoothstep(0.58, 0.62 + fw, r)) * on * step(0.72, hash21(qm + 4.0)));
		float mh = (1.0 - smoothstep(0.36, 0.38 + fw, r)) * on; float knob = mix(1.0, 0.55 + 0.9 * step(0.45, fract(e2.x * 11.0)) * step(0.45, fract(e2.y * 11.0)), near);
		c = mix(c, vec3(0.040, 0.037, 0.034) * knob, mh); rough = mix(rough, 0.42, mh); grain = mix(1.0, 0.1, mh);
		c *= 1.0 - 0.38 * smoothstep(0.66, 0.84, n1.a) * mix(1.0, 0.4, mh);                  // fluid stains
		c = mix(c, vec3(0.20, 0.195, 0.185), step(0.9965, hash21(floor(tx * 9.0))) * near * 0.4);   // gum, grit
	}
}
