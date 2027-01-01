shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
uniform sampler2DArray wall_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray wall_nr : filter_linear_mipmap, repeat_enable;
uniform float detail = 1.0;

varying vec3 wpos;
varying vec3 wnrm;
varying flat vec4 cus;
varying vec4 tint;

// box-filtered periodic pulse: coverage of [a,b] in every unit cell over a footprint w (no shimmer at any distance)
float pulse_i(float a, float b, float x) { return floor(x) * (b - a) + clamp(fract(x) - a, 0.0, b - a); }
float pulse(float a, float b, float x, float w) { w = max(w, 0.0005); return (pulse_i(a, b, x + w * 0.5) - pulse_i(a, b, x - w * 0.5)) / w; }

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	cus = custom_bytes(CUSTOM0); tint = COLOR;
}

void fragment() {
	int code = int(cus.a * 255.0 + 0.5);
	int layer = code >> 4, style = code & 15;
	float seed = floor(cus.b * 255.0 + 0.5);
	vec3 n = normalize(wnrm);
	vec3 base = tint.rgb * tint.rgb;                       // cheap sRGB decode
	vec3 L = city_light(wpos, n);
	vec2 tx = abs(n.y) > 0.6 ? wpos.xz : vec2(dot(wpos.xz, normalize(vec2(n.z, -n.x) + 0.00001)), wpos.y);
	float sc = layer < 2 ? 0.80 : (layer == 7 || layer == 8 ? 0.16 : 0.20);
	vec3 wt = texture(wall_albedo, vec3(tx * sc, float(layer))).rgb;
	vec3 nr = texture(wall_nr, vec3(tx * sc, float(layer))).rgb;
	float macro = texture(noise_tex, tx * 0.013 + seed * 0.37).r, streak = texture(noise_tex, vec2(tx.x * 0.11, tx.y * 0.006) + seed * 0.11).b;
	vec3 wall = base * wt * 2.05 * mix(0.80, 1.18, macro);
	if (abs(n.y) < 0.6) wall *= mix(0.84, 1.08, streak);
	else wall *= 0.72 * mix(0.72, 1.2, texture(noise_tex, tx * 0.045 + seed * 0.21).a);
	float rough = mix(0.95, 0.62, 1.0 - nr.b), metal = 0.0, spec = 0.4;
	if (layer == 6) { metal = 0.35; rough = 0.45; }
	if (layer == 10) { metal = 0.5; rough = 0.25; }
	vec3 emi = vec3(0.0);
	vec2 dn = (nr.rg * 2.0 - 1.0) * (1.0 - smoothstep(40.0, 260.0, -VERTEX.z));

	if (style != 15 && abs(n.y) < 0.6) {
		vec2 cell = vec2(cus.r * 255.0 / 16.0, cus.g * 255.0 / 32.0);
		vec2 p = UV, fw = fwidth(UV) * 1.15;
		vec2 id = floor(p), f = fract(p);
		vec2 m = f * cell;
		vec4 wr; float recess = 0.16, frame = 0.055, mull = 0.0; bool glassy = false;
		if (style == 0) wr = vec4(0.27, 0.73, 0.25, 0.80);
		else if (style == 1) wr = vec4(0.20, 0.80, 0.27, 0.86);
		else if (style == 2) { wr = vec4(0.025, 0.975, 0.24, 0.985); recess = 0.02; frame = 0.03; glassy = true; }
		else if (style == 3) { wr = vec4(0.02, 0.98, 0.34, 0.86); recess = 0.10; }
		else if (style == 4) { wr = vec4(0.13, 0.87, 0.17, 0.87); recess = 0.34; }
		else if (style == 6) { wr = vec4(0.07, 0.93, 0.20, 0.97); recess = 0.10; glassy = true; }
		else wr = vec4(0.0);
		bool shop = p.y < 1.0 && wpos.y < 9.5 && style != 5;
		if (shop) { wr = vec4(0.05, 0.95, 0.06, 0.74); recess = 0.25; frame = 0.07; }
		float far = smoothstep(0.35, 1.1, max(fw.x, fw.y));
		// every pane differs a little
		vec3 r = hash23(id + seed * 7.13);
		vec3 rb = hash23(floor(p / vec2(4.0, 3.0)) + seed * 3.7);
		float xa = wr.x, xb = wr.y, ya = wr.z, yb = wr.w;
		float win = pulse(xa, xb, p.x, fw.x) * pulse(ya, yb, p.y, fw.y);
		vec2 fr = frame / cell;
		float pane = pulse(xa + fr.x, xb - fr.x, p.x, fw.x) * pulse(ya + fr.y, yb - fr.y, p.y, fw.y);
		if (style == 0 && !shop) pane *= 1.0 - pulse(0.525 - 0.010, 0.525 + 0.010, p.y, fw.y);
		if (style == 4 || style == 3 || shop) pane *= 1.0 - pulse(0.5 - 0.5 * fr.x, 0.5 + 0.5 * fr.x, p.x, fw.x);
		// reveal shadow: the lintel and the jamb nearest the sun shade the glass
		float rs = recess / cell.y * 0.75;
		float shade = pulse(ya, yb - rs, p.y, fw.y) * pulse(xa + recess * 0.35 / cell.x, xb, p.x, fw.x) / max(win, 0.02);
		shade = mix(0.52, 1.0, clamp(shade, 0.0, 1.0));
		// wall relief
		if (style == 1) {                                    // deep vertical piers, darker spandrels
			float pier = 1.0 - pulse(0.17, 0.83, p.x, fw.x);
			float sp = (1.0 - pulse(ya, yb, p.y, fw.y));
			wall *= mix(mix(0.66, 0.80, seed / 255.0), 1.06, pier);
			wall *= 1.0 - 0.10 * sp * (1.0 - pier);
		} else if (style == 0) {
			float sill = pulse(0.24, 0.76, p.x, fw.x) * (pulse(ya - 0.05, ya, p.y, fw.y) + pulse(yb, yb + 0.06, p.y, fw.y));
			wall = mix(wall, vec3(dot(wall, vec3(0.33))) * 1.5 + 0.05, sill * 0.62);
		} else if (style == 4) wall *= 1.0 - 0.22 * pulse(0.0, 0.035, p.y, fw.y);
		else if (style == 3) wall *= 1.0 - 0.18 * pulse(ya - 0.03, ya, p.y, fw.y);
		else if (style == 5) { float fl = pulse(0.0, 0.03, p.y, fw.y); wall *= 0.92 - 0.1 * fl; }
		float course = pulse(0.0, 0.04 * step(0.5, 1.0 - min(1.0, abs(fract((id.y - 2.0) / 9.0)) * 9.0)), p.y, fw.y);
		wall *= 1.0 + 0.16 * course;
		// glass
		vec3 gtint = glassy ? base : vec3(0.055, 0.070, 0.085);
		float blind = step(0.52, r.x) * step(1.0 - r.y * 0.75, (f.y - ya) / (yb - ya)) * (glassy ? 0.35 : 0.8);
		blind = mix(blind, glassy ? 0.07 : 0.09, far);
		vec3 inside = mix(vec3(0.016, 0.018, 0.022) * (0.5 + r.z), vec3(0.42, 0.39, 0.33), blind);
		vec3 gl = mix(inside, gtint * (glassy ? 0.80 : 0.5), glassy ? 0.62 : 0.25);
		gl *= mix(0.72, 1.28, mix(r.z, 0.5, far * 0.55));
		if (glassy) { float span = 1.0 - pulse(0.24, 1.0, p.y, fw.y); gl = mix(gl, base * 0.34, span * 0.55); gl *= mix(0.86, 1.14, rb.x); }
		if (shop) {
			vec3 sc2 = hash23(vec2(floor(p.x / 3.0), seed)); vec3 sign_c = mix(vec3(0.05), mix(vec3(dot(sc2, vec3(0.33))) * 0.4, sc2 * 0.35 + 0.03, 0.45), 0.85);
			float band = pulse(0.78, 0.95, p.y, fw.y) * step(0.3, sc2.y); wall = mix(wall * 0.75, sign_c, band * 0.9);
			gl = mix(vec3(0.05, 0.045, 0.04), vec3(0.20, 0.15, 0.10), smoothstep(0.45, 0.85, texture(noise_tex, p * vec2(0.21, 0.13) + r.xy).r) * smoothstep(0.75, 0.15, f.y) * (1.0 - far));
			emi += pane * vec3(1.0, 0.72, 0.42) * (0.05 + 0.75 * city_night) * step(0.35, sc2.z) * 0.9;
			emi += band * sign_c * (0.25 + 1.2 * city_night);
		}
		float lit_w = step(mix(0.985, 0.60, city_night), mix(r.y, rb.y, 0.35));
		emi += pane * mix(vec3(1.0, 0.70, 0.38), vec3(0.85, 0.92, 1.0), step(0.75, rb.z)) * mix(lit_w, mix(0.01, 0.30, city_night), far) * mix(0.25, 0.85, city_night) * (shop ? 0.0 : 1.0);
		vec3 frame_c = style == 0 ? mix(vec3(0.42, 0.40, 0.36), vec3(0.07), step(0.5, hash21(vec2(seed, 3.0)))) : (glassy ? base * 0.45 + 0.03 : vec3(0.10, 0.095, 0.09));
		vec3 open = mix(frame_c, gl, clamp(pane / max(win, 0.01), 0.0, 1.0));
		float gsh = mix(shade, 0.84, far * 0.5);
		wall = mix(wall, open * mix(gsh, 1.0, glassy ? 0.8 : 0.0), win);
		float pk = pane;
		rough = mix(rough, glassy ? 0.07 : 0.10, pk);
		metal = mix(metal, glassy ? 0.72 : 0.22, pk);
		spec = mix(spec, 0.9, pk);
		dn *= 1.0 - win;
		dn += (r.xy - 0.5) * (glassy ? 0.030 : 0.045) * pk * (1.0 - far);
		L.x *= mix(1.0, gsh, win * (glassy ? 0.15 : 0.6));
		// streets and neighbours, not open sky, are what low windows reflect
		L.y *= mix(1.0, 0.62 + 0.38 * smoothstep(-20.0, 50.0, wpos.y - L.z), pk);
	}
	vec3 T = abs(n.y) > 0.6 ? vec3(1.0, 0.0, 0.0) : normalize(vec3(n.z, 0.0, -n.x));
	vec3 B = cross(n, T);
	vec3 wn = normalize(n + (T * dn.x + B * dn.y) * 0.75 * detail);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	// bounce light from the sunlit street
	float ground = smoothstep(40.0, 2.0, wpos.y) * 0.05;
	ALBEDO = clamp(wall, 0.0, 0.95);
	ROUGHNESS = rough; METALLIC = metal; SPECULAR = spec * 0.6;
	AO = L.y; AO_LIGHT_AFFECT = 0.0;
	EMISSION = emi + wall * ground * vec3(1.0, 0.86, 0.68) * (1.0 - city_night);
	v_sun = L.x; v_rough = rough;
}
