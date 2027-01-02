shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "colorspace.gdshaderinc"
global uniform float city_time; global uniform float city_night;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wp.xz * 0.00005 + vec2(city_time * 0.00025, city_time * 0.0001); float n = texture(noise_tex, p).g * 0.65 + texture(noise_tex, p * 4.3 + 0.2).r * 0.35;
	float r = length(wp.xz - CAMERA_POSITION_WORLD.xz); float a = smoothstep(0.50, 0.74, n) * 0.5 * (1.0 - smoothstep(5000.0, 16000.0, r));
	ALBEDO = encode(mix(vec3(1.0, 0.90, 0.78), vec3(0.03, 0.035, 0.05), city_night) * mix(0.75, 1.05, n)); ALPHA = a;
}
