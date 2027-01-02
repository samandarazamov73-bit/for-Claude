// Detailed cars near the viewer. Instance custom: x paint id, z brake (1) or parked with the lamps off (-1), w = 1 hides the instance close to the viewer (the moving detail set draws it there).
shader_type spatial;
render_mode cull_back;
#include "city_common.gdshaderinc"
#include "city_sunlight.gdshaderinc"
#include "palette.gdshaderinc"
global uniform vec3 city_eye;
uniform sampler2D colour_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D mask_tex : filter_linear_mipmap;      // roughness, metal, lamps, repaint (alone in the alpha channel: it is compressed separately)
uniform float gain = 1.0;
uniform float near_cut = 45.0;
varying vec3 wpos; varying vec3 wnrm; varying flat vec3 paint; varying flat vec2 st; varying float front; varying float sign_l;
void vertex() {
	vec4 ic = INSTANCE_CUSTOM; int id = clamp(int(ic.x + 0.5), 0, 23); paint = PAINT[id]; st = vec2(id == 0 ? 0.0 : 1.0, ic.z);
	front = step(VERTEX.z, 0.0); sign_l = UV2.x; vec3 o = MODEL_MATRIX[3].xyz;
	if (ic.w > 0.5 && distance(o, city_eye) < near_cut) VERTEX = vec3(0.0);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}
void fragment() {
	vec3 n = normalize(wnrm); vec3 L = city_light(wpos, n); vec4 m = texture(mask_tex, UV); vec3 c = decode(texture(colour_tex, UV).rgb);
	float shade = dot(c, vec3(0.2126, 0.7152, 0.0722)) * gain, k = m.a * st.x;
	c = mix(c, paint * min(shade, 1.6), k); float r = mix(m.r, min(m.r, 0.32), m.a), me = m.g * (1.0 - m.a * 0.85);
	vec3 lamp = front > 0.5 ? vec3(1.0, 0.92, 0.78) * mix(0.15, 4.5, city_night) : vec3(1.0, 0.05, 0.03) * (st.y > 0.5 ? 3.2 : mix(0.06, 1.1, city_night));
	if (st.y < -0.5) lamp = vec3(0.0);
	vec3 e = c * lamp * m.b * step(0.12, m.b) + c * sign_l * (st.y < -0.5 ? 0.0 : mix(0.25, 2.6, city_night));
	ALBEDO = encode(c * mix(0.88, 1.06, texture(noise_tex, wpos.xz * 0.3 + wpos.y * 0.2).r)); ROUGHNESS = max(r, 0.08); METALLIC = me; SPECULAR = 0.5; EMISSION = encode(e + c * night_glow(wpos));
	AO = L.y * mix(0.45, 1.0, smoothstep(-0.9, 0.1, n.y)); AO_LIGHT_AFFECT = 0.0; v_sun = L.x;
}
