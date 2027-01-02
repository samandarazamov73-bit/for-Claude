shader_type spatial;
render_mode cull_disabled;
#include "city_common.gdshaderinc"
#include "tree_shadow.gdshaderinc"
uniform sampler2D crowns : filter_linear_mipmap, repeat_disable;
uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;
varying vec3 wpos; varying flat float part; varying vec3 col; varying float shade; varying vec3 wn;
void vertex() {
	part = floor(custom_bytes(CUSTOM0).a * 255.0 + 0.5); vec3 o = MODEL_MATRIX[3].xyz; float h = hash21(floor(o.xz * 3.1));
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (part > 8.5) {                                       // distant crown: a card turned towards the viewer
		mat3 m = mat3(MODEL_MATRIX); float sc = length(m[1]); vec3 off = (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * sc;
		wpos = o + vec3(0.0, 6.0 * sc, 0.0) + off; VERTEX = vec3(0.0, 6.0, 0.0) + (off * m) / (sc * sc); NORMAL = vec3(0.0, 1.0, 0.0);
	}
	float k = part > 8.5 ? 0.0 : smoothstep(1.5, 10.0, VERTEX.y), g = texture(noise_tex, o.xz * 0.002 + city_time * 0.01).r;
	vec2 sway = vec2(sin(city_time * 1.1 + h * 6.28), cos(city_time * 0.83 + h * 5.0)) * 0.16 * k * (0.4 + g);
	if (part > 7.5 && part < 8.5) sway += vec2(sin(city_time * 3.1 + wpos.x * 1.3), cos(city_time * 2.7 + wpos.z * 1.1)) * 0.05 * (0.4 + g);
	VERTEX.xz += sway;
	vec3 a = mix(vec3(0.026, 0.050, 0.012), vec3(0.060, 0.086, 0.020), h); a = mix(a, vec3(0.105, 0.098, 0.026), step(0.90, fract(h * 7.0)) * 0.55);
	col = part > 6.5 ? a : COLOR.rgb * COLOR.rgb; shade = part > 7.5 && part < 8.5 ? COLOR.r : 1.0; wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
}
void fragment() {
	vec3 L = city_light(wpos + vec3(0.0, 1.0, 0.0), vec3(0.0, 1.0, 0.0)); vec3 c = col, vn = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz); float sh = shade, d = length(VERTEX);
	if (part > 8.5) { vec4 t = texture(crowns, UV); if (t.a < 0.38) discard; vec2 q = t.rg * 2.0 - 1.0; vn = vec3(q, sqrt(max(0.05, 1.0 - dot(q, q)))); sh = t.b * 1.25; c *= vec3(0.86, 0.88, 0.90); }
	else if (part > 7.5) { float i = floor(UV.x * 0.5 + 0.001) - 1.0; vec2 u = vec2((i + clamp(UV.x - 2.0 - i * 2.0, 0.01, 0.99)) * 0.25, UV.y); vec4 t = texture(leaves, u); t.rgb = decode(t.rgb); if (t.a < 0.42) discard;       /* not ALPHA_SCISSOR: that path rendered black once the optimised pipeline was in use */ c *= (t.r + t.g + t.b) * 2.6 + 0.35; }
	if (part < 6.5) {                                        // furrowed bark
		float an = atan(wn.z, wn.x); vec4 b0 = texture(noise_tex, vec2(an * 0.55, wpos.y * 0.10)), b1 = texture(noise_tex, vec2(an * 1.9 + 0.3, wpos.y * 0.33));
		c = vec3(0.085, 0.072, 0.058) * mix(0.45, 1.45, smoothstep(0.32, 0.66, b0.a * 0.5 + b1.b * 0.5)) * mix(vec3(1.0), vec3(0.85, 1.05, 0.80), b0.g * 0.6); vn = normalize(vn + vec3(b1.a - 0.5, 0.0, 0.0) * 0.9);
	}
	EMISSION = encode(c * (part > 6.5 ? vec3(0.62, 0.70, 0.42) * (0.45 + 0.75 * sh) : vec3(0.16, 0.14, 0.11)) * L.y * (1.0 - city_night) + c * night_glow(wpos) * 0.8);    // light scattered through and below the canopy
	ALBEDO = encode(c * mix(0.45, 1.0, sh)); ROUGHNESS = 0.85; SPECULAR = 0.2; AO = L.y * mix(0.62, 1.0, sh); AO_LIGHT_AFFECT = 0.0;
	NORMAL = vn; v_sun = L.x * mix(0.18, 1.0, sh) * mix(0.25, 1.0, canopy_light(wpos, d, 2.2));
}
void light() {
	float nl = dot(NORMAL, LIGHT), s = LIGHT_IS_DIRECTIONAL ? v_sun : 1.0;
	float w = clamp((nl + 0.35) / 1.35, 0.0, 1.0);
	float back = pow(clamp(dot(-LIGHT, VIEW), 0.0, 1.0), 3.0) * 0.45;       // light through the canopy
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * s * (w + back * vec3(0.9, 1.1, 0.4)) / PI;
}
