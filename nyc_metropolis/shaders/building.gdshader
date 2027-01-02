shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
#include "reflection.gdshaderinc"
uniform sampler2DArray wall_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray wall_nr : filter_linear_mipmap, repeat_enable;
uniform sampler2D shop_signs : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float detail = 1.0;
uniform float reflections = 1.0;      // 0 = sky only, 1 = sky and neighbouring blocks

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
	base /= 1.0 + 0.45 * dot(base, vec3(0.333));
	vec3 L = city_light(wpos, n);
	vec2 tx = abs(n.y) > 0.6 ? wpos.xz : vec2(dot(wpos.xz, normalize(vec2(n.z, -n.x) + 0.00001)), wpos.y);
	float sc = layer < 2 ? 0.80 : (layer == 7 || layer == 8 ? 0.16 : 0.20);
	vec3 wt = decode(texture(wall_albedo, vec3(tx * sc, float(layer))).rgb);
	vec3 nr = texture(wall_nr, vec3(tx * sc, float(layer))).rgb;
	float macro = texture(noise_tex, tx * 0.013 + seed * 0.37).r, streak = texture(noise_tex, vec2(tx.x * 0.11, tx.y * 0.006) + seed * 0.11).b;
	vec3 wall = mix(base, base * base * 1.18, 0.55) * vec3(1.03, 0.98, 0.92) * wt * 1.86 * mix(0.78, 1.16, macro);       // pale stone is never white outdoors
	if (abs(n.y) < 0.6) wall *= mix(0.84, 1.08, streak);
	else {                                                    // roofs: weathered membrane, ponding marks, seams
		vec4 rn = texture(noise_tex, tx * 0.045 + seed * 0.21); wall = mix(wall, vec3(dot(wall, vec3(0.333))) * vec3(1.02, 1.0, 0.97), 0.45);
		wall *= 0.66 * mix(0.66, 1.25, rn.a) * mix(0.78, 1.12, smoothstep(0.35, 0.65, rn.g)) * mix(0.78, 1.20, fract(seed * 0.377));
	}
	float rough = mix(0.95, 0.62, 1.0 - nr.b), metal = 0.0, spec = 0.4;
	if (layer == 6) { metal = 0.35; rough = 0.45; }
	if (layer == 10) { metal = 0.5; rough = 0.25; }
	vec3 emi = vec3(0.0); float mirror = 0.0; vec3 mtint = vec3(1.0);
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
		vec3 sc2 = hash23(vec2(floor(p.x / 3.0), seed + 1.0)); bool trade = shop && hash21(vec2(seed, 17.0)) > (glassy ? 0.75 : 0.30);      // a shop, a lobby or plain ground-floor windows
		if (trade) { wr = vec4(0.03, 0.97, 0.13, 0.70); recess = 0.25; frame = 0.07; if (sc2.z > 0.5) wr.z = 0.04; }
		else if (shop && !glassy) { bool door = mod(id.x + seed, 5.0) < 0.5; wr = door ? vec4(0.24, 0.76, 0.02, 0.74) : vec4(0.24, 0.76, 0.30, 0.78); }
		shop = trade;
		float far = smoothstep(0.35, 1.1, max(fw.x, fw.y));
		// every pane differs a little
		vec3 r = hash23(id + seed * 7.13);
		vec3 rb = hash23(floor(p / vec2(4.0, 3.0)) + seed * 3.7);
		float xa = wr.x, xb = wr.y, ya = wr.z, yb = wr.w;
		// Where single windows fall below a pixel, groups of 2, 4, 8 bays take over, so facades keep their grid from the air
		float oct = max(0.0, log2(max(fw.x, fw.y) / 0.36)), o0 = exp2(floor(oct)), okeep = 1.0 - smoothstep(2.2, 4.2, oct);
		float win = pulse(xa, xb, p.x, fw.x) * pulse(ya, yb, p.y, fw.y);
		if (oct > 0.0 && !shop) {
			vec2 p0 = p / o0, f0 = fw / o0; float w0 = pulse(xa, xb, p0.x, f0.x) * pulse(ya, yb, p0.y, f0.y), w1 = pulse(xa, xb, p0.x * 0.5, f0.x * 0.5) * pulse(ya, yb, p0.y * 0.5, f0.y * 0.5);
			win = mix(win, mix(w0, w1, smoothstep(0.2, 0.8, fract(oct))), okeep * 0.85);
		}
		vec2 fr = frame / cell;
		float pane = pulse(xa + fr.x, xb - fr.x, p.x, fw.x) * pulse(ya + fr.y, yb - fr.y, p.y, fw.y);
		if (style == 0 && !shop) pane *= 1.0 - pulse(0.525 - 0.010, 0.525 + 0.010, p.y, fw.y);
		if (style == 4 || style == 3 || shop) pane *= 1.0 - pulse(0.5 - 0.5 * fr.x, 0.5 + 0.5 * fr.x, p.x, fw.x);
		// reveal shadow: the lintel and the jamb nearest the sun shade the glass
		if (oct > 0.0 && !shop) pane = win * 0.90;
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
		float blind = step(0.66, r.x) * step(1.0 - r.y * 0.75, (f.y - ya) / (yb - ya)) * (glassy ? 0.35 : 0.8);
		blind = mix(blind, glassy ? 0.07 : 0.09, far);
		vec3 inside = mix(vec3(0.016, 0.018, 0.022) * (0.5 + r.z), vec3(0.25, 0.225, 0.185), blind);
		vec3 gl = mix(inside, gtint * (glassy ? 0.80 : 0.5), glassy ? 0.62 : 0.25);
		gl *= mix(0.72, 1.28, mix(r.z, 0.5, far * 0.55));
		if (glassy) {                                         // three curtain-wall families: flush glass, spandrel bands, vertical fins
			float fam = fract(seed * 0.137), span = 1.0 - pulse(0.24, 1.0, p.y, fw.y);
			gl = mix(vec3(0.012, 0.015, 0.019) + base * 0.10, vec3(0.13, 0.118, 0.10), blind * 0.6) * mix(0.75, 1.25, r.z);
			gl = mix(gl, base * (fam > 0.35 ? 0.42 : 0.14), span * 0.7);
			mirror = mix(0.30, 0.46, fract(seed * 0.71)) * mix(1.0, fam > 0.35 ? 0.45 : 0.9, span) * (1.0 - blind * 0.25); mtint = normalize(base + 0.12) * 1.732;
			if (fam > 0.7) { float fin = 1.0 - pulse(0.07, 0.93, p.x / max(o0, 1.0), fw.x / max(o0, 1.0)); win *= 1.0 - fin * 0.85; wall = mix(wall, vec3(0.30, 0.31, 0.32), 0.7); }
		} else {
			mirror = 0.15;                                        // rooms behind plain windows: ceiling light falling off towards the sill
			gl += vec3(0.030, 0.027, 0.022) * (0.3 + r.z) * smoothstep(ya, yb, f.y) * (1.0 - blind) * (1.0 - far);
		}
		if (shop) {
			// fascia: coloured board with lettering, one per three bays
			int pal = int(sc2.x * 7.99); vec3 sign_c = pal == 0 ? vec3(0.24, 0.022, 0.020) : pal == 1 ? vec3(0.018, 0.070, 0.045) : pal == 2 ? vec3(0.020, 0.035, 0.110) : pal == 3 ? vec3(0.022, 0.022, 0.024) : pal == 4 ? vec3(0.52, 0.49, 0.43) : pal == 5 ? vec3(0.42, 0.21, 0.030) : pal == 6 ? vec3(0.050, 0.026, 0.016) : vec3(0.030, 0.100, 0.120);
			vec3 ink = pal == 4 ? vec3(0.030) : (sc2.z > 0.7 ? vec3(0.80, 0.58, 0.20) : vec3(0.78, 0.76, 0.70));
			float band = pulse(0.74, 0.965, p.y, fw.y); vec2 g = vec2((fract(p.x / 3.0) - 0.5) * 3.0 * cell.x, (p.y - 0.8525) * cell.y); float hh = 0.17 * cell.y;
			vec2 su = vec2(g.x / (hh * 8.0) + 0.5, 0.5 - g.y / hh); su.x = 1.0 - su.x; float id2 = floor(sc2.y * 63.99); vec2 tile = vec2(mod(id2, 4.0), floor(id2 / 4.0));
			float ins = step(0.01, su.x) * step(su.x, 0.99) * step(0.02, su.y) * step(su.y, 0.98), txt = textureGrad(shop_signs, (tile + clamp(su, 0.01, 0.99)) / vec2(4.0, 16.0), dFdx(vec2(-g.x / (hh * 32.0), 0.0)), dFdy(vec2(0.0, g.y / (hh * 16.0)))).r * ins;
			sign_c = mix(sign_c, ink, txt); float edge = step(0.47, abs(fract(p.x / 3.0) - 0.5)); wall = mix(wall * 0.72, sign_c, band * (1.0 - edge));
			// display window: a lit room, goods in rows, posters on some panes
			vec2 gd = vec2(p.x * cell.x / 0.42, p.y * cell.y / 0.42); vec3 gh = hash23(floor(gd) + seed); float goods = step(f.y, 0.46) * step(0.34, gh.z) * smoothstep(0.03, -0.03, length((fract(gd) - vec2(0.5, 0.42)) / vec2(0.30 + 0.16 * gh.x, 0.26 + 0.22 * gh.y)) - 1.0 + 0.25 * step(0.5, gh.y)) * (1.0 - smoothstep(0.25, 0.9, fw.x * cell.x / 0.42));
			vec3 room = mix(vec3(0.055, 0.046, 0.036), vec3(0.24, 0.19, 0.125), smoothstep(0.10, 0.68, f.y)) * (0.55 + 0.75 * r.z); vec3 wares = mix(mix(vec3(0.20, 0.17, 0.13), vec3(0.07, 0.08, 0.09), step(0.5, gh.x)), sign_c * 1.6 + 0.04, step(0.75, gh.y)) * (0.6 + 0.8 * gh.z); gl = mix(room, wares, goods * 0.8);
			vec2 po = abs(vec2(f.x - 0.3 - r.y * 0.35, f.y - 0.42)); if (r.x > 0.78 && po.x < 0.13 && po.y < 0.12) gl = mix(vec3(0.34, 0.32, 0.28), sign_c * 1.3, step(0.5, fract(f.y * 9.0)) * 0.6);
			emi += pane * gl * vec3(1.0, 0.86, 0.66) * (0.30 + 2.6 * city_night) * step(0.15, sc2.z); emi += band * sign_c * (0.10 + 1.0 * city_night) * (1.0 - edge);
		}
		float lit_w = step(mix(0.985, 0.68, city_night), mix(r.y, rb.y, 0.35));
		emi += pane * mix(vec3(1.0, 0.70, 0.38), vec3(0.85, 0.92, 1.0), step(0.75, rb.z)) * mix(lit_w, mix(0.01, 0.30, city_night), far) * mix(0.25, 0.85, city_night) * (shop ? 0.0 : 1.0);
		vec3 frame_c = style == 0 ? mix(vec3(0.42, 0.40, 0.36), vec3(0.07), step(0.5, hash21(vec2(seed, 3.0)))) : (glassy ? base * 0.45 + 0.03 : vec3(0.10, 0.095, 0.09));
		vec3 open = mix(frame_c, gl, clamp(pane / max(win, 0.01), 0.0, 1.0));
		float gsh = mix(shade, 0.84, far * 0.5);
		wall = mix(wall, open * mix(gsh, 1.0, glassy ? 0.8 : 0.0), win);
		float pk = clamp(pane, 0.0, 1.0) * clamp(win / max(pane, 0.02), 0.0, 1.0); if (shop) mirror = 0.13;
		rough = mix(rough, glassy ? 0.07 : 0.10, pk);
		metal = mix(metal, 0.0, pk); spec = mix(spec, 0.0, pk); mirror *= pk * (glassy ? 1.0 : mix(1.0, gsh, 0.7));
		dn *= 1.0 - win;
		dn += (r.xy - 0.5) * (glassy ? 0.026 : 0.045) * pk * (1.0 - far * 0.7) + (rb.xy - 0.5) * 0.018 * pk;
		L.x *= mix(1.0, gsh, win * (glassy ? 0.15 : 0.6));
		// streets and neighbours, not open sky, are what low windows reflect
		L.y *= mix(1.0, 0.62 + 0.38 * smoothstep(-20.0, 50.0, wpos.y - L.z), pk);
	}
	vec3 T = abs(n.y) > 0.6 ? vec3(1.0, 0.0, 0.0) : normalize(vec3(n.z, 0.0, -n.x));
	vec3 B = cross(n, T);
	vec3 wn = normalize(n + (T * dn.x + B * dn.y) * 0.75 * detail);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	if (mirror > 0.004) {
		vec3 V = normalize((INV_VIEW_MATRIX * vec4(-VIEW, 0.0)).xyz), R = reflect(V, wn); float fr = pow(1.0 - clamp(dot(-V, wn), 0.0, 1.0), 5.0);
		vec3 seen = reflections > 0.5 ? city_seen(wpos + n * 2.0, R, fwidth(wpos.y) + fwidth(wpos.x)) : mix(vec3(0.16, 0.15, 0.14) * (1.0 - 0.8 * city_night), sky_seen(R), smoothstep(-0.05, 0.30, R.y + (wpos.y - L.z) * 0.002));
		seen /= 1.0 + max(0.0, dot(seen, vec3(0.33)) - 0.7) * 0.6;          // glare stays below the sky itself
		emi += seen * mix(mtint, vec3(1.0), fr) * clamp(mirror + (0.85 - mirror) * fr * step(0.02, mirror), 0.0, 1.0);
	}
	// bounce light from the sunlit street
	float ground = smoothstep(40.0, 2.0, wpos.y) * 0.05;
	ALBEDO = encode(clamp(wall, 0.0, 0.95));
	ROUGHNESS = rough; METALLIC = metal; SPECULAR = spec * 0.6;
	AO = L.y; AO_LIGHT_AFFECT = 0.0;
	if (abs(n.y) >= 0.6) emi += wall * vec3(0.62, 0.74, 0.95) * 0.20 * (1.0 - L.x) * (1.0 - city_night);      // roofs in shade still face the whole sky
	EMISSION = encode(emi + wall * night_glow(wpos) + wall * ground * vec3(1.0, 0.86, 0.68) * (1.0 - city_night));
	v_sun = L.x; v_rough = rough;
}
