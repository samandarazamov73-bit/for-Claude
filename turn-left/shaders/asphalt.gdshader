shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Старый мокрый асфальт: UV.x — поперёк (м, 0 в центре), UV.y — вдоль (м). Разметка стёрта шумом.
uniform sampler2D alb_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nor_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float half_width = 3.4;
uniform float wet = 0.75;

void fragment() {
	vec2 p = UV;
	vec3 n = texture(noise_tex, p * 0.035).rgb;
	float n2 = texture(noise_tex, p * 0.21).g;
	vec3 a = texture(alb_tex, p * 0.3).rgb * 0.62;
	vec3 arm = texture(arm_tex, p * 0.3).rgb;
	float ln = (1.0 - smoothstep(0.05, 0.075, abs(abs(p.x) - (half_width - 0.35)))) + (1.0 - smoothstep(0.05, 0.075, abs(p.x))) * step(fract(p.y / 9.0), 0.42);
	ln *= smoothstep(0.34, 0.6, n2 * 0.7 + arm.r * 0.3) * smoothstep(0.2, 0.45, n.r);
	a = mix(a, vec3(0.62, 0.6, 0.54), ln * 0.72);
	float dirt = smoothstep(half_width - 0.9, half_width, abs(p.x) + (n2 - 0.5) * 0.9);
	a = mix(a, vec3(0.055, 0.045, 0.035), dirt * 0.85);
	float worn = exp(-pow((abs(abs(p.x) - 1.7) - 0.72) / 0.28, 2.0));
	float puddle = smoothstep(0.56, 0.7, n.b + worn * 0.13) * wet * (1.0 - dirt * 0.4);
	ALBEDO = a * mix(1.0, 0.5, puddle) * 1.5;
	NORMAL_MAP = mix(texture(nor_tex, p * 0.3).rgb, vec3(0.5, 0.5, 1.0), puddle * 0.92);
	NORMAL_MAP_DEPTH = 0.9;
	ROUGHNESS = clamp(mix(arm.g - wet * 0.42, 0.05, puddle), 0.05, 1.0);
	SPECULAR = 0.55;
	float e = smoothstep(half_width - 0.15, half_width + 0.12, abs(p.x) + (n.g - 0.5) * 0.7);
	ALPHA = 1.0 - e;
}
