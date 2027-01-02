shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
uniform sampler2D wave_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float quality = 1.0;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
vec2 wv(vec2 p, float s, vec2 v) { return texture(wave_n, p / s + v * city_time / s).rg * 2.0 - 1.0; }
void fragment() {
	float d = length(VERTEX);
	vec2 p = wpos.xz;
	float gust = texture(noise_tex, p * 0.00045 + city_time * 0.0006).r, cur = texture(noise_tex, p * vec2(0.0016, 0.0009) + 0.3).g;
	vec2 n = wv(mat2(vec2(0.82, 0.57), vec2(-0.57, 0.82)) * p, 173.0, vec2(3.2, -2.1)) * 0.28 + wv(mat2(vec2(0.34, -0.94), vec2(0.94, 0.34)) * p, 47.0, vec2(-1.6, 1.1)) * 0.40;
	if (quality > 0.5) n += wv(mat2(vec2(0.91, -0.41), vec2(0.41, 0.91)) * p, 17.0, vec2(1.3, 0.9)) * 0.50 * (1.0 - smoothstep(500.0, 2600.0, d)) + wv(p.yx + p * 0.3, 5.3, vec2(-0.7, 0.8)) * 0.42 * (1.0 - smoothstep(80.0, 600.0, d));
	n *= mix(0.45, 1.3, gust) * mix(1.0, 0.66, smoothstep(120.0, 1100.0, d));          // repeated tiles must not read as a grid from the air
	float far = smoothstep(300.0, 7000.0, d);
	vec3 wn = normalize(vec3(n.x * 0.075, 1.0, n.y * 0.075) * vec3(mix(1.0, 0.55, far), 1.0, mix(1.0, 0.55, far)));
	vec3 L = city_light(vec3(p.x, 0.4, p.y), vec3(0.0, 1.0, 0.0));
	// approximate reflection of the skyline: look up the city height where the mirrored ray travels
	vec3 V = normalize((INV_VIEW_MATRIX * vec4(-VIEW, 0.0)).xyz);
	vec3 R = reflect(V, wn); R.y = max(R.y, 0.03);
	float hit = 0.0;
	for (int i = 1; i <= (quality > 0.5 ? 4 : 2); i++) {
		float t = float(i * i) * 26.0; vec3 q = wpos + R * t; vec2 uv = (q.xz - far_rect.xy) * far_rect.zw; if (min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y)) < 0.01) break;
		float h = textureLod(sun_far, clamp((q.xz - far_rect.xy) * far_rect.zw, 0.0, 1.0), 0.0).g;
		hit = max(hit, smoothstep(-4.0, 14.0, (h - 2.6) * 1.9 - q.y));
	}
	float fres = 0.02 + 0.98 * pow(1.0 - clamp(dot(-V, wn), 0.0, 1.0), 5.0);
	vec3 deep = mix(vec3(0.0135, 0.0205, 0.0275), vec3(0.024, 0.034, 0.040), cur * 0.8) * (1.0 + clamp(n.x + n.y, -0.8, 1.2) * 0.45);
	float foam = 0.4 * smoothstep(0.86, 1.0, gust) * smoothstep(0.55, 0.9, texture(noise_tex, p * 0.045 + city_time * 0.01).a) * (1.0 - smoothstep(120.0, 600.0, d));
	ALBEDO = encode(mix(deep, vec3(0.5), foam * 0.25));
	ROUGHNESS = mix(0.16, 0.34, sqrt(far)); SPECULAR = 0.32; METALLIC = 0.0;
	AO = mix(1.0, 0.30, hit * 0.9) * mix(0.75, 1.0, L.y); AO_LIGHT_AFFECT = 0.0;
	EMISSION = encode(vec3(0.125, 0.092, 0.060) * hit * fres * (1.0 - city_night) * 2.2 + vec3(1.0, 0.62, 0.30) * hit * fres * city_night * 0.35);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	v_sun = L.x;
}
