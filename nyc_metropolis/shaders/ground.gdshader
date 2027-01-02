shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
#include "tree_shadow.gdshaderinc"
#include "asphalt.gdshaderinc"
uniform sampler2DArray g_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray g_nr : filter_linear_mipmap, repeat_enable;
uniform sampler2D far_ground : source_color, filter_linear_mipmap, repeat_disable;
varying vec3 wpos;
varying vec3 wnrm;
varying flat vec4 cd;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wnrm = NORMAL; cd = floor(custom_bytes(CUSTOM0) * 255.0 + 0.5); }
void fragment() {
	int s = int(cd.r + 0.5);
	vec3 n = normalize(wnrm);
	vec2 tx = abs(n.y) > 0.5 ? wpos.xz : vec2(dot(wpos.xz, vec2(n.z, -n.x)), wpos.y);
	vec3 L = city_light(wpos, n);
	float d = length(VERTEX), near = 1.0 - smoothstep(60.0, 420.0, d);
	vec4 nz = texture(noise_tex, tx * 0.021), big = texture(noise_tex, tx * 0.0031);
	int lay = 1; vec3 c = vec3(0.150, 0.146, 0.140); float sc = 0.25, rough = 0.9, grain = 1.0;
	if (s == 0 || s == 10) {
		lay = 0; sc = 0.42; int bits = int(cd.a + 0.5); bool rib = s == 10;
		asphalt(tx, rib ? UV : vec2(-1.0), max(cd.b / 16.0, 1.0), float(bits >> 3) * cd.b / 16.0 + float((bits & 1) + ((bits >> 1) & 1)) * 2.1, vec2(float(bits & 1), float((bits >> 1) & 1)), float(bits >> 3), rib ? mix(0.15, 1.0, cd.g / 255.0) : 0.25 + 0.6 * big.g, d, c, rough, grain); s = 0;
	}
	else if (s == 1) c *= mix(0.78, 1.14, nz.r);
	else if (s == 2) { lay = 2; c = mix(vec3(0.034, 0.060, 0.013), vec3(0.074, 0.088, 0.026), smoothstep(0.35, 0.72, nz.g)); sc = 0.55;
		vec4 g2 = texture(noise_tex, tx * 0.19); c *= mix(0.78, 1.22, g2.b) * mix(0.86, 1.10, step(0.5, fract((tx.x * 0.8 + tx.y * 0.6) / 2.4)) * (1.0 - smoothstep(0.3, 1.2, fwidth(tx.x))) + 0.25);      // mower stripes
		c = mix(c, vec3(0.088, 0.066, 0.040), smoothstep(0.60, 0.80, nz.b) * 0.75);                                      // bare earth under the trees
		vec2 lq = tx * 6.0 + g2.xy * 3.0, lc = floor(lq); vec3 lh = hash23(lc); float lf = 1.0 - smoothstep(0.10, 0.16, length((fract(lq) - 0.25 - lh.xy * 0.5) * mat2(vec2(lh.x, lh.y), vec2(-lh.y, lh.x)) * vec2(1.0, 1.9)));
		c = mix(c, mix(vec3(0.16, 0.10, 0.03), vec3(0.09, 0.055, 0.025), lh.y), lf * step(0.90, lh.z) * (1.0 - smoothstep(6.0, 28.0, d)) * 0.8);   // fallen leaves underfoot
	}
	else if (s == 3) { c = vec3(0.138, 0.132, 0.122) * mix(0.74, 1.14, nz.r) * mix(0.85, 1.1, big.b); }
	else if (s == 4) { lay = 4; c = vec3(0.185, 0.175, 0.160) * mix(0.7, 1.15, nz.b); if (wpos.y < 1.6) c *= mix(vec3(0.34, 0.40, 0.30), vec3(1.0), smoothstep(0.2, 1.6, wpos.y)); }
	else if (s == 5) { c = vec3(0.50, 0.495, 0.47); lay = 0; }
	else if (s == 6) { c = vec3(0.56, 0.37, 0.065); lay = 0; }
	else if (s == 7) { lay = 5; c = vec3(0.150, 0.128, 0.105) * mix(0.75, 1.15, nz.r); sc = 0.33; }
	else if (s == 8) { lay = 6; c = vec3(0.30, 0.235, 0.16); }
	else if (s == 9) { lay = 7; c = mix(vec3(0.062, 0.112, 0.030), vec3(0.092, 0.122, 0.040), nz.g); }
	else { c = 0.55 * decode(texture(far_ground, (wpos.xz - far_rect.xy) * far_rect.zw).rgb); vec2 q = (wpos.xz - far_rect.xy) * far_rect.zw; vec2 o = step(vec2(0.0), q) * step(q, vec2(1.0)); vec4 fn = texture(noise_tex, wpos.xz * 0.0016), ff = texture(noise_tex, wpos.xz * 0.011); c = mix(c * 0.75, vec3(0.026, 0.040, 0.018) * mix(0.5, 1.6, ff.a), smoothstep(0.34, 0.60, fn.g * 0.6 + ff.b * 0.4) * 0.85 * smoothstep(2500.0, 4500.0, d)); c = mix(vec3(0.060, 0.070, 0.058) * mix(0.35, 1.7, texture(noise_tex, wpos.xz * 0.004).a), c, o.x * o.y); }
	vec3 t = decode(texture(g_albedo, vec3(tx * sc, float(lay))).rgb), nr = texture(g_nr, vec3(tx * sc, float(lay))).rgb;
	float k = s >= 20 ? 0.0 : mix(0.35, 1.0, near) * grain * (s == 3 ? 0.55 : 1.0);
	if (s == 0) { float g3 = dot(decode(texture(g_albedo, vec3(mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * tx * 1.35, 7.0)).rgb), vec3(0.333)) * 3.3; c *= mix(1.0, clamp(g3, 0.45, 1.5), 0.75 * (1.0 - smoothstep(6.0, 45.0, d)) * grain); }      // exposed aggregate underfoot
	c *= mix(1.0, min(dot(t, vec3(0.333)) * 3.3, s == 0 ? 1.35 : 9.0), k);
	if (s == 5 || s == 6) { float wear = smoothstep(0.30, 0.62, texture(noise_tex, tx * 0.31).a); c = mix(vec3(0.085), c, mix(0.55, 1.0, wear)); rough = 0.7; }
	if (abs(n.y) > 0.5) {
		vec2 fw = fwidth(tx);
		if (s == 3 && fw.x < 0.4) {                                   // small park pavers in running bond, each stone its own shade
			vec2 q = tx / vec2(0.62, 0.31); q.x += 0.5 * mod(floor(q.y), 2.0); vec2 g = abs(fract(q) - 0.5) * vec2(0.62, 0.31) - vec2(0.31, 0.155); float fade = 1.0 - smoothstep(0.06, 0.4, fw.x);
			c *= mix(1.0, mix(0.80, 1.18, hash21(floor(q))), fade); c *= 1.0 - 0.45 * smoothstep(-0.008 - fw.x, -0.002, max(g.x, g.y)) * (1.0 - smoothstep(0.01, 0.08, fw.x));
		}
		if (s == 1 && fw.x < 0.6) {                                   // scored concrete flags
			vec2 g = abs(fract(tx / 1.52) - 0.5); float j = smoothstep(0.5 - 0.012 - fw.x * 0.5, 0.5, max(g.x, g.y)); c *= 1.0 - 0.34 * j * (1.0 - smoothstep(0.15, 0.6, fw.x)); c *= mix(0.92, 1.07, hash21(floor(tx / 1.52)));
			float gum = step(0.985, hash21(floor(tx * 6.0))); c *= 1.0 - gum * 0.25 * near;
		}
	}
	L.x *= canopy_light(wpos, d, 0.8); L.y *= mix(1.0, 0.72, 1.0 - canopy_light(wpos, 1e5, 2.0));
	vec2 dn = (nr.rg * 2.0 - 1.0) * near * grain * (s >= 20 ? 0.0 : 1.0);
	vec3 T = abs(n.y) > 0.5 ? vec3(1.0, 0.0, 0.0) : vec3(n.z, 0.0, -n.x);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + T * dn.x * 0.6 + cross(n, T) * dn.y * 0.6), 0.0)).xyz);
	ALBEDO = encode(c); ROUGHNESS = rough; SPECULAR = s == 0 ? 0.5 : 0.35; METALLIC = 0.0;
	AO = L.y; AO_LIGHT_AFFECT = 0.0; EMISSION = encode(c * vec3(1.0, 0.84, 0.66) * 0.26 * (1.0 - L.x) * (1.0 - city_night) * (1.0 - smoothstep(0.0, 900.0, d) * 0.5) + c * night_glow(wpos));
	v_sun = L.x;
}
