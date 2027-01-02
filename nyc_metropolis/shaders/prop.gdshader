// Vehicles, vessels and furniture. Instance custom: x paint id, y second colour id, z brake (1), w group data for signals.
shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
#include "palette.gdshaderinc"
uniform bool is_signal = false;
uniform float fade_far = 100000.0;
varying vec3 wpos; varying vec3 wnrm; varying flat vec4 cu; varying vec3 col; varying flat vec3 emi; varying vec2 luv;
float signal_light(float off, float ph, float which) {     // mirrors RoadNetwork.signal_state()
	float t = mod(city_time + off + (ph > 0.5 ? 32.0 : 0.0), 64.0);
	float st = t < 26.0 ? 2.0 : (t < 29.5 ? 1.0 : 0.0);
	return step(abs(st - which), 0.1);
}
void vertex() {
	vec4 ic = INSTANCE_CUSTOM; cu = custom_bytes(CUSTOM0); int part = int(custom_bytes(CUSTOM0).a * 255.0 + 0.5), em = int(custom_bytes(CUSTOM0).b * 255.0 + 0.5), a = int(COLOR.a * 255.0 + 0.5);
	if (part == 5) { float k = UV.x; VERTEX.z += sin(k * 7.0 - city_time * 6.0) * 0.22 * k + sin(k * 3.0 - city_time * 2.3) * 0.25 * k; VERTEX.y -= k * k * 0.25; }
	if (part == 9) { float g = city_time * 24.0; VERTEX.xz = mat2(vec2(cos(g), sin(g)), vec2(-sin(g), cos(g))) * VERTEX.xz; }
	if (part == 10) { VERTEX.y += UV.x * sin(city_time * 7.0 + ic.z * 6.28) * 0.42; }
	vec3 c = COLOR.rgb * COLOR.rgb;
	if (a < 20) c = PAINT[clamp(int(ic.x + 0.5), 0, 23)];
	else if (a < 90) c = PAINT[clamp(int(ic.y + 0.5), 0, 23)];
	else if (a < 160) c = SKINS[int(ic.x + ic.y) & 3];
	col = c; emi = vec3(0.0); luv = UV;
	if (em >= 78 && em < 82) emi = c * mix(0.35, 5.0, city_night);
	else if (em >= 118 && em < 122) emi = c * (ic.z > 0.5 ? 3.2 : mix(0.12, 1.1, city_night));
	else if (em >= 158 && em < 162) emi = c * mix(0.25, 3.0, city_night);
	else if (em >= 198 && em < 203) emi = c * 4.0 * signal_light(ic.x, ic.y, 0.0);
	else if (em >= 208 && em < 213) emi = c * 4.0 * signal_light(ic.x, ic.y, 1.0);
	else if (em >= 218 && em < 223) emi = c * 4.0 * signal_light(ic.x, ic.y, 2.0);
	else if (em >= 228 && em < 233) emi = c * 2.5 * signal_light(ic.x, ic.y, 2.0);
	else if (em >= 238 && em < 243) emi = c * 6.0 * step(0.5, fract(city_time * 1.7 + ic.z));
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}
void fragment() {
	vec3 n = normalize(wnrm); vec3 L = city_light(wpos, n); int em = int(cu.b * 255.0 + 0.5);
	vec3 c = col, e = emi; float r = cu.r, m = cu.g;
	if (em >= 198 && em < 223) c *= 0.08;
	if (em == 40) { c = vec3(0.012, 0.016, 0.020); r = 0.06; m = 0.35; }
	if (em == 250) {                                        // animated billboard: abstract original artwork, three rotating panels
		float t = city_time * 0.12, k = floor(t), b = smoothstep(0.92, 1.0, fract(t)), s = step(luv.x, b); float q = mod(k + s, 3.0); vec2 u = luv;
		vec3 A = q < 0.5 ? mix(vec3(0.05, 0.10, 0.28), vec3(0.95, 0.45, 0.15), smoothstep(0.2, 0.9, u.y + 0.15 * sin(u.x * 6.0 + city_time * 0.5))) : (q < 1.5 ? mix(vec3(0.02, 0.25, 0.22), vec3(0.85, 0.9, 0.7), step(0.5, fract((u.x + u.y) * 4.0 + city_time * 0.1))) : mix(vec3(0.5, 0.05, 0.10), vec3(1.0, 0.85, 0.3), 1.0 - smoothstep(0.18, 0.2, length((u - 0.5) * vec2(1.7, 1.0)))));
		c = A * 0.5; e = A * mix(0.35, 1.6, city_night);
	}
	ALBEDO = encode(c * mix(0.85, 1.1, texture(noise_tex, wpos.xz * 0.3 + wpos.y * 0.2).r)); ROUGHNESS = max(r, 0.05); METALLIC = m; SPECULAR = 0.5; EMISSION = encode(e + c * night_glow(wpos));
	AO = L.y; AO_LIGHT_AFFECT = 0.0; v_sun = L.x;
}
