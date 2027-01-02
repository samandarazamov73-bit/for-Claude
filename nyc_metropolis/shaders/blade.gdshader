// Street-name signs. Instance custom: x = position in the lettering sheet.
shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
uniform sampler2D names : filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 wpos; varying vec3 wnrm; varying vec2 sheet; varying vec2 luv;
void vertex() {
	float i = floor(INSTANCE_CUSTOM.x + 0.5); luv = UV; sheet = (vec2(mod(i, 16.0), floor(i / 16.0)) + clamp(UV, 0.01, 0.99)) / vec2(16.0, 64.0);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}
void fragment() {
	vec3 n = normalize(wnrm), L = city_light(wpos, n); vec2 e = min(luv, 1.0 - luv) * vec2(4.0, 1.0); float rim = step(0.03, min(e.x, e.y)) * step(min(e.x, e.y), 0.065);
	float t = luv.x < -0.5 ? 0.0 : max(texture(names, sheet).r, rim); vec3 c = mix(vec3(0.010, 0.090, 0.042), vec3(0.62), t);
	ALBEDO = encode(c); ROUGHNESS = 0.45; SPECULAR = 0.4; AO = L.y; AO_LIGHT_AFFECT = 0.0; EMISSION = encode(c * (0.10 + 0.5 * city_night)); v_sun = L.x;
}
