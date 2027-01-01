shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, specular_disabled;
global uniform float city_time;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
// UV.x across -1..1, UV.y = seconds since the hull passed, COLOR.r = strength
void fragment() {
	float x = abs(UV.x * 2.0 - 1.0), age = UV.y;
	float w = texture(noise_tex, vec2(UV.x * 1.7, age * 0.11 - city_time * 0.02)).a * 0.6 + texture(noise_tex, vec2(UV.x * 5.0, age * 0.45)).r * 0.4;
	float edge = smoothstep(0.55, 0.82, x) * (1.0 - smoothstep(0.90, 1.0, x));
	float core = (1.0 - smoothstep(0.10, 0.42, x)) * exp(-age * 0.10);
	float a = (edge * 0.75 + core) * smoothstep(0.30, 0.62, w) * COLOR.r;
	ALBEDO = vec3(0.86, 0.90, 0.92); ALPHA = clamp(a * 0.85, 0.0, 0.85); ROUGHNESS = 1.0;
}
