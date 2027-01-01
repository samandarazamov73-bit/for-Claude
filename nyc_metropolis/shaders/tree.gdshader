shader_type spatial;
render_mode cull_disabled;
#include "city_common.gdshaderinc"
uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;
varying vec3 wpos; varying flat float part; varying vec3 col; varying float shade; varying vec3 wn;
void vertex() {
	part = floor(custom_bytes(CUSTOM0).a * 255.0 + 0.5); vec3 o = MODEL_MATRIX[3].xyz; float h = hash21(floor(o.xz * 3.1));
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float k = smoothstep(1.5, 10.0, VERTEX.y), g = texture(noise_tex, o.xz * 0.002 + city_time * 0.01).r;
	vec2 sway = vec2(sin(city_time * 1.1 + h * 6.28), cos(city_time * 0.83 + h * 5.0)) * 0.16 * k * (0.4 + g);
	if (part > 7.5) sway += vec2(sin(city_time * 3.1 + wpos.x * 1.3), cos(city_time * 2.7 + wpos.z * 1.1)) * 0.05 * (0.4 + g);
	VERTEX.xz += sway;
	vec3 a = mix(vec3(0.030, 0.058, 0.014), vec3(0.066, 0.090, 0.024), h); a = mix(a, vec3(0.13, 0.11, 0.035), step(0.90, fract(h * 7.0)) * 0.6);
	col = part > 6.5 ? a : COLOR.rgb * COLOR.rgb; shade = part > 7.5 ? COLOR.r : (part > 6.5 ? smoothstep(2.5, 9.5, VERTEX.y) * 0.55 + 0.45 : 1.0); wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
}
void fragment() {
	vec3 L = city_light(wpos + vec3(0.0, 1.0, 0.0), vec3(0.0, 1.0, 0.0)); vec3 c = col;
	if (part > 7.5) { float i = floor(UV.x * 0.5 + 0.001) - 1.0; vec2 u = vec2((i + clamp(UV.x - 2.0 - i * 2.0, 0.01, 0.99)) * 0.25, UV.y); vec4 t = texture(leaves, u); if (t.a < 0.42) discard;       /* not ALPHA_SCISSOR: that path rendered black once the optimised pipeline was in use */ c *= (t.r + t.g + t.b) * 2.6 + 0.35; }
	else if (part > 6.5) c *= mix(0.55, 1.5, texture(noise_tex, wpos.xz * 0.11 + wpos.y * 0.07).a);
	ALBEDO = c * shade; ROUGHNESS = 0.85; SPECULAR = 0.2; AO = L.y * mix(0.5, 1.0, shade); AO_LIGHT_AFFECT = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz); v_sun = L.x * mix(0.35, 1.0, shade);
}
void light() {
	float nl = dot(NORMAL, LIGHT), s = LIGHT_IS_DIRECTIONAL ? v_sun : 1.0;
	float w = clamp((nl + 0.35) / 1.35, 0.0, 1.0);
	float back = pow(clamp(dot(-LIGHT, VIEW), 0.0, 1.0), 3.0) * 0.45;       // light through the canopy
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * s * (w + back * vec3(0.9, 1.1, 0.4)) / PI;
}
