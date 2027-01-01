shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
uniform sampler2DArray g_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray g_nr : filter_linear_mipmap, repeat_enable;
uniform sampler2D far_ground : source_color, filter_linear_mipmap, repeat_disable;
varying vec3 wpos;
varying vec3 wnrm;
varying flat float sid;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wnrm = NORMAL; sid = custom_bytes(CUSTOM0).r * 255.0; }
void fragment() {
	int s = int(sid + 0.5);
	vec3 n = normalize(wnrm);
	vec2 tx = abs(n.y) > 0.5 ? wpos.xz : vec2(dot(wpos.xz, vec2(n.z, -n.x)), wpos.y);
	vec3 L = city_light(wpos, n);
	float d = length(VERTEX), near = 1.0 - smoothstep(60.0, 420.0, d);
	vec4 nz = texture(noise_tex, tx * 0.021), big = texture(noise_tex, tx * 0.0031);
	int lay = 1; vec3 c = vec3(0.215, 0.208, 0.198); float sc = 0.25, rough = 0.9;
	if (s == 0) { lay = 0; c = vec3(0.078, 0.076, 0.075) * mix(0.75, 1.45, nz.r) * mix(0.85, 1.2, big.g); sc = 0.22; rough = 0.82; }
	else if (s == 1) c *= mix(0.78, 1.14, nz.r);
	else if (s == 2) { lay = 2; c = mix(vec3(0.045, 0.078, 0.018), vec3(0.098, 0.108, 0.036), smoothstep(0.35, 0.72, nz.g)); sc = 0.35; }
	else if (s == 3) { lay = 3; c = vec3(0.25, 0.225, 0.19) * mix(0.8, 1.12, nz.r); sc = 0.30; }
	else if (s == 4) { lay = 4; c = vec3(0.27, 0.255, 0.235) * mix(0.7, 1.15, nz.b); if (wpos.y < 1.6) c *= mix(vec3(0.34, 0.40, 0.30), vec3(1.0), smoothstep(0.2, 1.6, wpos.y)); }
	else if (s == 5) { c = vec3(0.62, 0.61, 0.58); lay = 0; }
	else if (s == 6) { c = vec3(0.66, 0.44, 0.08); lay = 0; }
	else if (s == 7) { lay = 5; c = vec3(0.235, 0.20, 0.165) * mix(0.75, 1.15, nz.r); sc = 0.33; }
	else if (s == 8) { lay = 6; c = vec3(0.30, 0.235, 0.16); }
	else if (s == 9) { lay = 7; c = mix(vec3(0.085, 0.20, 0.105), vec3(0.13, 0.17, 0.10), nz.g); }
	else { c = 0.55 * texture(far_ground, (wpos.xz - far_rect.xy) * far_rect.zw).rgb; vec2 q = (wpos.xz - far_rect.xy) * far_rect.zw; vec2 o = step(vec2(0.0), q) * step(q, vec2(1.0)); c = mix(vec3(0.085, 0.082, 0.072) * mix(0.35, 1.7, texture(noise_tex, wpos.xz * 0.004).a), c, o.x * o.y); }
	vec3 t = texture(g_albedo, vec3(tx * sc, float(lay))).rgb, nr = texture(g_nr, vec3(tx * sc, float(lay))).rgb;
	float k = s >= 20 ? 0.0 : mix(0.35, 1.0, near);
	c *= mix(1.0, dot(t, vec3(0.333)) * 3.3, k);
	if (s == 5 || s == 6) { float wear = smoothstep(0.30, 0.62, texture(noise_tex, tx * 0.31).a); c = mix(vec3(0.085), c, mix(0.55, 1.0, wear)); rough = 0.7; }
	if (abs(n.y) > 0.5) {
		vec2 fw = fwidth(tx);
		if (s == 1 && fw.x < 0.6) {                                   // scored concrete flags
			vec2 g = abs(fract(tx / 1.52) - 0.5); float j = smoothstep(0.5 - 0.012 - fw.x * 0.5, 0.5, max(g.x, g.y)); c *= 1.0 - 0.34 * j * (1.0 - smoothstep(0.15, 0.6, fw.x)); c *= mix(0.92, 1.07, hash21(floor(tx / 1.52)));
			float gum = step(0.985, hash21(floor(tx * 6.0))); c *= 1.0 - gum * 0.25 * near;
		}
		if (s == 0) {
			vec2 q = floor(tx / 17.0), o = (hash23(q).xy * 0.7 + 0.15) * 17.0, e = tx - q * 17.0 - o; float r = length(e);          // manholes, patches, oil
			float mh = (1.0 - smoothstep(0.36, 0.40 + fw.x, r)) * step(0.45, hash21(q + 9.0)); c = mix(c, vec3(0.05, 0.048, 0.045) * (0.7 + 0.5 * step(0.5, fract(e.x * 9.0))), mh); rough = mix(rough, 0.45, mh);
			vec2 pc = floor(tx / vec2(11.0, 7.0)); vec2 pf = fract(tx / vec2(11.0, 7.0)); float pa = step(0.78, hash21(pc + 3.0)) * step(0.15, pf.x) * step(pf.x, 0.7) * step(0.2, pf.y) * step(pf.y, 0.65); c *= 1.0 - 0.28 * pa;
			c *= 1.0 - 0.3 * smoothstep(0.62, 0.8, nz.a);
		}
	}
	vec2 dn = (nr.rg * 2.0 - 1.0) * near * (s >= 20 ? 0.0 : 1.0);
	vec3 T = abs(n.y) > 0.5 ? vec3(1.0, 0.0, 0.0) : vec3(n.z, 0.0, -n.x);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + T * dn.x * 0.6 + cross(n, T) * dn.y * 0.6), 0.0)).xyz);
	ALBEDO = c; ROUGHNESS = rough; SPECULAR = 0.35; METALLIC = 0.0;
	AO = L.y; AO_LIGHT_AFFECT = 0.0; EMISSION = c * vec3(1.0, 0.62, 0.30) * 0.30 * city_night * step(float(s), 1.5) * (0.35 + nz.g);
	v_sun = L.x;
}
