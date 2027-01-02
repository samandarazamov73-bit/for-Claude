// People walk on the GPU: each instance holds the start of its current leg and the shader extrapolates along it.
// custom: x = start time (mod 64), y = speed m/s, z = look (shirt + 32*trousers + 256*skin), w = leg duration
shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
#include "palette.gdshaderinc"
varying vec3 wpos; varying vec3 wnrm; varying vec3 col;
void vertex() {
	vec4 ic = INSTANCE_CUSTOM; float age = mod(city_time - ic.x + 64.0, 64.0); float go = ic.y > 0.05 ? 1.0 : 0.0;
	float t = min(age, ic.w); float part = floor(custom_bytes(CUSTOM0).a * 255.0 + 0.5); int look = int(ic.z + 0.5);
	float stride = ic.y * 3.9 * (age < ic.w ? age : 0.0) + float(look) ; float amp = go * (age < ic.w ? 1.0 : 0.0) * clamp(0.28 + ic.y * 0.19, 0.0, 0.85);
	float a = 0.0;
	if (part > 0.5 && part < 4.5) {
		float s = (part < 1.5 || part > 3.5) ? 1.0 : -1.0; a = sin(stride) * s * amp * (part > 2.5 ? 0.8 : 1.0);
		if (go < 0.5 && part > 2.5) a = -0.10 + 0.07 * sin(city_time * 0.7 + float(look));
		float y = VERTEX.y - UV.y; float knee = part < 2.5 ? max(0.0, -a) * 0.9 * step(y, -0.42) : 0.0; float c = cos(a), q = sin(a);
		VERTEX.yz = vec2(y * c - VERTEX.z * q, y * q + VERTEX.z * c) + vec2(UV.y, knee * (-0.42 - y) * 0.0);
		NORMAL.yz = mat2(vec2(c, q), vec2(-q, c)) * NORMAL.yz;
	} else { VERTEX.y += abs(cos(stride)) * 0.035 * amp; VERTEX.x += sin(city_time * 0.5 + float(look)) * 0.012 * (1.0 - go) * VERTEX.y; }
	VERTEX.z -= ic.y * t / length(MODEL_MATRIX[2].xyz);
	int al = int(COLOR.a * 255.0 + 0.5); col = COLOR.rgb * COLOR.rgb;
	if (al < 20) col = PAINT[12 + (look & 31) % 12]; else if (al < 90) col = CLOTH[(look >> 5) & 7]; else if (al < 160) col = SKINS[(look >> 8) & 3];
	else if (al < 200) col *= (look % 5 == 0) ? vec3(0.55, 0.50, 0.44) : (look % 5 == 1) ? vec3(0.045, 0.040, 0.038) : (look % 5 == 2) ? vec3(0.34, 0.20, 0.09) : (look % 5 == 3) ? vec3(0.14, 0.075, 0.035) : vec3(0.46, 0.34, 0.19);      // dogs
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}
void fragment() { vec3 n = normalize(wnrm); vec3 L = city_light(wpos, n); ALBEDO = encode(col); ROUGHNESS = 0.9; SPECULAR = 0.2; EMISSION = encode(col * night_glow(wpos)); AO = L.y; AO_LIGHT_AFFECT = 0.0; v_sun = L.x; }
